import 'dart:math' as math;

import 'package:be_on_top/businesslayer/calculator.dart';
import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import '../activityProfile.dart';
import 'appendOnlyList.dart';

typedef ElevationLookup = double? Function(double lat, double lon);
typedef GpsFixCallback = void Function(double lat, double lon);

/// Eingaben, die sich während eines Berechnungslaufs nicht ändern.
class TrackingContext {
  const TrackingContext({
    required this.profile,
    required this.isRecording,
    required this.isMoving,
    required this.demDownloadAllowed,
  });

  final ActivityProfile profile;
  final bool isRecording;
  final bool isMoving;
  final bool demDownloadAllowed;
}

/// Zwischenergebnis eines Berechnungslaufs (startet mit dem aktuellen State).
class TrackingProgress {
  TrackingProgress(
    RouteStats s,
    this.position,
    this.movementDuration,
    this.totalDuration,
  ) : speed = s.speed,
      minSpeed = s.minSpeed,
      maxSpeed = s.maxSpeed,
      distance = s.totalDistance,
      ascent = s.totalAscent,
      descent = s.totalDescent,
      highest = s.highestPoint,
      lowest = s.lowestPoint;

  FusionUpdate? position;
  int movementDuration;
  int totalDuration;
  double speed, minSpeed, maxSpeed, distance, ascent, descent, highest, lowest;
  final newTrack = <LatLng>[];
  final newPoints = <RoutePoint>[];
}

/// Statistik eines geladenen Tracks.
class LoadedRouteSummary {
  const LoadedRouteSummary(this.stats, this.speedTotal, this.sampleCount);

  final RouteStats stats;
  final double speedTotal;
  final int sampleCount;
}

class RouteElevationProgress {
  RouteElevationProgress(
    List<RoutePoint> points, {
    ActivityProfile profile = ActivityProfile.hiking,
  }) : elevation = List<double>.filled(points.length, 0.0),
       ascent = List<double>.filled(points.length, 0.0),
       descent = List<double>.filled(points.length, 0.0) {
    final filter = _ElevationFilter(
      profile: profile,
      windowSize: profile.altMedianWindow,
    );
    double? reference;
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final filtered = filter.add(
        point.altitude,
        latitude: point.latitude,
        longitude: point.longitude,
        timeMs: point.time.millisecondsSinceEpoch,
      );
      elevation[i] = filtered;
      ascent[i] = i == 0 ? 0 : ascent[i - 1];
      descent[i] = i == 0 ? 0 : descent[i - 1];

      reference ??= filtered;
      final difference = filtered - reference;
      if (difference.abs() >= profile.altHysteresisMeters) {
        if (difference > 0) {
          ascent[i] += difference;
        } else {
          descent[i] -= difference;
        }
        reference = filtered;
      }
    }
  }

  final List<double> elevation;
  final List<double> ascent;
  final List<double> descent;

  double get highest {
    var value = double.negativeInfinity;
    for (final altitude in elevation) {
      value = math.max(value, altitude);
    }
    return elevation.isEmpty ? 0 : value;
  }

  double get lowest {
    var value = double.infinity;
    for (final altitude in elevation) {
      value = math.min(value, altitude);
    }
    return elevation.isEmpty ? 0 : value;
  }
}

class _ElevationFilter {
  _ElevationFilter({required this.profile, required this.windowSize});

  static const double _maxGrade = 2.0;
  static const double _minimumChangeAllowanceMeters = 12.0;
  static const double _maxTimeAllowanceMeters = 20.0;

  final ActivityProfile profile;
  final int windowSize;
  final List<double> _window = [];
  final List<double> _sortScratch = [];
  double? _lastAcceptedAltitude;
  double? _lastAcceptedLatitude;
  double? _lastAcceptedLongitude;
  int? _lastAcceptedTimeMs;
  double? _lastFilteredAltitude;

