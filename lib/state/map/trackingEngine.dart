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
import 'gpsElevationComparison.dart';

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
      lowest = s.lowestPoint,
      hasElevation =
          s.hasElevation || s.highestPoint != 0 || s.lowestPoint != 0;

  FusionUpdate? position;
  int movementDuration;
  int totalDuration;
  double speed, minSpeed, maxSpeed, distance, ascent, descent, highest, lowest;
  bool hasElevation;
  final newTrack = <LatLng>[];
  final newPoints = <RoutePoint>[];
}

class TrackingProcessDiagnostics {
  final Map<String, int> counts = {};
  final Map<String, List<String>> _samples = {};

  void record(String reason, FusionUpdate update, {String? detail}) {
    counts.update(reason, (count) => count + 1, ifAbsent: () => 1);
    final samples = _samples.putIfAbsent(reason, () => []);
    if (samples.length < 12) {
      samples.add(
        'id=${update.id}, eventTimeMs=${update.time}, '
        'measurementTimeMs=${update.gpsMeasurementTimeMs}, '
        'measurementElapsedMs=${update.gpsMeasurementElapsedMs}, '
        'measurementElapsedNanos=${update.gpsMeasurementElapsedNanos}, '
        'gps=${update.isGpsUpdate}, mock=${update.isMock}, '
        'lat=${update.lat}, lon=${update.lon}, accuracy=${update.horizontalAccuracyMeters}, '
        'alt=${update.alt}'
        '${detail == null ? '' : ', $detail'}',
      );
    }
  }

  int count(String reason) => counts[reason] ?? 0;

  String get summary => [
    for (final entry in counts.entries) '${entry.key}=${entry.value}',
  ].join(', ');

