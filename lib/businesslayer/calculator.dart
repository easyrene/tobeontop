import 'dart:math' as math;

class Calculator {
  static const double _earthRadiusMeters = 6371000;

  // Tunable thresholds — adjust based on real-world testing with your GPS/fusion accuracy
  static double minHorizontalMovementMeters = 0.5;
  static double minAltitudeChangeMeters = 0.1;

  static void init(int profile) {
    switch (profile) {
      case 0:
        minHorizontalMovementMeters = 0;
        minAltitudeChangeMeters = 0;
        break;
      case 1:
        minHorizontalMovementMeters = 0;
        minAltitudeChangeMeters = 0;
        break;
      case 2:
        minHorizontalMovementMeters = 0;
        minAltitudeChangeMeters = 0;
        break;
      case 3:
        minHorizontalMovementMeters = 0;
        minAltitudeChangeMeters = 0;
        break;
      default:
        break;
    }
  }


  static double horizontalDistance(
      double lat1,
      double lon1,
      double lat2,
      double lon2,
      ) {
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);

    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);

    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));

    return _earthRadiusMeters * c;
  }

  static double distance3D(
      double lat1,
      double lon1,
      double alt1,
      double lat2,
      double lon2,
      double alt2,
      ) {
    final horizontal = horizontalDistance(lat1, lon1, lat2, lon2);
    final verticalDiff = alt2 - alt1;
    return math.sqrt(horizontal * horizontal + verticalDiff * verticalDiff);
  }

  /// Result of a filtered movement calculation between two points.
  static MovementResult filteredMovement(double lat1, double lon1, double alt1, double lat2, double lon2, double alt2,) {
    final horizontal = horizontalDistance(lat1, lon1, lat2, lon2);
    final rawAltDiff = alt2 - alt1;

    // Ignore horizontal movement below the noise floor
    final filteredHorizontal = horizontal >= minHorizontalMovementMeters ? horizontal : 0.0;

    // Ignore altitude changes below the noise floor
    final filteredAltDiff = rawAltDiff.abs() >= minAltitudeChangeMeters ? rawAltDiff : 0.0;

    final distance = filteredHorizontal > 0
        ? math.sqrt(filteredHorizontal * filteredHorizontal + filteredAltDiff * filteredAltDiff) : 0.0;

    return MovementResult(
      distance: distance,
      ascent: filteredAltDiff > 0 ? filteredAltDiff : 0.0,
      descent: filteredAltDiff < 0 ? filteredAltDiff.abs() : 0.0,
      wasFiltered: horizontal < minHorizontalMovementMeters &&
          rawAltDiff.abs() < minAltitudeChangeMeters,
    );
  }

  static double _toRadians(double degrees) => degrees * (math.pi / 180);
}

class MovementResult {
  final double distance;
  final double ascent;
  final double descent;
  final bool wasFiltered; // true if this update was noise, not real movement

  const MovementResult({
    required this.distance,
    required this.ascent,
    required this.descent,
    required this.wasFiltered,
  });
}