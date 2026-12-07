import 'dart:async';

import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/businesslayer/userService.dart';
import 'package:be_on_top/datalayer/authRepository.dart';
import 'package:be_on_top/domainlayer/user.dart';
import 'package:be_on_top/state/auth/authEvent.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'authState.dart';

class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc(
    this._repository, {
    Future<void> Function(User)? saveUser,
    Future<void> Function()? deleteUser,
  }) : _saveUser = saveUser ?? BusinessRepository.get().saveUser,
       _deleteUser = deleteUser ?? BusinessRepository.get().deleteUser,
       super(const AuthState()) {
    on<AuthLoginFormOpened>(
      (event, emit) => emit(const AuthState(status: AuthStatus.formVisible)),
    );
    on<AuthRegisterFormOpened>(
      (event, emit) => emit(
        const AuthState(status: AuthStatus.formVisible, isRegistration: true),
      ),
    );
    on<AuthLoginFormClosed>((event, emit) => emit(const AuthState()));
    on<AuthGuestContinued>(
      (event, emit) => emit(const AuthState(status: AuthStatus.guest)),
    );
    on<AuthLoggedOut>((event, emit) async {
      await _deleteUser();
      _repository.logout();
      emit(
        const AuthState(
          user: null,
          status: AuthStatus.formVisible,
          requiresReauthentication: true,
        ),
      );
    });
    on<AuthSessionExpired>(
      (event, emit) => emit(
        AuthState(
          status: AuthStatus.formVisible,
          username: event.username,
          errorMessage: 'Die Sitzung ist abgelaufen. Bitte erneut anmelden.',
          requiresReauthentication: true,
        ),
      ),
    );
    on<AuthLoginSubmitted>(_onSubmitted);
    on<AuthRegistrationSubmitted>(_onRegistrationSubmitted);
    on<AuthAutoLogon>(_onAutoLogon);
    _sessionExpiredSubscription = _repository.sessionExpired.listen(
      (username) => add(AuthSessionExpired(username)),
    );
  }

  final AuthRepository _repository;
  final Future<void> Function(User) _saveUser;
  final Future<void> Function() _deleteUser;
  late final StreamSubscription<String> _sessionExpiredSubscription;

  @override
  Future<void> close() {
    _sessionExpiredSubscription.cancel();
    return super.close();
  }

  Future<void> _onAutoLogon(
    AuthAutoLogon event,
    Emitter<AuthState> emit,
  ) async {
    final user = await UserService().getUser();
    if (user != null) {
      try {
        await _repository.restoreSession(user);
        await _saveUser(user);
        await Future.delayed(const Duration(seconds: 3));
        emit(
          AuthState(
            status: AuthStatus.authenticated,
            user: user,
            username: user.username,
          ),
        );
      } on AuthException catch (error) {
        emit(
          AuthState(
            status: AuthStatus.formVisible,
            username: user.username,
            errorMessage: error.message,
            requiresReauthentication: true,
          ),
        );
      }
    } else {
      emit(
        AuthState(
          status: AuthStatus.formVisible,
          requiresReauthentication: true,
        ),
      );
    }
  }

  Future<void> _onSubmitted(
    AuthLoginSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    if (state.status == AuthStatus.loading) return;

    final requiresReauthentication = state.requiresReauthentication;
    emit(
      AuthState(
        status: AuthStatus.loading,
        username: event.username,
        requiresReauthentication: requiresReauthentication,
      ),
    );
    try {
      final user = await _repository.login(
        username: event.username,
        password: event.password,
      );
      await _saveUser(user);
      emit(
        AuthState(
          status: AuthStatus.authenticated,
          user: user,
          username: event.username,
          requiresReauthentication: requiresReauthentication,
        ),
      );
    } on AuthException catch (e) {
      emit(
        AuthState(
          status: AuthStatus.failure,
          errorMessage: e.message,
          username: event.username,
          requiresReauthentication: requiresReauthentication,
        ),
      );
    }
  }

  Future<void> _onRegistrationSubmitted(
    AuthRegistrationSubmitted event,
    Emitter<AuthState> emit,
  ) async {
    if (state.status == AuthStatus.loading) return;

    emit(const AuthState(status: AuthStatus.loading, isRegistration: true));
    try {
      await _repository.register(
        username: event.username,
        email: event.email,
        password: event.password,
      );
      emit(
        const AuthState(
          status: AuthStatus.registrationSuccess,
          isRegistration: true,
        ),
      );
    } on AuthException catch (e) {
      emit(
        AuthState(
          status: AuthStatus.failure,
          errorMessage: e.message,
          isRegistration: true,
        ),
      );
    }
  }
}