  Iterable<String> get sampleLines sync* {
    for (final entry in _samples.entries) {
      for (final sample in entry.value) {
        yield '[GPS resume] ${entry.key}: $sample';
      }
    }
  }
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
    bool closeLoop = true,
  }) : elevation = List<double>.filled(points.length, double.nan),
       ascent = List<double>.filled(points.length, 0.0),
       descent = List<double>.filled(points.length, 0.0) {
    _ElevationFilter newFilter(String? source) => _ElevationFilter(
      profile: profile,
      windowSize: source == 'dem'
          ? profile.demMedianWindow
          : profile.altMedianWindow,
    );
    var filter = newFilter(points.firstOrNull?.elevationSource);
    double? reference;
    final anchors = <(int, double)>[];
    final firstSource = points.firstOrNull?.elevationSource;
    var continuous =
        closeLoop &&
        (firstSource == 'gpx' || firstSource == 'gps' || firstSource == 'dem');
    int? previousPointTimeNanos;
    int? previousFilterTimeNanos;
    for (var i = 0; i < points.length; i++) {
      final point = points[i];
      final pointTimeNanos = point.time.microsecondsSinceEpoch * 1000;
      final filterTimeNanos = pointTimeNanos == previousPointTimeNanos
          ? previousFilterTimeNanos! + 1
          : pointTimeNanos;
      previousPointTimeNanos = pointTimeNanos;
      previousFilterTimeNanos = filterTimeNanos;
      final source = point.elevationSource;
      final previous = i > 0 ? points[i - 1] : null;
      final sourceChanged =
          previous != null && source != previous.elevationSource;
      final elapsed = previous == null
          ? Duration.zero
          : point.time.difference(previous.time);
      final gap = elapsed > const Duration(seconds: 10);
      final segmentBreak = previous != null && point.startsNewTrackSegment;
      final reordered =
          previous != null &&
          elapsed.isNegative &&
          (source != 'gpx' ||
              elapsed.abs() > const Duration(seconds: 1) ||
              (point.hasValidCoordinates &&
                  previous.hasValidCoordinates &&
                  _distance(point, previous) >
                      TrackingEngine.minMovementThreshold));
      if (segmentBreak || gap || sourceChanged || reordered) {
        continuous = false;
      }
      ascent[i] = i == 0 ? 0 : ascent[i - 1];
      descent[i] = i == 0 ? 0 : descent[i - 1];
      if (sourceChanged ||
          ((segmentBreak || gap) && (source == 'gps' || source == 'dem'))) {
        reference = null;
        filter = newFilter(source);
      }
      if (!point.altitude.isFinite || !point.hasValidCoordinates) {
        continuous = false;
        reference = null;
        filter = newFilter(source);
        continue;
      }
      final filtered = filter.add(
        point.altitude,
        latitude: point.latitude,
        longitude: point.longitude,
        timeNanos: filterTimeNanos,
      );
      if (filtered == null) continue;
      elevation[i] = filtered;

      if (reference == null) {
        reference = filtered;
        if (continuous) anchors.add((i, filtered));
      }
      final difference = filtered - reference;
      final hysteresis = source == 'dem'
          ? profile.demHysteresisMeters
          : profile.altHysteresisMeters;
      if (difference.abs() >= hysteresis) {
        if (difference > 0) {
          ascent[i] += difference;
        } else {
          descent[i] -= difference;
        }
        reference = filtered;
        if (continuous) anchors.add((i, filtered));
      }
    }
    if (continuous) {
      final h = points.first.elevationSource == 'dem'
          ? profile.demHysteresisMeters
          : profile.altHysteresisMeters;
      _closeLoop(points, anchors, h);
    }
  }

  bool get loopClosed => _loopClosed;
  bool _loopClosed = false;
  final List<double> elevation;
  final List<double> ascent;
  final List<double> descent;

  static double _distance(RoutePoint a, RoutePoint b) =>
      Calculator.horizontalDistance(
        a.latitude,
        a.longitude,
        b.latitude,
        b.longitude,
      );

  void _closeLoop(
    List<RoutePoint> points,
    List<(int, double)> anchors,
    double hysteresis,
  ) {
    const maxEndpointDistance = 15.0;
    const sampleCount = 5;
    if (points.length < 2 * sampleCount ||
        anchors.isEmpty ||
        _distance(points.first, points.last) > maxEndpointDistance ||
        !points.any(
          (point) => _distance(point, points.first) > 4 * maxEndpointDistance,
        ))
      return;

    List<double>? endpointSamples(int start, int direction) {
      final samples = <double>[];
      var pathLength = 0.0;
      for (var i = 0; i < sampleCount; i++) {
        final index = start + direction * i;
        final point = points[index];
        if (i > 0) pathLength += _distance(point, points[index - direction]);
        if (pathLength > 2 * maxEndpointDistance ||
            point.time.difference(points[start].time).abs() >
                const Duration(seconds: 15) ||
            (point.elevationSource != 'gpx' &&
                (!point.accuracy.isFinite ||
                    point.accuracy <= 0 ||
                    point.accuracy > maxEndpointDistance))) {
          return null;
        }
        samples.add(point.altitude);
      }
      samples.sort();
      return samples.last - samples.first <= hysteresis / 2 ? samples : null;
    }

    final start = endpointSamples(0, 1);
    final end = endpointSamples(points.length - 1, -1);
    if (start == null ||
        end == null ||
        (start[sampleCount ~/ 2] - end[sampleCount ~/ 2]).abs() >
            hysteresis / 2)
      return;
    final pooled = [...start, ...end]..sort();
    final common = (pooled[sampleCount - 1] + pooled[sampleCount]) / 2;
    if ((common - anchors.first.$2).abs() >= hysteresis ||
        (common - anchors.last.$2).abs() >= hysteresis)
      return;

    bool preservesLeg(double before, double after) =>
        after.abs() >= hysteresis && before.sign == after.sign;
    if (anchors.length == 2) return;
    if (anchors.length > 2 &&
        (!preservesLeg(
              anchors[1].$2 - anchors.first.$2,
              anchors[1].$2 - common,
            ) ||
            !preservesLeg(
              anchors.last.$2 - anchors[anchors.length - 2].$2,
              common - anchors[anchors.length - 2].$2,
            )))
      return;

    // Nur Endanker korrigieren, keine zusaetzliche Gegenbewegung erzeugen.
    anchors[0] = (0, common);
    if (anchors.length > 1) {
      final (lastIndex, lastHeight) = anchors.last;
      final direction = (lastHeight - anchors[anchors.length - 2].$2).sign;
      if (lastIndex < points.length - 1 &&
          (common - lastHeight).sign == direction) {
        anchors.add((points.length - 1, common));
      } else {
        anchors[anchors.length - 1] = (lastIndex, common);
      }
    }
    var next = 1;
    var up = 0.0;
    var down = 0.0;
    for (var i = 0; i < points.length; i++) {
      if (next < anchors.length && i == anchors[next].$1) {
        final d = anchors[next].$2 - anchors[next - 1].$2;
        up += math.max(0.0, d);
        down += math.max(0.0, -d);
        next++;
      }
      ascent[i] = up;
      descent[i] = next == anchors.length
          ? up
          : down; // eliminate floating-point residue
    }
    elevation[0] = elevation[points.length - 1] = common;
    _loopClosed = true;
  }

  double get highest {
    var value = double.negativeInfinity;
    for (final altitude in elevation) {
      if (altitude.isFinite) value = math.max(value, altitude);
    }
    return value.isFinite ? value : 0;
  }

  double get lowest {
    var value = double.infinity;
    for (final altitude in elevation) {
      if (altitude.isFinite) value = math.min(value, altitude);
    }
    return value.isFinite ? value : 0;
  }
}

