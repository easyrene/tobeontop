import 'dart:math' as math;

import 'package:be_on_top/businesslayer/track/routeGeometry.dart';
import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:be_on_top/state/map/appendOnlyList.dart';
import 'package:be_on_top/state/map/trackingEngine.dart';
import 'package:latlong2/latlong.dart';

class TrackHandler {
  TrackHandler._internal();
  static final TrackHandler _instance = TrackHandler._internal();
  factory TrackHandler() => _instance;

  // Aufnahme
  List<RoutePoint> _recordedRoutePoints = [];
  List<LatLng> recordedPoints = [];
  List<FusionUpdate> pointCache = [];

  // Vorschau
  RouteResult? _previewRouteResult;

  // Gegner
  List<List<RoutePoint>> opponents = [[]];
  List<List<LatLng>> opponentPoints = [[]];
  List<LatLng> _nextOpponentPositions = [];

  RouteStats? stats;

  // ---------------------------------------------------------------- Aufnahme

  void createNewRoute() {
    // TODO: implement
  }

  void addTrackPointStart(FusionUpdate point) {
    addTrackPoints([LatLng(point.lat, point.lon)]);
    _recordedRoutePoints.add(TrackingEngine.toRoutePoint(point));
  }

  void addTrackPoints(List<LatLng> points) =>
      recordedPoints = appendTo(recordedPoints, points);

  void addTrackRoutePoints(List<RoutePoint> points) =>
      _recordedRoutePoints.addAll(points);

  void startNewRecording() => _clearRecording();

  void discardRoute() => _clearRecording();

  void _clearRecording() {
    recordedPoints = [];
    _recordedRoutePoints = [];
  }

  RouteResult getRecordedRoute(String name) {
    // TODO: recordedPoints / _recordedRoutePoints ins Ergebnis übernehmen
    return RouteResult()
      ..name = name
      ..date = DateTime.now();
  }

  Waypoint addWayPoint() {
    // TODO: Position aus letztem Punkt setzen und speichern
    return Waypoint()
      ..name = 'Waypoint ${_recordedRoutePoints.length + 1}'
      ..description = ''
      ..altitude = 0.0
      ..tempsave = true;
  }

  // ----------------------------------------------------------------- Vorschau

  void setPreviewRoute(RouteResult preview) => _previewRouteResult = preview;

  List<LatLng> get previewPoints => _previewRouteResult == null
      ? const []
      : _previewRouteResult!.routePoints
      .map((p) => LatLng(p.latitude, p.longitude))
      .toList();

  // -------------------------------------------------------------------- Cache

  void addCachePoint(FusionUpdate point) => pointCache.add(point);

  void addCachePoints(List<FusionUpdate> points) => pointCache.addAll(points);

  void clearCache() => pointCache.clear();

  bool cacheIsEmpty() => pointCache.isEmpty;

  List<FusionUpdate> getSortedCache() =>
      List<FusionUpdate>.of(pointCache)..sort((a, b) => a.id.compareTo(b.id));

  // ------------------------------------------------------------------- Gegner

  List<LatLng> getNextOpponentPositions() => _nextOpponentPositions;

  void updateNextOpponentPositions() {
    _nextOpponentPositions = [];
    if (_recordedRoutePoints.isEmpty) return;

    final elapsed = _recordedRoutePoints.last.time
        .difference(_recordedRoutePoints.first.time);

    for (var i = 0; i < opponentPoints.length; i++) {
      final positions = opponentPoints[i];
      if (positions.isEmpty) continue;

      final route = i < opponents.length ? opponents[i] : const <RoutePoint>[];
      final index = route.isEmpty
          ? 0
          : _indexAtElapsed(route, positions.length, elapsed);
      _nextOpponentPositions.add(positions[index]);
    }
  }

  /// Index des letzten Gegnerpunkts, der zur vergangenen Zeit [elapsed]
  /// bereits erreicht wurde (0, wenn noch keiner erreicht ist).
  int _indexAtElapsed(
      List<RoutePoint> route,
      int positionCount,
      Duration elapsed,
      ) {
    final start = route
        .map((p) => p.time)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final count = math.min(route.length, positionCount);

    var bestIndex = 0;
    Duration? bestElapsed;
    for (var j = 0; j < count; j++) {
      final t = route[j].time.difference(start);
      if (t <= elapsed && (bestElapsed == null || t >= bestElapsed)) {
        bestElapsed = t;
        bestIndex = j;
      }
    }
    return bestIndex;
  }

  // ---------------------------------------------------------------- Geometrie

  bool routesCoverSamePath(
      List<LatLng> firstRoute,
      List<LatLng> secondRoute, {
        double toleranceMeters = 3,
      }) =>
      RouteGeometry.coverSamePath(
        firstRoute,
        secondRoute,
        toleranceMeters: toleranceMeters,
      );

  bool isCurrentPositionAtRouteStart(
      LatLng currentPosition,
      List<LatLng> route, {
        double toleranceMeters = 3,
      }) =>
      route.isNotEmpty &&
          RouteGeometry.isWithin(
            currentPosition,
            route.first,
            toleranceMeters: toleranceMeters,
          );

  bool isCurrentPositionAtLocation(
      LatLng currentPosition,
      LatLng location, {
        double toleranceMeters = 3,
      }) =>
      RouteGeometry.isWithin(
        currentPosition,
        location,
        toleranceMeters: toleranceMeters,
      );
}