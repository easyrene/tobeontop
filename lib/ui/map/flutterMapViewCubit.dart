import 'dart:math' as math;

import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

class FlutterMapViewState extends Equatable {
  const FlutterMapViewState({
    this.following = true,
    this.selectedRoutePointIndex = 0,
    this.mapAttached = false,
    this.waypointRevision = 0,
    this.routeId,
  });

  final bool following;
  final int selectedRoutePointIndex;
  final bool mapAttached;
  final int waypointRevision;
  final int? routeId;

  FlutterMapViewState copyWith({
    bool? following,
    int? selectedRoutePointIndex,
    bool? mapAttached,
    int? waypointRevision,
    int? routeId,
    bool clearRouteId = false,
  }) {
    return FlutterMapViewState(
      following: following ?? this.following,
      selectedRoutePointIndex:
          selectedRoutePointIndex ?? this.selectedRoutePointIndex,
      mapAttached: mapAttached ?? this.mapAttached,
      waypointRevision: waypointRevision ?? this.waypointRevision,
      routeId: clearRouteId ? null : (routeId ?? this.routeId),
    );
  }

  @override
  List<Object?> get props => [
    following,
    selectedRoutePointIndex,
    mapAttached,
    waypointRevision,
    routeId,
  ];
}

class FlutterMapViewCubit extends Cubit<FlutterMapViewState> {
  static const double routeReviewZoom = 14;

  FlutterMapViewCubit({
    required this.mapBloc,
    required MapNavigationState initialState,
  }) : super(
         FlutterMapViewState(
           following: !_isReviewing(initialState),
           selectedRoutePointIndex: _firstValidIndex(
             initialState.loadedRoutePoints,
           ),
           routeId: initialState.routeResult?.id,
         ),
       ) {
    _routeResult = initialState.routeResult;
    _remainingRoutePoints = initialState.remainingLoadedRoutePoints;
    _wasReviewing = _isReviewing(initialState);
    if (_wasReviewing) _pendingRouteCenter = _routeStart(initialState);
  }

  final MapBloc mapBloc;
  final MapController controller = MapController();
  final GlobalKey mapKey = GlobalKey();
  RouteResult? _routeResult;
  List<RoutePoint> _remainingRoutePoints = const [];
  bool _wasReviewing = false;
  bool _routeCenterScheduled = false;
  LatLng? _pendingRouteCenter;

  static bool _isReviewing(MapNavigationState state) =>
      state.isRouteLoaded &&
      !state.showRecordedElevation &&
      state.loadedRoutePoints.any((point) => point.hasValidCoordinates);

  static int _firstValidIndex(List<RoutePoint> points) {
    final index = points.indexWhere((point) => point.hasValidCoordinates);
    return index < 0 ? 0 : index;
  }

  static LatLng? _routeStart(MapNavigationState state) {
    final points = state.loadedRoutePoints;
    final start = points
        .where((point) => point.hasValidCoordinates)
        .firstOrNull;
    return start == null ? null : LatLng(start.latitude, start.longitude);
  }