class _ElevationFilter {
  _ElevationFilter({required this.profile, required this.windowSize});

  static const double _maxGrade = 2.0;
  static const double _minimumChangeAllowanceMeters = 12.0;
  static const double _maxTimeAllowanceMeters = 20.0;
  static const double _minimumCandidateProgressMeters = 12.0;
  static const int _candidateMaxSamples = 8;
  static const int _candidateMaxGapNanos = 10000000000;

  final ActivityProfile profile;
  final int windowSize;
  final List<double> _window = [];
  final List<double> _sortScratch = [];
  final List<
    ({double altitude, double latitude, double longitude, int timeNanos})
  >
  _altitudeCandidates = [];
  double? _lastAcceptedAltitude;
  double? _lastAcceptedLatitude;
  double? _lastAcceptedLongitude;
  int? _lastAcceptedTimeNanos;
  double? _lastFilteredAltitude;
  bool lastInputAccepted = false;

  double? add(
    double altitude, {
    required double latitude,
    required double longitude,
    required int timeNanos,
  }) {
    lastInputAccepted = false;
    if (!altitude.isFinite ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        windowSize < 1) {
      return _lastFilteredAltitude;
    }

    final previousAltitude = _lastAcceptedAltitude;
    final previousLatitude = _lastAcceptedLatitude;
    final previousLongitude = _lastAcceptedLongitude;
    if (previousAltitude != null &&
        previousLatitude != null &&
        previousLongitude != null) {
      if (_lastAcceptedTimeNanos != null &&
          timeNanos <= _lastAcceptedTimeNanos!) {
        return _lastFilteredAltitude ?? previousAltitude;
      }
      final distance = Calculator.horizontalDistance(
        latitude,
        longitude,
        previousLatitude,
        previousLongitude,
      );
      final elapsedSeconds = _lastAcceptedTimeNanos == null || timeNanos <= 0
          ? 0.0
          : math.max(0, timeNanos - _lastAcceptedTimeNanos!) / 1e9;
      final allowedChange =
          _minimumChangeAllowanceMeters +
          distance * _maxGrade +
          math.min(
            elapsedSeconds * profile.maxVerticalSpeedMps,
            _maxTimeAllowanceMeters,
          );
      if ((altitude - previousAltitude).abs() > allowedChange) {
        _considerAltitudeCandidate(
          altitude: altitude,
          latitude: latitude,
          longitude: longitude,
          timeNanos: timeNanos,
          baselineAltitude: previousAltitude,
          baselineLatitude: previousLatitude,
          baselineLongitude: previousLongitude,
          baselineTimeNanos: _lastAcceptedTimeNanos,
        );
        return _lastFilteredAltitude ?? previousAltitude;
      }
    }

    _altitudeCandidates.clear();
    return _accept(
      altitude,
      latitude: latitude,
      longitude: longitude,
      timeNanos: timeNanos,
    );
  }

  void _considerAltitudeCandidate({
    required double altitude,
    required double latitude,
    required double longitude,
    required int timeNanos,
    required double baselineAltitude,
    required double baselineLatitude,
    required double baselineLongitude,
    required int? baselineTimeNanos,
  }) {
    final previous = _altitudeCandidates.lastOrNull;
    final direction = altitude - baselineAltitude;
    final first = _altitudeCandidates.firstOrNull;
    final directionSign = first == null
        ? direction.sign
        : (first.altitude - baselineAltitude).sign;
    final elapsedSinceBaseline = baselineTimeNanos == null
        ? 0.0
        : (timeNanos - baselineTimeNanos) / 1e9;
    final baselineDistance = Calculator.horizontalDistance(
      latitude,
      longitude,
      baselineLatitude,
      baselineLongitude,
    );
    final reachable =
        _minimumChangeAllowanceMeters +
        baselineDistance * _maxGrade +
        elapsedSinceBaseline * profile.maxVerticalSpeedMps;
    if (direction == 0 || direction.abs() > reachable) {
      _altitudeCandidates.clear();
      return;
    }

    if (previous != null) {
      final intervalNanos = timeNanos - previous.timeNanos;
      final stepDistance = Calculator.horizontalDistance(
        latitude,
        longitude,
        previous.latitude,
        previous.longitude,
      );
      final stepAllowance =
          _minimumChangeAllowanceMeters +
          stepDistance * _maxGrade +
          math.max(0, intervalNanos) / 1e9 * profile.maxVerticalSpeedMps;
      final sameDirection = direction != 0 && direction.sign == directionSign;
      if (intervalNanos <= 0 ||
          intervalNanos > _candidateMaxGapNanos ||
          (altitude - previous.altitude).abs() > stepAllowance ||
          !sameDirection) {
        _altitudeCandidates.clear();
      }
    }

    _altitudeCandidates.add((
      altitude: altitude,
      latitude: latitude,
      longitude: longitude,
      timeNanos: timeNanos,
    ));
    if (_altitudeCandidates.length > _candidateMaxSamples) {
      _altitudeCandidates.removeAt(0);
    }
    if (_altitudeCandidates.length < 3) return;

    final firstCandidate = _altitudeCandidates.first;
    final progress = (altitude - firstCandidate.altitude) * directionSign;
    if (progress < _minimumCandidateProgressMeters) return;

    _accept(
      altitude,
      latitude: latitude,
      longitude: longitude,
      timeNanos: timeNanos,
      rebaseWindow: true,
    );
    _altitudeCandidates.clear();
  }

