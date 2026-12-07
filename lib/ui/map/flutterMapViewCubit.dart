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
      state.routeResult != null && state.isRouteLoaded && !state.isRecording;

  static LatLng? _routeStart(MapNavigationState state) {
    final points = state.routeResult?.routePoints;
    final start = points != null && points.isNotEmpty
        ? points.first
        : state.remainingLoadedRoutePoints.isNotEmpty
        ? state.remainingLoadedRoutePoints.first
        : null;
    return start == null ? null : LatLng(start.latitude, start.longitude);
  }

  static int _nearestIndex(List<RoutePoint> points, LatLng location) {
    if (points.isEmpty) return 0;
    final cosLat = math.cos(location.latitude * math.pi / 180.0);
    var nearest = 0;
    var nearestDistance = double.infinity;
    for (var i = 0; i < points.length; i++) {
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
    if (routeChanged) {
      _routeResult = mapState.routeResult;
      _remainingRoutePoints = mapState.remainingLoadedRoutePoints;
      emit(
        state.copyWith(
          routeId: routeId,
          clearRouteId: routeId == null,
          selectedRoutePointIndex: 0,
          following: reviewing
              ? false
              : routeId == null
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
    final points = mapBloc.state.remainingLoadedRoutePoints;
    final index = _nearestIndex(points, location);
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
