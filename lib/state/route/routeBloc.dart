import 'dart:async';

import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/businesslayer/routeLogic.dart';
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

class RouteBloc extends Bloc<RouteEvent, RouteState> {
  RouteBloc({RouteLogic? routeLogic})
    : _routeLogic = routeLogic ?? RouteLogic(),
      super(const RouteState(resultList: [])) {
    on<SaveTrack>(_onSaveRecordedTrack);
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
    RoutePoint point;
    BusinessRepository.get().saveRecordedRouteResult(event.result);
    List<Waypoint> points = BusinessRepository.get().getTempWaypoints();
    for(Waypoint w in points) {
      point = event.result.routePoints.firstWhere((p) =>
      p.latitude == w.latitude && p.longitude == w.longitude &&
          p.altitude == w.altitude);
      BusinessRepository.get().updateWaypoint(w, point);
    }
    List<RouteResult> list = BusinessRepository.get().getAllResults();
    emit(state.copyWith(RouteStatus.routeSaved, 0, list));
  }

  Future<void> _onGetAllRouteResults(
    GetAllRouteResults event,
    Emitter<RouteState> emit,
  ) async {
    List<RouteResult> list = BusinessRepository.get().getAllResults();
    emit(state.copyWith(RouteStatus.listLoaded, state.updateCnt + 1, list));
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