  double add(
    double altitude, {
    required double latitude,
    required double longitude,
    required int timeMs,
  }) {
    if (!altitude.isFinite ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        windowSize < 1) {
      return _lastFilteredAltitude ?? 0;
    }

    final previousAltitude = _lastAcceptedAltitude;
    final previousLatitude = _lastAcceptedLatitude;
    final previousLongitude = _lastAcceptedLongitude;
    if (previousAltitude != null &&
        previousLatitude != null &&
        previousLongitude != null) {
      final distance = Calculator.horizontalDistance(
        latitude,
        longitude,
        previousLatitude,
        previousLongitude,
      );
      final elapsedSeconds = _lastAcceptedTimeMs == null || timeMs <= 0
          ? 0.0
          : math.max(0, timeMs - _lastAcceptedTimeMs!) / 1000.0;
      final allowedChange =
          _minimumChangeAllowanceMeters +
          distance * _maxGrade +
          math.min(
            elapsedSeconds * profile.maxVerticalSpeedMps,
            _maxTimeAllowanceMeters,
          );
      if ((altitude - previousAltitude).abs() > allowedChange) {
        return _lastFilteredAltitude ?? previousAltitude;
      }
    }

    _lastAcceptedAltitude = altitude;
    _lastAcceptedLatitude = latitude;
    _lastAcceptedLongitude = longitude;
    _lastAcceptedTimeMs = timeMs > 0 ? timeMs : null;
    _window.add(altitude);
    if (_window.length > windowSize) {
      _window.removeRange(0, _window.length - windowSize);
    }
    _sortScratch
      ..clear()
      ..addAll(_window)
      ..sort();
    _lastFilteredAltitude = _sortScratch[_sortScratch.length ~/ 2];
    return _lastFilteredAltitude!;
  }
}

/// Reine Berechnungslogik für Tracking (Distanz, Höhe, Geschwindigkeit,
/// Dauer). Kennt weder Bloc noch Widgets und ist dadurch einzeln testbar.
class TrackingEngine {
  TrackingEngine({required this.elevationAt, this.onGpsFix});

  static const double minMovementThreshold = 1.0;
  static const int _maxDeadReckoningDurationMs = 120000;
  static const int _deadReckoningPointIntervalMs = 1000;
  static const double _maxDeadReckoningAccuracyMeters = 30;

  static const double loadedRoutePointMatchDistanceMeters = 5.0;

  final ElevationLookup elevationAt;

  /// Wird bei jedem GPS-Fix aufgerufen, wenn Höhendaten geladen werden dürfen.
  final GpsFixCallback? onGpsFix;

  FusionUpdate? _lastDistancePosition;
  int _speedSampleCount = 0;
  double _speedTotalMps = 0;
  int? _trackingStartTimeMs;
  int? _lastPositionTimeMs;
  int? _lastGpsUpdateTimeMs;
  int? _lastDeadReckoningPointTimeMs;
  int _movementDurationMs = 0;
  int _lastProcessedId = 0;
  double? _altRef;
  _ElevationFilter? _elevationFilter;
  bool? _altFromDem;
  ActivityProfile? _altProfile;

  /// Ankerpunkt für die Distanzsumme (Original-GPS-Position des letzten gezählten Punkts).
  double? _anchorLat;
  double? _anchorLon;

  // ---------------------------------------------------------------------------
  // Zustand
  // ---------------------------------------------------------------------------

  void resetVariables() {
    _lastDistancePosition = null;
    _trackingStartTimeMs = null;
    _lastPositionTimeMs = null;
    _lastGpsUpdateTimeMs = null;
    _lastDeadReckoningPointTimeMs = null;
    _movementDurationMs = 0;
    _lastProcessedId = 0;
    _altRef = null;
    _anchorLat = null;
    _anchorLon = null;
    _elevationFilter = null;
    _altFromDem = null;
    _altProfile = null;
  }

  void resetAll() {
    resetVariables();
    seedSpeedSamples(0, 0);
  }

  void resetDurations() {
    _trackingStartTimeMs = null;
    _lastPositionTimeMs = null;
    _movementDurationMs = 0;
  }

  void seedSpeedSamples(int count, double total) {
    _speedSampleCount = count;
    _speedTotalMps = total;
  }

  double averageSpeed({required double fallback}) =>
      _speedSampleCount == 0 ? fallback : _speedTotalMps / _speedSampleCount;

