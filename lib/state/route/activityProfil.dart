import 'package:be_on_top/state/map/mapNavigationState.dart';

class ActivityProfile {
  const ActivityProfile({
    required this.movingSpeedMps,
    required this.minMoveMeters,
    required this.altHysteresisMeters,
    required this.altMedianWindow,
  });

  /// GPS-Geschwindigkeit, ab der "in Bewegung" gilt (Höhe und Distanz zählen erst dann)
  final double movingSpeedMps;
  /// Mindestabstand zum Ankerpunkt für die Distanzsumme
  final double minMoveMeters;
  final double altHysteresisMeters;
  /// Median-Fenster in Sekunden (1 Hz)
  final int altMedianWindow;

  static const hiking = ActivityProfile(
      movingSpeedMps: 0.5, minMoveMeters: 3.0, altHysteresisMeters: 3.0, altMedianWindow: 15);
  static const running = ActivityProfile(
      movingSpeedMps: 1.0, minMoveMeters: 3.0, altHysteresisMeters: 3.0, altMedianWindow: 15);
  static const cycling = ActivityProfile(
      movingSpeedMps: 0.8, minMoveMeters: 4.0, altHysteresisMeters: 3.0, altMedianWindow: 15);
  static const mountainBiking = ActivityProfile(
      movingSpeedMps: 0.8, minMoveMeters: 4.0, altHysteresisMeters: 4.0, altMedianWindow: 15);
  static const climbing = ActivityProfile(
      movingSpeedMps: 0.2, minMoveMeters: 1.5, altHysteresisMeters: 2.0, altMedianWindow: 9);

  static ActivityProfile of(ActivityModel m) => switch (m) {
    ActivityModel.hiking => hiking,
    ActivityModel.running => running,
    ActivityModel.cycling => cycling,
    ActivityModel.mountainBiking => mountainBiking,
    ActivityModel.climbing => climbing,
  };
}