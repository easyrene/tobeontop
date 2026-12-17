import 'dart:async';
import 'dart:math' as math;

import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/businesslayer/routeLogic.dart';
import 'package:be_on_top/businesslayer/track/trackProvider.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:be_on_top/state/route/routeEvent.dart';
import 'package:be_on_top/state/route/routeState.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

const String kOfflineMapAsset = 'assets/maps/openhiking-austria.map';
const EventChannel _routeFileEventChannel = EventChannel(
  'com.simplebit.be_on_top/route_files',
);

/// Ohne Zeitlimit blieb die UI bei schlechter Verbindung endlos im Warte-Zustand.
const Duration _uploadTimeout = Duration(minutes: 3);

/// Wegpunkte, die auf keinen Routenpunkt exakt passen, werden dem nächsten
/// Punkt innerhalb dieser Strecke zugeordnet, statt still zu verschwinden.
const double _waypointFallbackMeters = 50;

class RouteBloc extends Bloc<RouteEvent, RouteState> {
  RouteBloc({
    RouteExImport? routeLogic,
    TrackProvider? trackProvider,
    bool Function()? isAuthenticated,
  }) : _routeLogic = routeLogic ?? RouteExImport(),
       _trackProvider = trackProvider,
       _isAuthenticated = isAuthenticated ?? (() => false),
       super(const RouteState(resultList: [])) {
    on<SaveTrack>(_onSaveRecordedTrack);
    on<DeleteTrack>(_onDeleteTrack);
    on<GetAllRouteResults>(_onGetAllRouteResults);
    on<ImportRoute>(_onImportRoute);
    on<ImportRouteFromClipboard>(_onImportRouteFromClipboard);
    on<ImportExternalRouteFile>(_onImportExternalRouteFile);
    on<ExternalRouteFileOpenFailed>(_onExternalRouteFileOpenFailed);
    on<MakeRoutePublic>(_onMakeRoutePublic);
    if (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) {
      _routeFileSubscription = _routeFileEventChannel
          .receiveBroadcastStream()
          .listen(
            _onIncomingRouteFile,
            onError: (Object error, StackTrace stackTrace) {
              add(ExternalRouteFileOpenFailed(error.toString()));
            },
          );
    }
  }

  final RouteExImport _routeLogic;
  final TrackProvider? _trackProvider;
  final bool Function() _isAuthenticated;
  StreamSubscription<dynamic>? _routeFileSubscription;

  void discardTemporaryWaypoints() {
    BusinessRepository.get().deleteTemporaryWaypoints();
  }

  void _onIncomingRouteFile(dynamic payload) {
    if (payload is! Map ||
        payload['name'] is! String ||
        payload['bytes'] is! Uint8List) {
      add(
        const ExternalRouteFileOpenFailed(
          'Die empfangene GPX-Datei konnte nicht gelesen werden.',
        ),
      );
      return;
    }

    add(
      ImportExternalRouteFile(
        payload['name'] as String,
        payload['bytes'] as Uint8List,
      ),
    );
  }

  Future<void> _onSaveRecordedTrack(
    SaveTrack event,
    Emitter<RouteState> emit,
  ) async {
    // Dem Warte-Overlay einen Frame zum Erscheinen geben, bevor die
    // synchrone Datenbankarbeit den UI-Thread blockiert.
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final repository = BusinessRepository.get();
    try {
      final saveOffline = event.saveOffline ?? !event.saveOnline;
      if (!event.saveOnline && !saveOffline) {
        throw Exception('Mindestens ein Speicherziel muss aktiviert sein.');
      }
      if (event.saveOnline && !_isAuthenticated()) {
        throw Exception('Online-Speichern ist nur angemeldet möglich.');
      }

      if (saveOffline) {
        repository.saveRecordedRouteResult(event.result);
        final matches = _matchWaypoints(
          event.result.routePoints,
          repository.getTempWaypoints(),
        );
        for (final (waypoint, point) in matches) {
          repository.updateWaypoint(waypoint, point);
        }
      }

      RouteResult? savedTrack;
      if (event.saveOnline) {
        final provider = _trackProvider;
        if (provider == null || !_isAuthenticated()) {
          throw Exception('Online-Speichern ist nur angemeldet möglich.');
        }
        _attachTemporaryWaypoints(event.result, repository.getTempWaypoints());
        savedTrack = await provider
            .saveTrack(event.result)
            .timeout(_uploadTimeout);
      }

      final localRoutes = repository.getAllResults();
      final onlineRoutes = <RouteResult>[
        ...state.resultList.where((route) => route.isOnline),
        ?savedTrack,
      ];
      final list = _mergeLocalAndOnlineRoutes(localRoutes, onlineRoutes);
      emit(
        state.copyWith(
          RouteStatus.routeSaved,
          state.updateCnt + 1,
          list,
          clearErrorMessage: true,
        ),
      );
      return;
    } catch (error, stackTrace) {
      // Bewusst auch `Error`s (z. B. StateError, RangeError): Mit
      // `on Exception` blieb die UI bei solchen Fehlern ohne Rückmeldung
      // im Warte-Zustand hängen.
      debugPrint('Speichern fehlgeschlagen: $error\n$stackTrace');
      emit(
        state.copyWith(
          RouteStatus.routeSaveFailed,
          state.updateCnt + 1,
          null,
          errorMessage: 'Route konnte nicht gespeichert werden: $error',
        ),
      );
    }
  }

