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
    RouteLogic? routeLogic,
    TrackProvider? trackProvider,
    bool Function()? isAuthenticated,
  }) : _routeLogic = routeLogic ?? RouteLogic(),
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

  final RouteLogic _routeLogic;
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
      if (event.saveOnline) {
        final provider = _trackProvider;
        if (provider == null || !_isAuthenticated()) {
          throw Exception('Online-Speichern ist nur angemeldet möglich.');
        }
        _attachTemporaryWaypoints(event.result, repository.getTempWaypoints());
        final savedTrack = await provider
            .saveTrack(event.result)
            .timeout(_uploadTimeout);
        final list = [
          ...repository.getAllResults(),
          ...state.resultList.where(
            (track) => track.isOnline && track.onlineId != savedTrack.onlineId,
          ),
          savedTrack,
        ];
        emit(
          state.copyWith(
            RouteStatus.routeSaved,
            state.updateCnt + 1,
            list,
            clearErrorMessage: true,
          ),
        );
        return;
      }

      repository.saveRecordedRouteResult(event.result);
      final matches = _matchWaypoints(
        event.result.routePoints,
        repository.getTempWaypoints(),
      );
      for (final (waypoint, point) in matches) {
        repository.updateWaypoint(waypoint, point);
      }
      emit(
        state.copyWith(
          RouteStatus.routeSaved,
          state.updateCnt + 1,
          repository.getAllResults(),
          clearErrorMessage: true,
        ),
      );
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
        state.copyWith(RouteStatus.listLoaded, state.updateCnt + 1, [
          ...localRoutes,
          ...onlineRoutes,
        ], clearErrorMessage: true),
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
    emit(
      state.copyWith(
        status,
        state.updateCnt + 1,
        repository.getAllResults(),
        clearErrorMessage: true,
      ),
    );
  }

  @override
  Future<void> close() async {
    await _routeFileSubscription?.cancel();
    await super.close();
  }
}
