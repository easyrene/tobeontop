import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// MovementDetector detects moving vs stationary by fusing:
/// - dynamic accelerometer RMS (high-pass gravity)
/// - GPS speed
/// - GPS displacement
///
/// Emits boolean isMoving via a broadcast stream and exposes lastReason for debugging.
class MovementDetector {
  // Tunable parameters
  final double accelThreshold; // m/s^2 RMS above which we consider "movement"
  final int accelWindowMs; // window for accel RMS
  final double speedThreshold; // m/s from GPS
  final double displacementThreshold; // meters moved between GPS samples to count as movement
  final int movingDebounceMs; // require sustained movement to switch ON
  final int stationaryDebounceMs; // require sustained stillness to switch OFF

  // Internals
  StreamSubscription<AccelerometerEvent>? _accelSub;
  StreamSubscription<Position>? _posSub;
  final _isMovingController = StreamController<bool>.broadcast();

  // for accel high-pass (gravity estimation)
  double _gX = 0, _gY = 0, _gZ = 0;
  final double _gravityAlpha; // low-pass alpha for gravity estimate

  // circular buffer for dynamic accel magnitudes (window)
  final Queue<_TimedValue> _accelWindow = Queue();

  // gps last
  Position? _lastPosition;

  // state & debounce
  bool _state = false; // current isMoving
  DateTime _lastMovementSample = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastStationarySample = DateTime.fromMillisecondsSinceEpoch(0);

  String lastReason = '';

  MovementDetector({
    this.accelThreshold = 0.25,
    this.accelWindowMs = 800,
    this.speedThreshold = 0.5,
    this.displacementThreshold = 1.0,
    this.movingDebounceMs = 2000,
    this.stationaryDebounceMs = 4000,
    double gravityAlpha = 0.9, // 0..1: closer to 1 => slower gravity adaption
  }) : _gravityAlpha = gravityAlpha;

  Stream<bool> get isMovingStream => _isMovingController.stream;