  double _accept(
    double altitude, {
    required double latitude,
    required double longitude,
    required int timeNanos,
    bool rebaseWindow = false,
  }) {
    _lastAcceptedAltitude = altitude;
    _lastAcceptedLatitude = latitude;
    _lastAcceptedLongitude = longitude;
    _lastAcceptedTimeNanos = timeNanos > 0 ? timeNanos : null;
    lastInputAccepted = true;
    if (rebaseWindow) _window.clear();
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
  TrackingEngine({
    required this.elevationAt,
    this.onGpsFix,
    this.compareGpsElevation = false,
    this.replayElevationAt,
  });

  static const double minMovementThreshold = 1.0;
  static const int _maxContinuousElevationGapMs = 10000;
  static const int _maxDeadReckoningDurationMs = 120000;
  static const int _deadReckoningPointIntervalMs = 1000;
  static const double _maxDeadReckoningAccuracyMeters = 30;

  static const double loadedRoutePointMatchDistanceMeters = 5.0;

  final ElevationLookup elevationAt;
  final ElevationLookup? replayElevationAt;

  /// Wird bei jedem GPS-Fix aufgerufen, wenn Höhendaten geladen werden dürfen.
  final GpsFixCallback? onGpsFix;
  final bool compareGpsElevation;
  GpsElevationComparison? _gpsElevationComparison;
  GpsElevationComparisonSnapshot? _lastReplayElevationComparison;
  ({TrackingEngine engine, TrackingProgress progress, int? runId})?
  _replayComparison;
  int _lastComparisonUpdateId = 0;

  GpsElevationComparisonSnapshot? get gpsElevationComparison =>
      (_replayComparison?.engine ?? this)._gpsElevationComparison?.snapshot;
  GpsElevationComparisonSnapshot? get lastReplayElevationComparison =>
      _lastReplayElevationComparison;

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
  double? _selectedAltitude;
  bool _startsNewElevationSegment = false;
  int? _altitudeEpoch;
  _ElevationFilter? _elevationFilter;
  bool? _altFromDem;
  ActivityProfile? _altProfile;

  FusionUpdate? _distanceAnchor;
  FusionUpdate? _predictionAnchor;
  double _predictedDistance = 0;

  // ---------------------------------------------------------------------------
  // Zustand
  // ---------------------------------------------------------------------------

  void resetVariables() {
    _resetTrackingVariables();
    _replayComparison = null;
    _lastReplayElevationComparison = null;
    _lastComparisonUpdateId = 0;
  }

  void _resetTrackingVariables() {
    _lastDistancePosition = null;
    _trackingStartTimeMs = null;
    _lastPositionTimeMs = null;
    _lastGpsUpdateTimeMs = null;
    _lastDeadReckoningPointTimeMs = null;
    _movementDurationMs = 0;
    _lastProcessedId = 0;
    _altRef = null;
    _startsNewElevationSegment = false;
    _altitudeEpoch = null;
    _distanceAnchor = null;
    _predictionAnchor = null;
    _predictedDistance = 0;
    _elevationFilter = null;
    _altFromDem = null;
    _altProfile = null;
    _gpsElevationComparison = null;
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

  void resumeRecording() {
    resetDurations();
    _startsNewElevationSegment = true;
    _replayComparison?.engine.resumeRecording();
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
    TrackingProcessDiagnostics? diagnostics,
  }) {
    for (final u in updates) {
      if (diagnostics != null) {
        diagnostics.record('received', u);
      }
      if (compareGpsElevation) _updateReplayComparison(u, context);
      _step(initial, u, context, diagnostics: diagnostics);
    }
    return initial;
  }

  void _updateReplayComparison(FusionUpdate fix, TrackingContext context) {
    // Die native Update-ID steigt auch über Replay-Grenzen hinweg. Alte,
    // nachgelieferte Events dürfen weder das aktuelle noch das letzte Replay ersetzen.
    if (fix.id <= _lastComparisonUpdateId) return;
    _lastComparisonUpdateId = fix.id;
    final active = _replayComparison;
    if (active != null && (!fix.isMock || active.runId != fix.gpsReplayRunId)) {
      _lastReplayElevationComparison =
          active.engine.gpsElevationComparison ??
          _lastReplayElevationComparison;
      _replayComparison = null;
    }
    if (!fix.isMock ||
        !context.isRecording ||
        context.profile.gpsShadowWindow == null)
      return;

    // Jeder Replay-Lauf hat eigene Orts-, Zeit- und Höhenreferenzen. Die
    // Eingangsgates bleiben gleich, aber der Diagnosepfad bucht keine Tourwerte.
    final replay = _replayComparison ??= (
      engine: TrackingEngine(elevationAt: replayElevationAt ?? (_, _) => null),
      progress: TrackingProgress(const RouteStats(), null, 0, 0),
      runId: fix.gpsReplayRunId,
    );
    replay.engine._step(replay.progress, fix, context, comparisonOnly: true);
  }

  /// Verarbeitet genau ein Update.
  void _step(
    TrackingProgress p,
    FusionUpdate u,
    TrackingContext c, {
    bool comparisonOnly = false,
    TrackingProcessDiagnostics? diagnostics,
  }) {
    // Fehler-Event überspringen
    if (u.id == 0 && u.time == 0) {
      diagnostics?.record('invalidEvent', u);
      return;
    }

    final last = p.position ?? _lastDistancePosition;
    // Live und Replay verwenden unabhängige Orts- und Zeitreferenzen.
    if ((u.id == 1 && _lastProcessedId != 1) ||
        (last != null &&
            u.id > last.id &&
            u.id > _lastProcessedId &&
            u.isMock != last.isMock)) {
      _resetTrackingVariables();
      seedSpeedSamples(0, 0);
      p.position = null;
    }

    // Bereits verarbeitete Updates überspringen
    final previous = p.position ?? _lastDistancePosition;
    if (u.id != 0 &&
        (u.id <= _lastProcessedId ||
            (previous != null &&
                (u.id <= previous.id || u.time < previous.time)))) {
      diagnostics?.record(
        'duplicateOrOutOfOrder',
        u,
        detail:
            'lastProcessedId=$_lastProcessedId, previousId=${previous?.id}, previousEvent=${previous?.time}',
      );
      return;
    }
    if (u.id > _lastProcessedId) _lastProcessedId = u.id;

    final previousGps =
        _lastDistancePosition ??
        (previous?.isGpsUpdate == true ? previous : null);
    final distanceReference = u.isGpsUpdate ? previousGps : previous;
    final horizontal = distanceReference == null
        ? 0.0
        : _distanceBetween(u, distanceReference, rawGps: u.isGpsUpdate);
    if (!horizontal.isFinite) {
      diagnostics?.record('invalidHorizontalDistance', u);
      return;
    }
    final accuracyDistance = _distanceAccuracy(u, rawGps: u.isGpsUpdate);
    if (!accuracyDistance.isFinite) {
      diagnostics?.record(
        'invalidAccuracy',
        u,
        detail: 'horizontalAccuracy=$accuracyDistance',
      );
      return;
    }
    final sanitizedSpeed = _sanitizeSpeedMps(u);
    final candidateSpeedMps = _safeReportedSpeedMps(u, sanitizedSpeed ?? 0.0);
    final stationarySpeedNoise =
        !c.isMoving &&
        horizontal <= minMovementThreshold &&
        candidateSpeedMps < 1.0;
    final speedMps = stationarySpeedNoise ? 0.0 : sanitizedSpeed ?? 0.0;
    final reportedSpeedMps = stationarySpeedNoise ? 0.0 : candidateSpeedMps;
    final maximumPlausibleDistance = previousGps == null
        ? double.infinity
        : _plausibleDistance(
            u,
            previousGps,
            c.profile,
            reportedSpeedMps: reportedSpeedMps,
          );
    if (u.isGpsUpdate &&
        previousGps != null &&
        horizontal > maximumPlausibleDistance) {
      diagnostics?.record(
        'implausibleGpsDistance',
        u,
        detail:
            'previousId=${previousGps.id}, measuredDistance=${horizontal.toStringAsFixed(1)}m, '
            'allowed=${maximumPlausibleDistance.toStringAsFixed(1)}m, '
            'eventDeltaMs=${u.time - previousGps.time}, '
            'measurementDeltaMs=${(_measurementTimeNanos(u) - _measurementTimeNanos(previousGps)) / 1e6}',
      );
      return;
    }

    if (c.isRecording && !comparisonOnly) {
      _updateDurations(
        p,
        u.time,
        movementDetected:
            c.isMoving || speedMps > 0.0 || horizontal > minMovementThreshold,
      );
    }

    p.position = u.copyWith(speedMps: speedMps);
    p.speed = speedMps;

    if (!u.isGpsUpdate) {
      diagnostics?.record('acceptedNonGps', u);
      if (!comparisonOnly) _recordDeadReckoningPoint(p, u, c);
      return;
    }
    diagnostics?.record('acceptedGpsFix', u);

    _lastGpsUpdateTimeMs = u.time;
    _lastDistancePosition = u;

    if (!comparisonOnly && c.demDownloadAllowed) {
      onGpsFix?.call(
        u.originalGpsLatitude ?? u.lat,
        u.originalGpsLongitude ?? u.lon,
      );
    }

    if (!comparisonOnly && sanitizedSpeed != null) _trackSpeed(p, speedMps);

    // "In Bewegung" nach der Doppler-Geschwindigkeit des GPS, unabhängig vom Filterzustand
    final moving = reportedSpeedMps > c.profile.movingSpeedMps;

    // Höhe: Extremwerte immer, Auf-/Abstieg nur während der Aufzeichnung
    final previousEpoch = _altitudeEpoch;
    _altitudeEpoch = u.altitudeEpoch;
    final altitudeEpochChanged =
        previousEpoch != null && previousEpoch != u.altitudeEpoch;
    final measurementGapNanos = previousGps == null
        ? 0
        : _measurementTimeNanos(u) - _measurementTimeNanos(previousGps);
    final measurementGap =
        measurementGapNanos > _maxContinuousElevationGapMs * 1000000;
    final altitudeBreak = altitudeEpochChanged || measurementGap;
    final startsNewSegment =
        c.isRecording &&
        (_startsNewElevationSegment ||
            (last != null && u.isMock != last.isMock));
    if (altitudeBreak) _altRef = null;
    if (startsNewSegment) _resetElevationFilter();
    final alt = _altitudeFor(
      u,
      c.profile,
      resetForDiscontinuity: altitudeBreak,
    );
    if (_elevationFilter?.lastInputAccepted == false) {
      diagnostics?.record(
        'rejectedAltitude',
        u,
        detail:
            'altitude=${_rawGpsAltitude(u)}, source=${_altFromDem == true ? 'dem' : 'gps'}',
      );
    }
    if (!comparisonOnly && alt != null) _trackExtremes(p, alt);

    if (!c.isRecording) return;

    _startsNewElevationSegment = false;
    if ((comparisonOnly || (compareGpsElevation && !u.isMock)) &&
        c.profile.gpsShadowWindow != null) {
      _compareGpsElevation(
        u,
        c.profile,
        moving: moving,
        startsNewSegment: startsNewSegment,
        altitudeEpochChanged:
            previousEpoch != null && previousEpoch != u.altitudeEpoch,
      );
    }
    if (comparisonOnly) return;
    if (alt != null) {
      _countAscentDescent(
        p,
        alt,
        moving: moving,
        hysteresis: _altFromDem == true
            ? c.profile.demHysteresisMeters
            : c.profile.altHysteresisMeters,
      );
    }

    _accumulateGpsDistance(
      p,
      u,
      c.profile,
      previous: previousGps,
      reportedSpeedMps: reportedSpeedMps,
    );

    p.newTrack.add(LatLng(u.lat, u.lon));
    p.newPoints.add(
      toRoutePoint(
        u.copyWith(speedMps: speedMps),
        altitude: _selectedAltitude ?? double.nan,
        elevationSource: _altFromDem == true ? 'dem' : 'gps',
        startsNewTrackSegment: startsNewSegment,
      ),
    );
    diagnostics?.record('recordedTrackPoint', u);
  }

  void _compareGpsElevation(
    FusionUpdate fix,
    ActivityProfile profile, {
    required bool moving,
    required bool startsNewSegment,
    required bool altitudeEpochChanged,
  }) {
    var comparison = _gpsElevationComparison;
    if (comparison == null ||
        comparison.profile != profile ||
        comparison.isMock != fix.isMock) {
      comparison = _gpsElevationComparison = GpsElevationComparison(
        profile,
        isMock: fix.isMock,
        maxGapMs: _maxContinuousElevationGapMs,
      );
    }
    if (_altFromDem == true || _selectedAltitude == null) {
      comparison.breakSegment(GpsElevationStatus.noGpsElevation);
      return;
    }
    if (startsNewSegment || altitudeEpochChanged) comparison.breakSegment();

    // Beide Zähler sehen dieselben vom bestehenden GPS-Höhengate akzeptierten Fixes.
    // Der Distanzcursor ist davon unabhängig: Er sieht alle horizontal akzeptierten
    // Rohfixes, aber keine IMU-Strecke und keine nachträgliche GPS/IMU-Korrektur.
    comparison.add(
      fix: fix,
      moving: moving,
      acceptedAltitude: _elevationFilter?.lastInputAccepted == true
          ? _selectedAltitude
          : null,
      reliableDistance: (anchor) {
        final distance = _distanceBetween(fix, anchor, rawGps: true);
        final minimum = math.max(
          _minimumDistance(
            fix,
            profile,
            fix.originalGpsSpeedMps!,
            rawGps: true,
          ),
          _minimumDistance(
            anchor,
            profile,
            anchor.originalGpsSpeedMps!,
            rawGps: true,
          ),
        );
        return distance.isFinite && distance >= minimum ? distance : null;
      },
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
        update.time - lastGpsTime < _deadReckoningPointIntervalMs ||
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
    final anchor = _predictionAnchor ?? _lastDistancePosition;
    if (anchor != null) {
      final d = _distanceBetween(position, anchor, rawGps: false);
      final speed = _safeReportedSpeedMps(position, position.speedMps);
      if (d.isFinite &&
          d >=
              _minimumDistance(
                position,
                context.profile,
                speed,
                rawGps: false,
              )) {
        progress.distance += d;
        _predictedDistance += d;
        _predictionAnchor = position;
      }
    }
    progress.newTrack.add(LatLng(position.lat, position.lon));
    progress.newPoints.add(toRoutePoint(position, altitude: double.nan));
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
    if (!p.hasElevation) {
      p.hasElevation = true;
      p.highest = alt;
      p.lowest = alt;
      return;
    }
    if (alt > p.highest) p.highest = alt;
    if (alt < p.lowest) p.lowest = alt;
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

  void _accumulateGpsDistance(
    TrackingProgress p,
    FusionUpdate u,
    ActivityProfile profile, {
    FusionUpdate? previous,
    required double reportedSpeedMps,
  }) {
    final anchor = _distanceAnchor ?? previous;
    if (anchor == null) {
      _distanceAnchor = u;
    } else {
      final d = _distanceBetween(u, anchor, rawGps: true);
      final minMove = _minimumDistance(
        u,
        profile,
        reportedSpeedMps,
        rawGps: true,
      );
      if (d.isFinite && d >= minMove) {
        p.distance += math.max(0.0, d - _predictedDistance);
        _distanceAnchor = u;
      } else if (_predictedDistance > 0) {
        _distanceAnchor = u;
      }
    }
    _predictedDistance = 0;
    _predictionAnchor = null;
    _lastDeadReckoningPointTimeMs = null;
  }

  static double _distanceBetween(
    FusionUpdate a,
    FusionUpdate b, {
    required bool rawGps,
  }) => Calculator.horizontalDistance(
    rawGps ? a.originalGpsLatitude ?? a.lat : a.lat,
    rawGps ? a.originalGpsLongitude ?? a.lon : a.lon,
    rawGps ? b.originalGpsLatitude ?? b.lat : b.lat,
    rawGps ? b.originalGpsLongitude ?? b.lon : b.lon,
  );

  static double _distanceAccuracy(FusionUpdate update, {required bool rawGps}) {
    final accuracy = rawGps
        ? update.originalGpsAccuracyMeters ?? update.horizontalAccuracyMeters
        : update.horizontalAccuracyMeters;
    return accuracy.isFinite && accuracy >= 0 ? accuracy : double.infinity;
  }

  static double _minimumDistance(
    FusionUpdate u,
    ActivityProfile profile,
    double speed, {
    required bool rawGps,
  }) => math.max(
    speed > profile.movingSpeedMps
        ? minMovementThreshold
        : profile.minMoveMeters,
    _distanceAccuracy(u, rawGps: rawGps) * 0.6,
  );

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
    final accuracyAllowance = _distanceAccuracy(u, rawGps: true) * 2.0;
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
  double? _altitudeFor(
    FusionUpdate u,
    ActivityProfile profile, {
    bool resetForDiscontinuity = false,
  }) {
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
      _resetElevationFilter();
    }
    if (_altProfile != profile) {
      _altProfile = profile;
      _resetElevationFilter();
    }
    if (resetForDiscontinuity && !fromDem) _resetElevationFilter();

    final rawAltitude = fromDem ? dem : _rawGpsAltitude(u);
    _selectedAltitude = rawAltitude;
    if (rawAltitude == null) {
      _resetElevationFilter();
      return null;
    }
    final filter = _elevationFilter ??= _ElevationFilter(
      profile: profile,
      windowSize: fromDem ? profile.demMedianWindow : profile.altMedianWindow,
    );
    return filter.add(
      rawAltitude,
      latitude: u.originalGpsLatitude ?? u.lat,
      longitude: u.originalGpsLongitude ?? u.lon,
      timeNanos: _measurementTimeNanos(u),
    );
  }

  int _measurementTimeNanos(FusionUpdate update) {
    final elapsedRealtimeNanos = update.gpsMeasurementElapsedNanos;
    if (elapsedRealtimeNanos != null && elapsedRealtimeNanos > 0) {
      return elapsedRealtimeNanos;
    }
    final elapsedRealtimeMs = update.gpsMeasurementElapsedMs;
    if (elapsedRealtimeMs != null && elapsedRealtimeMs > 0) {
      return elapsedRealtimeMs * 1000000;
    }
    final measurementTimeMs = update.gpsMeasurementTimeMs;
    return (measurementTimeMs ?? update.time) * 1000000;
  }

  double? _rawGpsAltitude(FusionUpdate u) {
    final raw = u.originalGpsAltitudeMeters;
    return raw != null && raw.isFinite ? raw : null;
  }

  void _resetElevationFilter() {
    _elevationFilter = null;
    _altRef = null;
  }

  // ---------------------------------------------------------------------------
  // Statische Helfer
  // ---------------------------------------------------------------------------

  RoutePoint recordingStartPoint(FusionUpdate u, ActivityProfile profile) {
    if (!u.isGpsUpdate) return toRoutePoint(u, altitude: double.nan);
    _altitudeFor(u, profile);
    return toRoutePoint(
      u,
      altitude: _selectedAltitude ?? double.nan,
      elevationSource: _altFromDem == true ? 'dem' : 'gps',
    );
  }

  static RoutePoint toRoutePoint(
    FusionUpdate u, {
    double? altitude,
    String? elevationSource,
    bool startsNewTrackSegment = false,
  }) => RoutePoint(
    u.lat,
    u.lon,
    altitude ?? u.alt,
    u.yawRadians,
    u.speedMps,
    elevationSource != null
        ? u.originalGpsAccuracyMeters ?? u.horizontalAccuracyMeters
        : u.horizontalAccuracyMeters,
    DateTime.fromMillisecondsSinceEpoch(u.gpsMeasurementTimeMs ?? u.time),
    u.originalGpsLatitude ?? 0,
    u.originalGpsLongitude ?? 0,
    u.originalGpsAltitudeMeters ?? double.nan,
    u.originalGpsBearingRadians ?? 0,
    u.originalGpsSpeedMps ?? 0,
    startsNewTrackSegment: startsNewTrackSegment,
    elevationSource: elevationSource,
  )..iId = u.id;

  static double radiansToDegrees(double radians) {
    final degrees = (radians * 180.0 / math.pi) % 360.0;
    return degrees < 0 ? degrees + 360.0 : degrees;
  }

  /// Statistik eines geladenen Tracks.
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

      if (previous != null &&
          previous.hasValidCoordinates &&
          point.hasValidCoordinates &&
          !point.startsNewTrackSegment &&
          point.time.difference(previous.time) <= const Duration(seconds: 10)) {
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
        totalAscent: elevation.ascent.lastOrNull ?? 0,
        totalDescent: elevation.descent.lastOrNull ?? 0,
        highestPoint: elevation.highest,
        lowestPoint: elevation.lowest,
        hasElevation: elevation.elevation.any((altitude) => altitude.isFinite),
        elevationLoopClosed: elevation.loopClosed,
        avgSpeed: speedSampleCount == 0 ? 0 : speedTotal / speedSampleCount,
        minSpeed: minSpeed ?? 0,
        maxSpeed: maxSpeed ?? 0,
        trackingPoints: [
          for (final p in points)
            if (p.hasValidCoordinates) LatLng(p.latitude, p.longitude),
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