  static int? _nearestIndex(List<RoutePoint> points, LatLng location) {
    if (!location.latitude.isFinite ||
        !location.longitude.isFinite ||
        location.latitude < -90 ||
        location.latitude > 90 ||
        location.longitude < -180 ||
        location.longitude > 180) {
      return null;
    }
    final cosLat = math.cos(location.latitude * math.pi / 180.0);
    int? nearest;
    var nearestDistance = double.infinity;
    for (var i = 0; i < points.length; i++) {
      if (!points[i].hasValidCoordinates) continue;
      final dy = points[i].latitude - location.latitude;
      final dx = (points[i].longitude - location.longitude) * cosLat;
      final distance = dx * dx + dy * dy;
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = i;
      }
    }
    return nearest;
  }

  void onMapStateChanged(MapNavigationState mapState) {
    final routeId = mapState.routeResult?.id;
    final reviewing = _isReviewing(mapState);
    final routeChangedToReview =
        reviewing &&
        (!_wasReviewing ||
            routeId != state.routeId ||
            !identical(mapState.routeResult, _routeResult));
    final routeChanged =
        routeId != state.routeId ||
        !identical(mapState.routeResult, _routeResult) ||
        !identical(mapState.remainingLoadedRoutePoints, _remainingRoutePoints);
    final reviewModeChanged = reviewing != _wasReviewing;
    if (routeChanged) {
      _routeResult = mapState.routeResult;
      _remainingRoutePoints = mapState.remainingLoadedRoutePoints;
    }
    if (routeChanged || reviewModeChanged) {
      emit(
        state.copyWith(
          routeId: routeId,
          clearRouteId: routeId == null,
          selectedRoutePointIndex: routeChanged
              ? _firstValidIndex(mapState.loadedRoutePoints)
              : null,
          following: reviewing
              ? false
              : reviewModeChanged || routeId == null
              ? true
              : state.following,
        ),
      );
    }
    if (routeChangedToReview) _pendingRouteCenter = _routeStart(mapState);
    _wasReviewing = reviewing;

    _centerOnPendingRoute();
    _followIfNeeded(mapState);
  }

  void setFollowing(bool following) {
    if (state.following == following) return;
    emit(state.copyWith(following: following));
  }

  void setMapAttached(bool attached) {
    if (state.mapAttached == attached) return;
    emit(state.copyWith(mapAttached: attached));
    if (attached) _centerOnPendingRoute();
  }

  void onMapReady() {
    setMapAttached(true);
    mapBloc.add(MapReady());
    _followIfNeeded(mapBloc.state);
  }

  void handleRoutePointPointerMove(PointerMoveEvent event) {
    if (!state.mapAttached) return;
    final renderObject = mapKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox) return;

    final mapOffset = renderObject.globalToLocal(event.position);
    final location = controller.camera.screenOffsetToLatLng(mapOffset);
    final points = mapBloc.state.loadedRoutePoints;
    final index = _nearestIndex(points, location);
    if (index == null) return;
    if (index != state.selectedRoutePointIndex) {
      emit(state.copyWith(selectedRoutePointIndex: index));
    }
  }

  void centerOnMe() {
    final position = mapBloc.state.currentPosition;
    if (position == null || !state.mapAttached) return;
    setFollowing(true);
    controller.move(LatLng(position.lat, position.lon), 16);
  }

  void zoomIn() {
    if (!state.mapAttached) return;
    final camera = controller.camera;
    controller.move(camera.center, (camera.zoom + 1).clamp(3.0, 22.0));
  }

  void zoomOut() {
    if (!state.mapAttached) return;
    final camera = controller.camera;
    controller.move(camera.center, camera.zoom - 1);
  }

  void toggleRouteWaypoints() {
    mapBloc.add(
      RouteWaypointsVisibilityChanged(!mapBloc.state.showRouteWaypoints),
    );
  }

  void waypointCreated() {
    emit(state.copyWith(waypointRevision: state.waypointRevision + 1));
  }

  void selectRoutePointIndex(int index) {
    final points = mapBloc.state.loadedRoutePoints;
    if (points.isEmpty) return;
    final clamped = index.clamp(0, points.length - 1).toInt();
    if (!points[clamped].hasValidCoordinates) return;
    if (clamped == state.selectedRoutePointIndex) return;
    emit(state.copyWith(selectedRoutePointIndex: clamped));
  }

  void _followIfNeeded(MapNavigationState mapState) {
    if (!state.following || !state.mapAttached) return;
    final position = mapState.currentPosition;
    if (position == null) return;
    controller.move(LatLng(position.lat, position.lon), controller.camera.zoom);
  }

  void _centerOnPendingRoute() {
    if (_pendingRouteCenter == null ||
        !state.mapAttached ||
        _routeCenterScheduled) {
      return;
    }

    _routeCenterScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _routeCenterScheduled = false;
      final routeCenter = _pendingRouteCenter;
      if (routeCenter == null || !state.mapAttached || isClosed) return;
      _pendingRouteCenter = null;
      controller.move(routeCenter, routeReviewZoom);
    });
  }

  @override
  Future<void> close() {
    controller.dispose();
    return super.close();
  }
}