  // ---------------------------------------------------------------------------
  // Verarbeitung
  // ---------------------------------------------------------------------------

  TrackingProgress process(
    Iterable<FusionUpdate> updates, {
    required TrackingProgress initial,
    required TrackingContext context,
  }) {
    for (final u in updates) {
      _step(initial, u, context);
    }
    return initial;
  }

  /// Verarbeitet genau ein Update.
  void _step(TrackingProgress p, FusionUpdate u, TrackingContext c) {
    // Fehler-Event überspringen
    if (u.id == 0 && u.time == 0) return;

    // Neue Session: nativer Zähler neu gestartet (ID 1, z. B. Mock oder Service-Neustart)
    // oder die Zeit läuft rückwärts (simulierte Zeit des Mocks war weiter als die echte Uhr)
    final last = _lastDistancePosition;
    if (u.id == 1 || (last != null && u.time < last.time)) {
      resetAll();
      p.position = null;
    }

    // Bereits verarbeitete Updates überspringen
    if (u.id != 0 && u.id <= _lastProcessedId) return;
    if (u.id > _lastProcessedId) _lastProcessedId = u.id;

    final previous = p.position ?? _lastDistancePosition;
    final horizontal = previous == null
        ? 0.0
        : Calculator.horizontalDistance(
            u.lat,
            u.lon,
            previous.lat,
            previous.lon,
          );
    final sanitizedSpeed = _sanitizeSpeedMps(u);
    final candidateSpeedMps =
        _safeReportedSpeedMps(u, sanitizedSpeed ?? 0.0);
    final stationarySpeedNoise =
        !c.isMoving &&
        horizontal <= minMovementThreshold &&
        candidateSpeedMps < 1.0;
    final speedMps = stationarySpeedNoise ? 0.0 : sanitizedSpeed ?? 0.0;
    final reportedSpeedMps =
        stationarySpeedNoise ? 0.0 : candidateSpeedMps;
    final plausible = _plausibleDistance(
      u,
      previous,
      c.profile,
      reportedSpeedMps: reportedSpeedMps,
    );

    if (c.isRecording) {
      _updateDurations(
        p,
        u.time,
        movementDetected:
            c.isMoving || speedMps > 0.0 || horizontal > minMovementThreshold,
      );
    }

    if (u.isGpsUpdate && previous != null && horizontal > plausible) return;

    p.position = u.copyWith(speedMps: speedMps);
    p.speed = speedMps;

    if (!u.isGpsUpdate) {
      _recordDeadReckoningPoint(p, u, c);
      return;
    }

    _lastGpsUpdateTimeMs = u.time;

    if (c.demDownloadAllowed) {
      onGpsFix?.call(
        u.originalGpsLatitude ?? u.lat,
        u.originalGpsLongitude ?? u.lon,
      );
    }

    // Erster Fix dient nur als Positionsanker, nicht als zurückgelegte Strecke.
    if (previous == null) {
      if (c.isRecording) _setDistanceAnchor(u);
      return;
    }
    if (sanitizedSpeed != null) _trackSpeed(p, speedMps);
    _lastDistancePosition = u;

    // "In Bewegung" nach der Doppler-Geschwindigkeit des GPS, unabhängig vom Filterzustand
    final moving =
        reportedSpeedMps > c.profile.movingSpeedMps;

    // Höhe: Extremwerte immer, Auf-/Abstieg nur während der Aufzeichnung
    final alt = _altitudeFor(u, c.profile);
    if (alt != null) _trackExtremes(p, alt);

    if (!c.isRecording) return;

    if (alt != null) {
      _countAscentDescent(
        p,
        alt,
        moving: moving,
        hysteresis: c.profile.altHysteresisMeters,
      );
    }

    _accumulateDistance(
      p,
      u,
      c.profile,
      previous: previous,
      reportedSpeedMps: reportedSpeedMps,
    );

    p.newTrack.add(LatLng(u.lat, u.lon));
    p.newPoints.add(
      toRoutePoint(u.copyWith(speedMps: speedMps), altitude: alt),
    );
  }

