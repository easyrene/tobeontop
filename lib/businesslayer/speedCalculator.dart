class SpeedCalculator {
  /// Speed in m/s between two timestamped points.
  static double instantSpeed({
    required double distanceMeters,
    required DateTime previousTime,
    required DateTime currentTime,
  }) {
    final seconds = currentTime.difference(previousTime).inMilliseconds / 1000;
    if (seconds <= 0) return 0.0; // avoid divide-by-zero on duplicate timestamps
    return distanceMeters / seconds;
  }

  /// Convert m/s -> km/h
  static double toKmh(double metersPerSecond) => metersPerSecond * 3.6;

  /// Pace in seconds per km (running/hiking metric), from m/s.
  /// Returns null if not moving (avoids divide-by-zero / infinite pace).
  static double? paceSecondsPerKm(double metersPerSecond) {
    if (metersPerSecond <= 0) return null;
    return 1000 / metersPerSecond;
  }
}