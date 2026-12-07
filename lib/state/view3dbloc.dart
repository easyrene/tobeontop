import 'dart:async';
import 'dart:math' as math;

import 'package:be_on_top/businesslayer/view3dDataProvider.dart';
import 'package:be_on_top/businesslayer/httpProvider.dart';
import 'package:be_on_top/businesslayer/routingProvider.dart';
import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:be_on_top/domainlayer/outdoorActivity.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

export 'package:be_on_top/domainlayer/outdoorActivity.dart';

abstract class View3dEvent {
  const View3dEvent();
}

class View3dActivitySelected extends View3dEvent {
  const View3dActivitySelected(this.activity);

  final View3dActivity activity;
}

class View3dLocationUpdated extends View3dEvent {
  const View3dLocationUpdated(this.position, {required this.online});

  final FusionUpdate position;
  final bool online;
}

class View3dRefreshRequested extends View3dEvent {
  const View3dRefreshRequested();
}

class View3dState {
  const View3dState({
    this.activity = View3dActivity.hiking,
    this.position,
    this.peaks = const [],
    this.routes = const [],
    this.viaFerratas = const [],
    this.isLoading = false,
    this.isOffline = false,
    this.errorMessage,
  });

  final View3dActivity activity;
  final FusionUpdate? position;
  final List<PeakLocation> peaks;
  final List<OutdoorRouteData> routes;
  final List<ViaFerrataRoute> viaFerratas;
  final bool isLoading;
  final bool isOffline;
  final String? errorMessage;

  View3dState copyWith({
    View3dActivity? activity,
    FusionUpdate? position,
    List<PeakLocation>? peaks,
    List<OutdoorRouteData>? routes,
    List<ViaFerrataRoute>? viaFerratas,
    bool? isLoading,
    bool? isOffline,
    String? errorMessage,
    bool clearError = false,
  }) {
    return View3dState(
      activity: activity ?? this.activity,
      position: position ?? this.position,
      peaks: peaks ?? this.peaks,
      routes: routes ?? this.routes,
      viaFerratas: viaFerratas ?? this.viaFerratas,
      isLoading: isLoading ?? this.isLoading,
      isOffline: isOffline ?? this.isOffline,
      errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
    );
  }

