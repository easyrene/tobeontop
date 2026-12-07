import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// Reine Geometrie-Helfer für Routen, ohne Zustand.
class RouteGeometry {
  RouteGeometry._();

  static const _earthRadiusMeters = 6371008.8;

  static double distance(LatLng a, LatLng b) => Geolocator.distanceBetween(
    a.latitude,
    a.longitude,
    b.latitude,
    b.longitude,
  );

  static bool isWithin(
      LatLng position,
      LatLng target, {
        double toleranceMeters = 3,
      }) =>
      distance(position, target) <= toleranceMeters;

  /// Beide Routen liegen jeweils komplett auf der anderen (innerhalb der Toleranz).
  static bool coverSamePath(
      List<LatLng> first,
      List<LatLng> second, {
        double toleranceMeters = 3,
      }) {
    if (first.isEmpty || second.isEmpty) return false;
    return _allPointsNearPath(first, second, toleranceMeters) &&
        _allPointsNearPath(second, first, toleranceMeters);
  }

  static bool _allPointsNearPath(
      List<LatLng> points,
      List<LatLng> path,
      double toleranceMeters,
      ) =>
      points.every((p) => _distanceToPath(p, path, toleranceMeters) <= toleranceMeters);

  /// Kürzeste Distanz zum Pfad. Bricht ab, sobald ein Segment innerhalb
  /// der Toleranz liegt (der genaue Wert ist dann nicht mehr relevant).
  static double _distanceToPath(
      LatLng point,
      List<LatLng> path,
      double earlyExitMeters,
      ) {
    if (path.length == 1) return distance(point, path.first);

    var nearest = double.infinity;
    for (var i = 1; i < path.length; i++) {
      nearest = math.min(nearest, distanceToSegment(point, path[i - 1], path[i]));
      if (nearest <= earlyExitMeters) return nearest;
    }
    return nearest;
  }

  /// Distanz Punkt zu Strecke (Cross-Track auf der Kugel).
  static double distanceToSegment(LatLng point, LatLng start, LatLng end) {
    final segmentDistance = distance(start, end);
    final pointDistance = distance(start, point);
    if (segmentDistance == 0 || pointDistance == 0) return pointDistance;

    final bearingDiff = _bearingRad(start, point) - _bearingRad(start, end);
    final angular = pointDistance / _earthRadiusMeters;

    final alongTrack = math.atan2(
      math.sin(angular) * math.cos(bearingDiff),
      math.cos(angular),
    ) *
        _earthRadiusMeters;

    if (alongTrack <= 0) return pointDistance;
    if (alongTrack >= segmentDistance) return distance(point, end);

    final crossTrackSine = math.sin(angular) * math.sin(bearingDiff);
    return (math.asin(crossTrackSine.clamp(-1.0, 1.0)) * _earthRadiusMeters).abs();
  }

  static double _bearingRad(LatLng from, LatLng to) =>
      Geolocator.bearingBetween(
        from.latitude,
        from.longitude,
        to.latitude,
        to.longitude,
      ) *
          math.pi /
          180;
}