  void _attachTemporaryWaypoints(RouteResult result, List<Waypoint> waypoints) {
    for (final (waypoint, point) in _matchWaypoints(
      result.routePoints,
      waypoints,
    )) {
      waypoint.routePoints.target = point;
      point.wayPoints.add(waypoint);
    }
  }

  /// Ordnet Wegpunkte Routenpunkten zu.
  ///
  /// Ein Durchlauf über die Punkte (statt einer Suche pro Wegpunkt, die die
  /// Punkteliste außerdem durch `where(...).isNotEmpty` + `.first` doppelt
  /// durchlief). Passt ein Wegpunkt nicht exakt auf einen Punkt, wird der
  /// nächste Punkt innerhalb von [_waypointFallbackMeters] genommen, sonst
  /// wird der Wegpunkt im Log gemeldet.
  static List<(Waypoint, RoutePoint)> _matchWaypoints(
    Iterable<RoutePoint> points,
    List<Waypoint> waypoints,
  ) {
    if (waypoints.isEmpty || points.isEmpty) return const [];

    final pending = <(double, double, double), List<Waypoint>>{};
    for (final w in waypoints) {
      pending
          .putIfAbsent((w.latitude, w.longitude, w.altitude), () => [])
          .add(w);
    }

    final matches = <(Waypoint, RoutePoint)>[];

    // 1. Exakte Treffer (wie bisher: erster passender Punkt).
    for (final p in points) {
      final waiting = pending.remove((p.latitude, p.longitude, p.altitude));
      if (waiting == null) continue;
      for (final w in waiting) {
        matches.add((w, p));
      }
      if (pending.isEmpty) return matches;
    }

    // 2. Fallback: nächster Punkt in der Nähe.
    const metersPerDegree = 111320.0;
    for (final entry in pending.entries) {
      final (lat, lon, _) = entry.key;
      final cosLat = math.cos(lat * math.pi / 180.0);
      RoutePoint? nearest;
      var nearestSquared = double.infinity;
      for (final p in points) {
        final dy = (p.latitude - lat) * metersPerDegree;
        final dx = (p.longitude - lon) * metersPerDegree * cosLat;
        final d = dx * dx + dy * dy;
        if (d < nearestSquared) {
          nearestSquared = d;
          nearest = p;
        }
      }
      if (nearest != null &&
          nearestSquared <= _waypointFallbackMeters * _waypointFallbackMeters) {
        for (final w in entry.value) {
          matches.add((w, nearest));
        }
      } else {
        debugPrint(
          'Wegpunkt ohne passenden Routenpunkt: '
          '${entry.value.map((w) => w.name).join(', ')} ($lat, $lon)',
        );
      }
    }
    return matches;
  }