  double distanceTo(double latitude, double longitude) {
    final current = position;
    if (current == null) return double.infinity;
    const earthRadius = 6371000.0;
    final startLat = current.lat * math.pi / 180;
    final endLat = latitude * math.pi / 180;
    final deltaLat = endLat - startLat;
    final deltaLon = (longitude - current.lon) * math.pi / 180;
    final a =
        math.pow(math.sin(deltaLat / 2), 2) +
        math.cos(startLat) *
            math.cos(endLat) *
            math.pow(math.sin(deltaLon / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
}

class View3dBloc extends Bloc<View3dEvent, View3dState> {
  View3dBloc({MapBloc? mapBloc, View3dDataSource? dataSource})
    : _mapBloc = mapBloc,
      _dataSource = dataSource ?? View3dDataProvider(),
      super(const View3dState()) {
    on<View3dActivitySelected>(_onActivitySelected);
    on<View3dLocationUpdated>(_onLocationUpdated);
    on<View3dRefreshRequested>(_onRefreshRequested);

    if (mapBloc != null) {
      _mapSubscription = mapBloc.stream.listen(_onMapStateChanged);
      final currentPosition = mapBloc.state.currentPosition;
      if (currentPosition != null) {
        add(
          View3dLocationUpdated(
            currentPosition,
            online: mapBloc.state.deviceIsOnline,
          ),
        );
      }
      if (mapBloc.state.gpsAvailable) {
        _startGpsTracking(mapBloc.state);
      } else {
        mapBloc.add(const CheckGPSAvailable());
      }
    }
  }

  final MapBloc? _mapBloc;
  final View3dDataSource _dataSource;
  StreamSubscription<MapNavigationState>? _mapSubscription;
  FusionUpdate? _lastQueryPosition;
  View3dActivity? _lastQueryActivity;
  DateTime? _lastQueryTime;
  bool _gpsStartRequested = false;
  int _requestId = 0;

  void _onMapStateChanged(MapNavigationState mapState) {
    final position = mapState.currentPosition;
    if (position != null) {
      add(View3dLocationUpdated(position, online: mapState.deviceIsOnline));
    }
    if (mapState.gpsAvailable) _startGpsTracking(mapState);
  }

  void _startGpsTracking(MapNavigationState mapState) {
    final mapBloc = _mapBloc;
    if (_gpsStartRequested ||
        mapBloc == null ||
        mapState.status == MapStatus.tracking) {
      return;
    }
    _gpsStartRequested = true;
    mapBloc.add(const StartGPSUpdate());
  }

  Future<void> _onActivitySelected(
    View3dActivitySelected event,
    Emitter<View3dState> emit,
  ) async {
    emit(
      state.copyWith(
        activity: event.activity,
        peaks: const [],
        routes: const [],
        viaFerratas: const [],
        isOffline: false,
        clearError: true,
      ),
    );
    final position = state.position;
    if (position != null) {
      await _loadData(
        position,
        event.activity,
        _mapBloc?.state.deviceIsOnline ?? true,
        emit,
      );
    }
  }

  Future<void> _onLocationUpdated(
    View3dLocationUpdated event,
    Emitter<View3dState> emit,
  ) async {
    if (!_isValidPosition(event.position)) return;
    emit(state.copyWith(position: event.position));
    if (_shouldLoad(event.position, state.activity)) {
      await _loadData(event.position, state.activity, event.online, emit);
    }
  }

  Future<void> _onRefreshRequested(
    View3dRefreshRequested event,
    Emitter<View3dState> emit,
  ) async {
    final position = state.position;
    if (position == null) {
      _mapBloc?.add(const CheckGPSAvailable());
      emit(
        state.copyWith(
          errorMessage:
              'Warte auf eine GPS-Position. Bitte Standortzugriff aktivieren.',
        ),
      );
      return;
    }
    await _loadData(
      position,
      state.activity,
      _mapBloc?.state.deviceIsOnline ?? true,
      emit,
    );
  }

  bool _shouldLoad(FusionUpdate position, View3dActivity activity) {
    if (_lastQueryActivity != activity || _lastQueryPosition == null) {
      return true;
    }
    final elapsed = DateTime.now().difference(_lastQueryTime!);
    return _distanceMeters(
              _lastQueryPosition!.lat,
              _lastQueryPosition!.lon,
              position.lat,
              position.lon,
            ) >=
            500 ||
        elapsed >= const Duration(minutes: 3);
  }

  bool _isValidPosition(FusionUpdate position) =>
      position.lat.isFinite &&
      position.lat >= -90 &&
      position.lat <= 90 &&
      position.lon.isFinite &&
      position.lon >= -180 &&
      position.lon <= 180 &&
      !(position.id == 0 && position.time == 0);

  Future<void> _loadData(
    FusionUpdate position,
    View3dActivity activity,
    bool online,
    Emitter<View3dState> emit,
  ) async {
    final requestId = ++_requestId;
    _lastQueryPosition = position;
    _lastQueryActivity = activity;
    _lastQueryTime = DateTime.now();
    emit(state.copyWith(isLoading: true, clearError: true));
    try {
      final result = await _dataSource.load(
        latitude: position.lat,
        longitude: position.lon,
        activity: activity,
        online: online,
      );
      if (requestId != _requestId || isClosed) return;
      emit(
        state.copyWith(
          peaks: result.peaks,
          routes: result.routes,
          viaFerratas: result.viaFerratas,
          isLoading: false,
          isOffline: result.isOffline,
          clearError: true,
        ),
      );
    } on Exception catch (error) {
      if (requestId != _requestId || isClosed) return;
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'Outdoor-Daten konnten nicht geladen werden: $error',
        ),
      );
    }
  }

  double _distanceMeters(
    double startLatitude,
    double startLongitude,
    double endLatitude,
    double endLongitude,
  ) {
    const earthRadius = 6371000.0;
    final startLat = startLatitude * math.pi / 180;
    final endLat = endLatitude * math.pi / 180;
    final deltaLat = endLat - startLat;
    final deltaLon = (endLongitude - startLongitude) * math.pi / 180;
    final a =
        math.pow(math.sin(deltaLat / 2), 2) +
        math.cos(startLat) *
            math.cos(endLat) *
            math.pow(math.sin(deltaLon / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  @override
  Future<void> close() async {
    await _mapSubscription?.cancel();
    return super.close();
  }
}
