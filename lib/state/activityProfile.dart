import 'map/mapNavigationState.dart';

class ActivityProfile {
  const ActivityProfile({
    required this.movingSpeedMps,
    required this.minMoveMeters,
    required this.altHysteresisMeters,
    required this.altMedianWindow,
    required this.demHysteresisMeters,
    required this.demMedianWindow,
    required this.maxVerticalSpeedMps,
    this.gpsShadowWindow,
  });

  /// GPS-Geschwindigkeit, ab der "in Bewegung" gilt (Höhe und Distanz zählen erst dann).
  final double movingSpeedMps;

  /// Mindestabstand zum Ankerpunkt für die Distanzsumme (filtert Stillstands-Jitter).
  final double minMoveMeters;

  /// Höhe aus der GPS-Messung (Fallback ohne Höhenmodell): Hysterese und Median-Fenster.
  /// Die GPS-Höhe rauscht stark, deshalb ein langes Fenster (1 Hz, also Sekunden).
  final double altHysteresisMeters;
  final int altMedianWindow;

  /// Höhe aus dem Höhenmodell: rauscht kaum, daher kleines Fenster und kleine Hysterese.
  final double demHysteresisMeters;
  final int demMedianWindow;

  /// Maximale Höhenänderung pro Sekunde für Plausibilitätsprüfungen.
  final double maxVerticalSpeedMps;

  /// Unkalibrierte Grenzen des Debug-Vergleichs; kein Einfluss auf Tourdaten.
  final ({int maxAgeSeconds, double? maxDistanceMeters})? gpsShadowWindow;

  static const hiking = ActivityProfile(
    movingSpeedMps: 0.5,
    minMoveMeters: 3.0,
    altHysteresisMeters: 5.0,
    altMedianWindow: 45,
    demHysteresisMeters: 2.0,
    demMedianWindow: 5,
    maxVerticalSpeedMps: 2.5,
    gpsShadowWindow: (maxAgeSeconds: 18, maxDistanceMeters: 25.0),
  );
  static const running = ActivityProfile(
    movingSpeedMps: 1.0,
    minMoveMeters: 3.0,
    altHysteresisMeters: 5.0,
    altMedianWindow: 45,
    demHysteresisMeters: 2.0,
    demMedianWindow: 5,
    maxVerticalSpeedMps: 3.0,
    gpsShadowWindow: (maxAgeSeconds: 12, maxDistanceMeters: 35.0),
  );
  static const cycling = ActivityProfile(
    movingSpeedMps: 0.8,
    minMoveMeters: 4.0,
    altHysteresisMeters: 5.0,
    altMedianWindow: 45,
    demHysteresisMeters: 2.0,
    demMedianWindow: 5,
    maxVerticalSpeedMps: 4.0,
    gpsShadowWindow: (maxAgeSeconds: 10, maxDistanceMeters: 60.0),
  );
  static const mountainBiking = ActivityProfile(
    movingSpeedMps: 0.8,
    minMoveMeters: 4.0,
    altHysteresisMeters: 5.0,
    altMedianWindow: 45,
    demHysteresisMeters: 2.5,
    demMedianWindow: 5,
    maxVerticalSpeedMps: 5.0,
    gpsShadowWindow: (maxAgeSeconds: 10, maxDistanceMeters: 40.0),
  );
  static const climbing = ActivityProfile(
    movingSpeedMps: 0.2,
    minMoveMeters: 1.5,
    altHysteresisMeters: 2.0,
    altMedianWindow: 15,
    demHysteresisMeters: 1.5,
    demMedianWindow: 3,
    maxVerticalSpeedMps: 3.0,
    gpsShadowWindow: (maxAgeSeconds: 12, maxDistanceMeters: null),
  );

  static ActivityProfile of(ActivityModel model) => switch (model) {
    ActivityModel.hiking => hiking,
    ActivityModel.running => running,
    ActivityModel.cycling => cycling,
    ActivityModel.mountainBiking => mountainBiking,
    ActivityModel.climbing => climbing,
  };

  static ActivityModel? modelForKey(String? key) {
    for (final model in ActivityModel.values) {
      if (activityModelName(model) == key) return model;
    }
    return null;
  }

  static String activityModelName(ActivityModel model) {
    switch (model) {
      case ActivityModel.hiking:
        return 'HIKING';
      case ActivityModel.cycling:
        return 'CYCLING';
      case ActivityModel.mountainBiking:
        return 'MOUNTAIN_BIKING';
      case ActivityModel.climbing:
        return 'CLIMBING';
      case ActivityModel.running:
        return 'RUNNING';
    }
  }

}