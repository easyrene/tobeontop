import 'dart:async';

import 'package:be_on_top/datalayer/httpRoutes.dart';
import 'package:be_on_top/domainlayer/tokenSession.dart';
import 'package:be_on_top/domainlayer/user.dart';
import 'package:dio/dio.dart';

class AuthException implements Exception {
  const AuthException(this.message);
  final String message;

  @override
  String toString() => 'AuthException: $message';
}

/// Server hat 401 geantwortet: Benutzername oder Passwort falsch.
class InvalidCredentialsException extends AuthException {
  const InvalidCredentialsException()
    : super('Benutzername oder Passwort falsch');
}

class AuthRepository {
  AuthRepository({Dio? dio, Future<void> Function(User)? onUserUpdated})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 10),
              validateStatus: (status) =>
                  status != null && status >= 200 && status < 300,
            ),
          ),
      _onUserUpdated = onUserUpdated {
    _dio.interceptors.add(
      InterceptorsWrapper(onRequest: _onRequest, onError: _onError),
    );
  }

  final Dio _dio;
  final Future<void> Function(User)? _onUserUpdated;
  final StreamController<String> _sessionExpiredController =
      StreamController<String>.broadcast();
  TokenSession? _session;
  User? _user;
  String? _lastUsername;
  Future<void>? _refreshInProgress;

  Dio get authenticatedDio => _dio;
  bool get isAuthenticated => _session != null;
  Stream<String> get sessionExpired => _sessionExpiredController.stream;

  void dispose() {
    _sessionExpiredController.close();
    _dio.close(force: true);
  }

  void logout() {
    _session = null;
    _user = null;
    _lastUsername = null;
  }

  Future<User> login({
    required String username,
    required String password,
  }) async {
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        HttpRoutes.getRoute(Route.login),
        data: {'username': username, 'password': password},
        options: Options(extra: {'skipAuthRefresh': true}),
      );
    } on DioException catch (e) {
      throw AuthException(_messageFor(e));
    }

    if (response.statusCode == 401) {
      throw const InvalidCredentialsException();
    }
    if (response.statusCode == null ||
        response.statusCode! < 200 ||
        response.statusCode! >= 300) {
      throw AuthException(_messageForResponse(response));
    }

    final tokens = _readTokenSession(response.data);
    _session = tokens;
    _lastUsername = username;
    final user = User();
    user.username = username;
    user.token = tokens.accessToken;
    user.expiresAt = tokens.expiresAt;
    user.refreshToken = tokens.refreshToken;
    user.tokenType = tokens.tokenType;
    _user = user;
    return user;
  }

  Future<User> restoreSession(User user) async {
    final session = user.getTokenSession();
    if (session == null) {
      throw const AuthException('Bitte erneut anmelden.');
    }

    _session = session;
    _user = user;
    _lastUsername = user.username;
    await _sessionWithValidAccessToken();
    return user;
  }

  Future<void> register({
    required String username,
    required String email,
    required String password,
  }) async {
    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        HttpRoutes.getRoute(Route.register),
        data: {'username': username, 'email': email, 'password': password},
        options: Options(extra: {'skipAuthRefresh': true}),
      );
    } on DioException catch (e) {
      throw AuthException(_messageFor(e));
    }

    if (response.statusCode == null ||
        response.statusCode! < 200 ||
        response.statusCode! >= 300) {
      throw AuthException(_messageForResponse(response));
    }
  }

  Future<void> _onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra['skipAuthRefresh'] == true || _session == null) {
      handler.next(options);
      return;
    }

    try {
      final session = await _sessionWithValidAccessToken();
      options.headers['Authorization'] =
          '${session.tokenType} ${session.accessToken}';
      handler.next(options);
    } on AuthException catch (error) {
      handler.reject(DioException(requestOptions: options, error: error));
    }
  }

  Future<void> _onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final options = error.requestOptions;
    final session = _session;
    if (error.response?.statusCode != 401 ||
        session == null ||
        options.extra['skipAuthRefresh'] == true ||
        options.extra['authRetry'] == true) {
      handler.next(error);
      return;
    }

    try {
      final failedAuthorization = options.headers['Authorization'];
      if (failedAuthorization ==
          '${session.tokenType} ${session.accessToken}') {
        await _refreshSession();
      }

      final refreshedSession = _session;
      if (refreshedSession == null) {
        handler.next(error);
        return;
      }
      options
        ..headers['Authorization'] =
            '${refreshedSession.tokenType} ${refreshedSession.accessToken}'
        ..extra['authRetry'] = true;
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (refreshError) {
      handler.next(refreshError);
    } on AuthException {
      handler.next(error);
    }
  }

  Future<TokenSession> _sessionWithValidAccessToken() async {
    var session = _session;
    if (session == null) {
      throw const AuthException('Bitte erneut anmelden.');
    }

    if (!session.expiresAt.isAfter(
      DateTime.now().add(const Duration(seconds: 30)),
    )) {
      await _refreshSession();
      session = _session;
      if (session == null) {
        throw const AuthException('Bitte erneut anmelden.');
      }
    }
    return session;
  }

  Future<void> _refreshSession() {
    final activeRefresh = _refreshInProgress;
    if (activeRefresh != null) return activeRefresh;

    late final Future<void> refresh;
    refresh = _performRefresh().whenComplete(() {
      if (identical(_refreshInProgress, refresh)) {
        _refreshInProgress = null;
      }
    });
    _refreshInProgress = refresh;
    return refresh;
  }

  Future<void> _performRefresh() async {
    final session = _session;
    if (session == null || session.refreshToken.isEmpty) {
      throw const AuthException('Bitte erneut anmelden.');
    }

    final Response<dynamic> response;
    try {
      response = await _dio.post<dynamic>(
        HttpRoutes.getRoute(Route.refresh),
        data: {'refreshToken': session.refreshToken},
        options: Options(extra: {'skipAuthRefresh': true}),
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 400 ||
          error.response?.statusCode == 401) {
        _expireSession();
      }
      throw AuthException(_messageFor(error));
    }

    if (response.statusCode == 401 || response.statusCode == 400) {
      _expireSession();
    }
    if (response.statusCode == null ||
        response.statusCode! < 200 ||
        response.statusCode! >= 300) {
      throw AuthException(
        _messageForResponse(
          response,
          fallback: 'Token-Erneuerung fehlgeschlagen.',
        ),
      );
    }

    final refreshedSession = _readTokenSession(
      response.data,
      fallbackRefreshToken: session.refreshToken,
    );
    if (identical(_session, session)) {
      _session = refreshedSession;
      final user = _user;
      if (user != null) {
        user
          ..token = refreshedSession.accessToken
          ..refreshToken = refreshedSession.refreshToken
          ..tokenType = refreshedSession.tokenType
          ..expiresAt = refreshedSession.expiresAt;
        final onUserUpdated = _onUserUpdated;
        if (onUserUpdated != null) await onUserUpdated(user);
      }
    }
  }

  void _expireSession() {
    _session = null;
    final username = _lastUsername;
    if (username != null && !_sessionExpiredController.isClosed) {
      _sessionExpiredController.add(username);
    }
  }

  TokenSession _readTokenSession(dynamic data, {String? fallbackRefreshToken}) {
    if (data is! Map) {
      throw const AuthException('Ungültige Token-Antwort vom Server.');
    }

    final accessToken = data['access_token'];
    final refreshToken = data['refresh_token'] ?? fallbackRefreshToken;
    final expiresIn = data['expires_in'];
    final tokenType = data['token_type'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty ||
        expiresIn is! num ||
        expiresIn < 0) {
      throw const AuthException(
        'Token-Antwort enthält keinen gültigen Access- und Refresh-Token.',
      );
    }

    return TokenSession(
      accessToken: accessToken,
      refreshToken: refreshToken,
      tokenType: tokenType is String && tokenType.isNotEmpty
          ? tokenType
          : 'Bearer',
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn.toInt())),
    );
  }

  String _messageFor(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'Zeitüberschreitung. Bitte später erneut versuchen.';
      case DioExceptionType.connectionError:
        return 'Server nicht erreichbar';
      case DioExceptionType.badResponse:
        return _messageForResponse(
          e.response,
          fallback: 'Serverfehler (${e.response?.statusCode})',
        );
      default:
        return 'Unbekannter Fehler bei der Anfrage';
    }
  }

  String _messageForResponse(
    Response<dynamic>? response, {
    String fallback = 'Die Anfrage ist fehlgeschlagen.',
  }) {
    final data = response?.data;
    if (data is Map) {
      final error = data['error'];
      if (error is String) {
        switch (error) {
          case 'username_already_exists':
            return 'Der Benutzername ist bereits vergeben.';
          case 'email_already_exists':
            return 'Diese E-Mail-Adresse ist bereits registriert.';
          case 'username_password_email_required':
            return 'Bitte Benutzername, Passwort und E-Mail-Adresse angeben.';
          case 'username_and_password_required':
            return 'Bitte Benutzername und Passwort angeben.';
          case 'invalid_credentials':
            return 'Benutzername oder Passwort falsch';
        }
      }

      for (final key in ['error_description', 'detail', 'title']) {
        final message = data[key];
        if (message is String && message.trim().isNotEmpty) {
          return message.trim();
        }
      }
    } else if (data is String && data.trim().isNotEmpty) {
      return data.trim();
    }
    return fallback;
  }
}