  void _recordDeadReckoningPoint(
    TrackingProgress progress,
    FusionUpdate update,
    TrackingContext context,
  ) {
    final lastGpsTime = _lastGpsUpdateTimeMs;
    if (!context.isRecording ||
        lastGpsTime == null ||
        update.time - lastGpsTime > _maxDeadReckoningDurationMs ||
        update.horizontalAccuracyMeters > _maxDeadReckoningAccuracyMeters ||
        progress.position == null) {
      return;
    }

    final lastPointTime = _lastDeadReckoningPointTimeMs;
    if (lastPointTime != null &&
        update.time - lastPointTime < _deadReckoningPointIntervalMs) {
      return;
    }

    final position = progress.position!;
    _accumulateDistance(
      progress,
      position,
      context.profile,
      reportedSpeedMps: _safeReportedSpeedMps(position, position.speedMps),
    );
    progress.newTrack.add(LatLng(position.lat, position.lon));
    progress.newPoints.add(toRoutePoint(position));
    _lastDeadReckoningPointTimeMs = update.time;
  }

  // ---------------------------------------------------------------------------
  // Teilschritte
  // ---------------------------------------------------------------------------

  void _trackSpeed(TrackingProgress p, double speedMps) {
    if (speedMps > p.maxSpeed) {
      p.maxSpeed = speedMps;
    }
    if (speedMps > 0 && (p.minSpeed == 0 || speedMps < p.minSpeed)) {
      p.minSpeed = speedMps;
    }
    _speedSampleCount++;
    _speedTotalMps += speedMps;
  }

  void _trackExtremes(TrackingProgress p, double alt) {
    if (alt > p.highest) p.highest = alt;
    if (alt < p.lowest || p.lowest == 0) p.lowest = alt;
  }

  /// Auf-/Abstieg: Median-Glättung + Hysterese. Bei GPS-Höhe nur während der Bewegung. Im
  /// Stillstand (z. B. beim Drehen des Handys) wird nichts gezählt, die Referenz bleibt aber
  /// stehen: Würde man sie nachziehen, gingen langsame Anstiege (Schieben) verloren, schnelle
  /// Abstiege nicht, und Auf- und Abstieg wären auf einer Runde ungleich. Die Modellhöhe
  /// hängt nur von der Position ab, dort fällt das Gate weg.
  void _countAscentDescent(
    TrackingProgress p,
    double alt, {
    required bool moving,
    required double hysteresis,
  }) {
    final ref = _altRef ??= alt;
    if (_altFromDem != true && !moving) return;

    final delta = alt - ref;
    if (delta.abs() < hysteresis) return;

    if (delta > 0) {
      p.ascent += delta;
    } else {
      p.descent -= delta;
    }
    _altRef = alt;
  }

  /// Distanz: akzeptierte GPS-Positionen plus gefilterte IMU-Prädiktionen. Stillstands-Jitter
  /// bleibt unter der Schwelle, und verpasste Strecke wird beim nächsten Fix nachgeholt.
  void _accumulateDistance(
    TrackingProgress p,
    FusionUpdate u,
    ActivityProfile profile, {
    FusionUpdate? previous,
    required double reportedSpeedMps,
  }) {
    final gLat = u.isGpsUpdate ? u.originalGpsLatitude! : u.lat;
    final gLon = u.isGpsUpdate ? u.originalGpsLongitude! : u.lon;
    if (_anchorLat == null || _anchorLon == null) {
      if (previous == null) {
        _setDistanceAnchor(u);
        return;
      } else {
        _setDistanceAnchor(previous);
      }
    }

    final d = Calculator.horizontalDistance(
      gLat,
      gLon,
      _anchorLat!,
      _anchorLon!,
    );
    final minMove = reportedSpeedMps > profile.movingSpeedMps
        ? math.max(minMovementThreshold, u.horizontalAccuracyMeters * 0.6)
        : math.max(profile.minMoveMeters, u.horizontalAccuracyMeters * 0.6);
    if (d >= minMove) {
      p.distance += d;
      _anchorLat = gLat;
      _anchorLon = gLon;
    }
  }