  Future<void> start() async {
    // Ensure permissions for GPS
    /*LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw Exception('Location permission denied');
    }*/

    // Start accelerometer
    _accelSub = accelerometerEvents.listen(_onAccel, onError: (e) {
      // ignore or log
    });

    // Start GPS stream (1s intervals recommended for pedestrian)
    final settings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 1, // try to get small displacements
    );
    _posSub = Geolocator.getPositionStream(locationSettings: settings)
        .listen(_onPosition, onError: (e) {});
  }

  void _onAccel(AccelerometerEvent e) {
    // Update gravity estimate (low-pass)
    _gX = _gravityAlpha * _gX + (1 - _gravityAlpha) * e.x;
    _gY = _gravityAlpha * _gY + (1 - _gravityAlpha) * e.y;
    _gZ = _gravityAlpha * _gZ + (1 - _gravityAlpha) * e.z;

    // dynamic acceleration = raw - gravity (approx)
    final dx = e.x - _gX;
    final dy = e.y - _gY;
    final dz = e.z - _gZ;
    final dynamicMag = sqrt(dx * dx + dy * dy + dz * dz); // m/s^2 approx

    final now = DateTime.now();
    _accelWindow.addLast(_TimedValue(now.millisecondsSinceEpoch, dynamicMag));

    // trim window older than accelWindowMs
    while (_accelWindow.isNotEmpty &&
        now.millisecondsSinceEpoch - _accelWindow.first.t < accelWindowMs) {
      // keep until within window
      break;
    }
    // Actually remove old ones:
    while (_accelWindow.isNotEmpty &&
        now.millisecondsSinceEpoch - _accelWindow.first.t > accelWindowMs) {
      _accelWindow.removeFirst();
    }

    final rms = _computeRms(_accelWindow);
    _evaluateSample(rms: rms, gpsSpeed: _lastPosition?.speed ?? 0.0, gpsDisp: 0.0,
        reason: 'accelRMS=${rms.toStringAsFixed(3)}');
  }

  void _onPosition(Position p) {
    double disp = 0.0;
    if (_lastPosition != null) {
      disp = Geolocator.distanceBetween(
        _lastPosition!.latitude,
        _lastPosition!.longitude,
        p.latitude,
        p.longitude,
      );
    }
    _lastPosition = p;

    // compute recent accel RMS as best-effort
    final rms = _computeRms(_accelWindow);
    _evaluateSample(rms: rms, gpsSpeed: p.speed, gpsDisp: disp,
        reason: 'gpsSpeed=${p.speed.toStringAsFixed(2)} disp=${disp.toStringAsFixed(2)}');
  }

  double _computeRms(Queue<_TimedValue> q) {
    if (q.isEmpty) return 0.0;
    double sum2 = 0;
    for (final v in q) sum2 += v.v * v.v;
    return sqrt(sum2 / q.length);
  }

  void _evaluateSample({
    required double rms,
    required double gpsSpeed,
    required double gpsDisp,
    required String reason,
  }) {
    final now = DateTime.now();
    bool sampleIndicatesMovement = false;

    if (rms >= accelThreshold) {
      sampleIndicatesMovement = true;
      lastReason = 'accel';
    } else if (gpsSpeed >= speedThreshold) {
      sampleIndicatesMovement = true;
      lastReason = 'speed';
    } else if (gpsDisp >= displacementThreshold) {
      sampleIndicatesMovement = true;
      lastReason = 'disp';
    } else {
      lastReason = 'still';
    }

    if (sampleIndicatesMovement) {
      _lastMovementSample = now;
      // if sustained for movingDebounceMs, set state true
      if (!_state &&
          now.difference(_lastMovementSample).inMilliseconds >= -movingDebounceMs) {
        // Note: _lastMovementSample is just set, so check sustained window by comparing lastStationarySample
        // simpler: if we have any movement sample in last movingDebounceMs => mark moving
        // implement check by scanning timestamps:
        final hasRecentMovement = _hasRecentMovement(now, movingDebounceMs);
        if (hasRecentMovement) _setState(true);
      }
      // easier approach: immediately set a timer-guard
      // We'll use a simplified debounce below using timestamps
    } else {
      _lastStationarySample = now;
      // if sustained stillness for stationaryDebounceMs, set state false
      final hasRecentMovement = _hasRecentMovement(now, movingDebounceMs);
      if (!hasRecentMovement &&
          _state &&
          now.difference(_lastStationarySample).inMilliseconds >= stationaryDebounceMs) {
        _setState(false);
      } else {
        // alternatively, set state false if no movement samples in last stationaryDebounceMs
        final noMovementFor = now.difference(_lastMovementSample).inMilliseconds;
        if (_state && noMovementFor >= stationaryDebounceMs) _setState(false);
      }
    }

    // Simpler and robust debounce implementation:
    // If any movement sample observed within movingDebounceMs => set moving
    final noMovementForMs = now.difference(_lastMovementSample).inMilliseconds;
    if (!_state && noMovementForMs <= movingDebounceMs) {
      _setState(true);
    }
    if (_state && noMovementForMs >= stationaryDebounceMs) {
      _setState(false);
    }

    // For debugging include lastReason
    lastReason = '$lastReason rms=${rms.toStringAsFixed(3)} sp=${gpsSpeed.toStringAsFixed(2)} disp=${gpsDisp.toStringAsFixed(2)}';
  }

  bool _hasRecentMovement(DateTime now, int withinMs) {
    // check if any accel sample in window exceeded accelThreshold in last withinMs
    for (final v in _accelWindow) {
      if (now.millisecondsSinceEpoch - v.t <= withinMs && v.v >= accelThreshold) return true;
    }
    // also check GPS-based by _lastPosition speed/time if available
    if (_lastPosition != null) {
      final sinceLast = now.difference(_lastPosition!.timestamp ?? now).inMilliseconds.abs();
      if (sinceLast <= withinMs && (_lastPosition!.speed >= speedThreshold)) return true;
    }
    return false;
  }

  void _setState(bool moving) {
    if (_state != moving) {
      _state = moving;
      _isMovingController.add(_state);
    }
  }

  Future<void> stop() async {
    await _accelSub?.cancel();
    await _posSub?.cancel();
    await _isMovingController.close();
  }
}

class _TimedValue {
  final int t; // ms epoch
  final double v;
  _TimedValue(this.t, this.v);
}