  static bool _routesMatch(RouteResult local, RouteResult online) {
    if (local.name.trim().toLowerCase() != online.name.trim().toLowerCase()) {
      return false;
    }

    final localPoints = local.routePoints;
    final onlinePoints = online.routePoints;
    if (localPoints.length != onlinePoints.length) return false;
    if (localPoints.isEmpty) return onlinePoints.isEmpty;

    // Die Samples prüfen die Route zusätzlich zum Namen ab, damit zwei lokal
    // gespeicherte Routen mit gleichem Namen nicht versehentlich zusammengeführt
    // werden. Die Koordinaten dürfen wegen Server-/GPS-Rundung leicht abweichen.
    const maxCoordinateDelta = 0.0001; // ungefähr 11 m
    final sampleCount = localPoints.length < 5 ? localPoints.length : 5;
    for (var i = 0; i < sampleCount; i++) {
      final index = sampleCount == 1
          ? 0
          : i * (localPoints.length - 1) ~/ (sampleCount - 1);
      final localPoint = localPoints[index];
      final onlinePoint = onlinePoints[index];
      if ((localPoint.latitude - onlinePoint.latitude).abs() >
              maxCoordinateDelta ||
          (localPoint.longitude - onlinePoint.longitude).abs() >
              maxCoordinateDelta) {
        return false;
      }
    }
    return true;
  }

  static List<RouteResult> _mergeLocalAndOnlineRoutes(
    Iterable<RouteResult> localRoutes,
    Iterable<RouteResult> onlineRoutes,
  ) {
    final merged = <RouteResult>[];
    final unmatchedLocal = localRoutes.toList();

    for (final online in onlineRoutes) {
      RouteResult? match;
      for (var i = 0; i < unmatchedLocal.length; i++) {
        if (_routesMatch(unmatchedLocal[i], online)) {
          match = unmatchedLocal.removeAt(i);
          break;
        }
      }

      if (match != null) {
        match.isOnline = true;
        match.onlineId = online.onlineId;
        match.isPublic = online.isPublic;
        merged.add(match);
      } else {
        merged.add(online);
      }
    }

    merged.insertAll(0, unmatchedLocal);
    return merged;
  }

  Future<void> _onDeleteTrack(
    DeleteTrack event,
    Emitter<RouteState> emit,
  ) async {
    final localRoute = event.localRoute;
    emit(
      state.copyWith(
        RouteStatus.updateList,
        state.updateCnt + 1,
        state.resultList
            .where(
              (route) =>
                  route.onlineId != event.id &&
                  (localRoute == null || route.id != localRoute.id),
            )
            .toList(),
        clearErrorMessage: true,
      ),
    );
    try {
      await _trackProvider!.deleteTrack(event.id);
      if (localRoute != null && localRoute.id != 0) {
        BusinessRepository.get().deleteRouteResult(localRoute);
      }
      add(const GetAllRouteResults());
    } on Exception catch (error) {
      emit(
        state.copyWith(
          RouteStatus.routeDeleteFailed,
          state.updateCnt + 1,
          null,
          errorMessage: 'Online-Route konnte nicht gelöscht werden: $error',
        ),
      );
      add(const GetAllRouteResults());
    }
  }

  Future<void> _onGetAllRouteResults(
    GetAllRouteResults event,
    Emitter<RouteState> emit,
  ) async {
    final localRoutes = BusinessRepository.get().getAllResults();
    try {
      final onlineRoutes = _isAuthenticated()
          ? await _trackProvider?.loadTracks() ?? <RouteResult>[]
          : <RouteResult>[];
      emit(
        state.copyWith(
          RouteStatus.listLoaded,
          state.updateCnt + 1,
          _mergeLocalAndOnlineRoutes(localRoutes, onlineRoutes),
          clearErrorMessage: true,
        ),
      );
    } on Exception catch (error) {
      emit(
        state.copyWith(
          RouteStatus.listLoaded,
          state.updateCnt + 1,
          localRoutes,
          errorMessage: 'Online-Routen konnten nicht geladen werden: $error',
        ),
      );
    }
  }

  Future<void> _onImportRoute(
    ImportRoute event,
    Emitter<RouteState> emit,
  ) async {
    await _importRoute(emit, fromClipboard: false);
  }

  Future<void> _onImportRouteFromClipboard(
    ImportRouteFromClipboard event,
    Emitter<RouteState> emit,
  ) async {
    await _importRoute(emit, fromClipboard: true);
  }

  Future<void> _onImportExternalRouteFile(
    ImportExternalRouteFile event,
    Emitter<RouteState> emit,
  ) async {
    try {
      final route = _routeLogic.parseGpxBytes(
        event.bytes,
        fallbackName: event.fileName.replaceFirst(
          RegExp(r'\.gpx$', caseSensitive: false),
          '',
        ),
      );
      await _saveImportedRoute(
        route,
        emit,
        status: RouteStatus.externalRouteImported,
      );
    } on Exception catch (error) {
      _emitExternalRouteImportFailure(emit, error.toString());
    }
  }