  void _setDistanceAnchor(FusionUpdate update) {
    _anchorLat = update.isGpsUpdate ? update.originalGpsLatitude! : update.lat;
    _anchorLon = update.isGpsUpdate ? update.originalGpsLongitude! : update.lon;
  }

  void _updateDurations(
    TrackingProgress p,
    int timestampMs, {
    required bool movementDetected,
  }) {
    if (timestampMs <= 0) return;

    final lastTs = _lastPositionTimeMs;
    if (_trackingStartTimeMs == null ||
        (lastTs != null && timestampMs < lastTs)) {
      _trackingStartTimeMs = timestampMs;
      _lastPositionTimeMs = timestampMs;
      _movementDurationMs = 0;
      p.movementDuration = 0;
      p.totalDuration = 0;
      return;
    }

    if (lastTs != null) {
      final elapsedMs = timestampMs - lastTs;
      if (elapsedMs > 0 && movementDetected) _movementDurationMs += elapsedMs;
    }
    _lastPositionTimeMs = timestampMs;
    p.movementDuration = _movementDurationMs;
    p.totalDuration = timestampMs - _trackingStartTimeMs!;
  }

  /// Größte Strecke zwischen zwei Fixes, die noch als plausibel gilt.
  double _plausibleDistance(
    FusionUpdate u,
    FusionUpdate? previous,
    ActivityProfile profile, {
    required double reportedSpeedMps,
  }) {
    final accuracyAllowance = u.horizontalAccuracyMeters * 2.0;
    final elapsedSeconds = previous == null
        ? 0.0
        : math.max(0.0, (u.time - previous.time) / 1000.0);
    final gapSpeedAllowance = elapsedSeconds > 10
        ? profile.movingSpeedMps * 4 * elapsedSeconds
        : 0.0;
    final speedAllowance =
        math.max(
          reportedSpeedMps * math.max(10.0, elapsedSeconds),
          gapSpeedAllowance,
        ) +
        accuracyAllowance;
    return math.max(
      minMovementThreshold,
      math.max(accuracyAllowance, speedAllowance),
    );
  }

  double _safeReportedSpeedMps(FusionUpdate update, double fallback) {
    final speed = update.originalGpsSpeedMps;
    return speed != null && speed.isFinite && speed >= 0 ? speed : fallback;
  }

  double? _sanitizeSpeedMps(FusionUpdate u) {
    double rawSpeedMps = u.speedMps;
    final gpsSpeedMps = u.originalGpsSpeedMps;
    if ((!rawSpeedMps.isFinite || rawSpeedMps == 0) &&
        gpsSpeedMps != null &&
        gpsSpeedMps.isFinite &&
        gpsSpeedMps >= 0) {
      rawSpeedMps = gpsSpeedMps;
    }
    if (!rawSpeedMps.isFinite || rawSpeedMps < 0) return null;
    return rawSpeedMps;
  }

  // ---------------------------------------------------------------------------
  // Höhe
  // ---------------------------------------------------------------------------

  /// Höhe für die Statistik: bevorzugt aus dem Höhenmodell an der Roh-GPS-Position, sonst die
  /// rohe GPS-Höhe. Bei einem Quellenwechsel werden Fenster und Referenz zurückgesetzt, weil
  /// die Höhenbezüge um bis zu ~50 m abweichen können.
  double? _altitudeFor(FusionUpdate u, ActivityProfile profile) {
    double? dem;
    try {
      dem = elevationAt(
        u.originalGpsLatitude ?? u.lat,
        u.originalGpsLongitude ?? u.lon,
      );
    } catch (_) {
      dem = null;
    }

    final fromDem = dem != null && dem.isFinite;
    if (_altFromDem != fromDem) {
      debugPrint(
        'Höhenquelle: ${fromDem ? 'Höhenmodell' : 'GPS-Höhe'} (Update ${u.id})',
      );
      _altFromDem = fromDem;
      _elevationFilter = null;
      _altRef = null;
    }
    if (_altProfile != profile) {
      _altProfile = profile;
      _elevationFilter = null;
      _altRef = null;
    }

    final rawAltitude = fromDem ? dem : _rawGpsAltitude(u);
    if (rawAltitude == null) return null;
    final filter = _elevationFilter ??= _ElevationFilter(
      profile: profile,
      windowSize: fromDem
          ? profile.demMedianWindow
          : profile.altMedianWindow,
    );
    return filter.add(
      rawAltitude,
      latitude: u.originalGpsLatitude ?? u.lat,
      longitude: u.originalGpsLongitude ?? u.lon,
      timeMs: u.time,
    );
  }

  double? _rawGpsAltitude(FusionUpdate u) {
    final raw = u.originalGpsAltitudeMeters;
    final alt = (raw != null && raw != 0) ? raw : u.alt;
    return alt.isFinite && alt != 0 ? alt : null;
  }

  // ---------------------------------------------------------------------------
  // Statische Helfer
  // ---------------------------------------------------------------------------

  static RoutePoint toRoutePoint(FusionUpdate u, {double? altitude}) =>
      RoutePoint(
        u.lat,
        u.lon,
        altitude ?? u.alt,
        u.yawRadians,
        u.speedMps,
        u.horizontalAccuracyMeters,
        DateTime.fromMillisecondsSinceEpoch(u.time),
        u.originalGpsLatitude ?? 0,
        u.originalGpsLongitude ?? 0,
        u.originalGpsAltitudeMeters ?? 0,
        u.originalGpsBearingRadians ?? 0,
        u.originalGpsSpeedMps ?? 0,
      )..iId = u.id;

  static double radiansToDegrees(double radians) {
    final degrees = (radians * 180.0 / math.pi) % 360.0;
    return degrees < 0 ? degrees + 360.0 : degrees;
  }

  /// Statistik eines geladenen Tracks. [points] darf nicht leer sein.
  static LoadedRouteSummary summarize(
    List<RoutePoint> points, {
    ActivityProfile profile = ActivityProfile.hiking,
  }) {
    final elevation = RouteElevationProgress(points, profile: profile);
    double distance = 0;
    double speedTotal = 0;
    double? minSpeed;
    double? maxSpeed;
    int speedSampleCount = 0;
    RoutePoint? previous;

    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final speed = point.speed;
      if (speed.isFinite && speed >= 0) {
        speedSampleCount++;
        speedTotal += speed;
        if (speed > 0 && (minSpeed == null || speed < minSpeed)) {
          minSpeed = speed;
        }
        if (maxSpeed == null || speed > maxSpeed) {
          maxSpeed = speed;
        }
      }

      if (previous != null) {
        distance += Geolocator.distanceBetween(
          previous.latitude,
          previous.longitude,
          point.latitude,
          point.longitude,
        );
      }
      previous = point;
    }

    return LoadedRouteSummary(
      RouteStats(
        totalDistance: distance,
        totalAscent: elevation.ascent.last,
        totalDescent: elevation.descent.last,
        highestPoint: elevation.highest,
        lowestPoint: elevation.lowest,
        avgSpeed: speedSampleCount == 0 ? 0 : speedTotal / speedSampleCount,
        minSpeed: minSpeed ?? 0,
        maxSpeed: maxSpeed ?? 0,
        trackingPoints: [
          for (final p in points) LatLng(p.latitude, p.longitude),
        ],
      ),
      speedTotal,
      speedSampleCount,
    );
  }

  /// Entfernt Punkte eines geladenen Tracks, die bereits abgelaufen wurden.
  static List<RoutePoint> consumeLoadedRoutePoints(
    List<RoutePoint> routePoints,
    Iterable<FusionUpdate> updates, {
    required bool isRecording,
  }) {
    if (!isRecording || routePoints.isEmpty) return routePoints;

    var consumed = 0;
    for (final update in updates) {
      if (!update.isGpsUpdate || update.id == 0) continue;
      while (consumed < routePoints.length) {
        final point = routePoints[consumed];
        final distance = Geolocator.distanceBetween(
          update.lat,
          update.lon,
          point.latitude,
          point.longitude,
        );
        if (distance > loadedRoutePointMatchDistanceMeters) break;
        consumed++;
      }
    }

    // O(1)-Sicht statt Kopie der restlichen Route bei jedem Update.
    return skipView(routePoints, consumed);
  }
}