  void _onExternalRouteFileOpenFailed(
    ExternalRouteFileOpenFailed event,
    Emitter<RouteState> emit,
  ) {
    _emitExternalRouteImportFailure(emit, event.message);
  }

  void _emitExternalRouteImportFailure(
    Emitter<RouteState> emit,
    String message,
  ) {
    emit(
      state.copyWith(
        RouteStatus.externalRouteImportFailed,
        state.updateCnt + 1,
        null,
        errorMessage: 'GPX-Datei konnte nicht importiert werden: $message',
      ),
    );
  }

  Future<void> _importRoute(
    Emitter<RouteState> emit, {
    required bool fromClipboard,
  }) async {
    try {
      final route = fromClipboard
          ? await _routeLogic.importRouteFromClipboard()
          : await _routeLogic.importRoute();
      if (route == null) return;

      await _saveImportedRoute(route, emit);
    } on Exception catch (error) {
      emit(
        state.copyWith(
          RouteStatus.importFailed,
          state.updateCnt + 1,
          null,
          errorMessage: 'Route konnte nicht importiert werden: $error',
        ),
      );
    }
  }

  Future<void> _saveImportedRoute(
    RouteResult route,
    Emitter<RouteState> emit, {
    RouteStatus status = RouteStatus.routeSaved,
  }) async {
    final repository = BusinessRepository.get();
    repository.saveRouteResult(route);
    final onlineRoutes = state.resultList
        .where((route) => route.isOnline)
        .toList();
    emit(
      state.copyWith(
        status,
        state.updateCnt + 1,
        _mergeLocalAndOnlineRoutes(repository.getAllResults(), onlineRoutes),
        clearErrorMessage: true,
      ),
    );
  }

  Future<void> _onMakeRoutePublic(
    MakeRoutePublic event,
    Emitter<RouteState> emit,
  ) async {
    emit(
      state.copyWith(
        RouteStatus.routePublicChecking,
        state.updateCnt + 1,
        state.resultList,
        clearErrorMessage: true,
      ),
    );

    try {
      final provider = _trackProvider;
      if (provider == null) {
        emit(
          state.copyWith(
            RouteStatus.routePublicFailed,
            state.updateCnt + 1,
            null,
            errorMessage:
                'Die Route konnte nicht öffentlich freigegeben werden.',
          ),
        );
        return;
      }

      try {
        RouteResult savedRoute;
        if (event.route.isOnline && event.route.onlineId != null) {
          savedRoute = event.route;
          await provider.setTrackPublic(event.route.onlineId!);
        } else {
          if (!_isAuthenticated()) {
            throw Exception(
              'Für das Teilen muss die Route online gespeichert werden. Bitte anmelden.',
            );
          }
          savedRoute = await provider
              .saveTrack(event.route)
              .timeout(_uploadTimeout);
          if (savedRoute.onlineId == null) {
            throw Exception('Die Serverantwort enthält keine Route-ID.');
          }
          await provider.setTrackPublic(savedRoute.onlineId!);
        }

        savedRoute.isOnline = true;
        savedRoute.isPublic = true;

        final localRoutes = BusinessRepository.get().getAllResults();
        final onlineRoutes = <RouteResult>[
          ...state.resultList.where(
            (route) => route.isOnline && route.onlineId != savedRoute.onlineId,
          ),
          savedRoute,
        ];
        emit(
          state.copyWith(
            RouteStatus.routeSaved,
            state.updateCnt + 1,
            _mergeLocalAndOnlineRoutes(localRoutes, onlineRoutes),
            clearErrorMessage: true,
          ),
        );
      } on Exception catch (error, stackTrace) {
        debugPrint('Öffentliches Teilen fehlgeschlagen: $error\n$stackTrace');
        emit(
          state.copyWith(
            RouteStatus.routePublicFailed,
            state.updateCnt + 1,
            null,
            errorMessage:
                'Route konnte nicht öffentlich freigegeben werden: $error',
          ),
        );
      }
    } on Exception {
      emit(
        state.copyWith(
          RouteStatus.routePublicFailed,
          state.updateCnt + 1,
          null,
          errorMessage: 'Die Route konnte nicht öffentlich freigegeben werden.',
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    await _routeFileSubscription?.cancel();
    await super.close();
  }
}
