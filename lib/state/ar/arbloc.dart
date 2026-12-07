import 'dart:async';
import 'package:be_on_top/state/ar/arevent.dart';
import 'package:be_on_top/state/ar/arstate.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sensors_plus/sensors_plus.dart';

class ArBloc extends Bloc<ArEvent, ArState> with WidgetsBindingObserver {
  ArBloc({required MapBloc mapBloc}) : super(const ArState()) {
    on<ArStarted>(_onStarted);
    on<ArStopped>(_onStopped);
    on<ArLifecycleChanged>(_onLifecycleChanged);
    on<ArGravityUpdated>(_onGravityUpdated);
    on<ArMagneticUpdated>(_onMagneticUpdated);
    on<ArHeadingUpdated>(_onHeadingUpdated);

    WidgetsBinding.instance.addObserver(this);
    _mapSubscription = mapBloc.stream.listen(_onMapStateChanged);
    _onMapStateChanged(mapBloc.state);
    add(const ArStarted());
  }

  static const double _gravitySmoothing = 0.2;
  static const double _magneticSmoothing = 0.1;

  StreamSubscription<MapNavigationState>? _mapSubscription;
  StreamSubscription<AccelerometerEvent>? _accelerometerSub;
  StreamSubscription<MagnetometerEvent>? _magnetometerSub;
  ArVec3? _gravity;
  ArVec3? _magnetic;

  void _onMapStateChanged(MapNavigationState mapState) {
    add(ArHeadingUpdated(mapState.currentPosition?.heading));
  }

  void _onStarted(ArStarted event, Emitter<ArState> emit) {
    _accelerometerSub ??=
        accelerometerEventStream(
          samplingPeriod: SensorInterval.gameInterval,
        ).listen(
          (event) => add(ArGravityUpdated(event.x, event.y, event.z)),
          onError: (Object _) {},
        );
    _magnetometerSub ??=
        magnetometerEventStream(
          samplingPeriod: SensorInterval.gameInterval,
        ).listen(
          (event) => add(ArMagneticUpdated(event.x, event.y, event.z)),
          onError: (Object _) {},
        );
  }

  void _onStopped(ArStopped event, Emitter<ArState> emit) {
    _accelerometerSub?.cancel();
    _magnetometerSub?.cancel();
    _accelerometerSub = null;
    _magnetometerSub = null;
    _gravity = null;
    _magnetic = null;
    emit(state.copyWith(clearAttitude: true));
  }

  void _onLifecycleChanged(ArLifecycleChanged event, Emitter<ArState> emit) {
    switch (event.lifecycleState) {
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        add(const ArStopped());
      case AppLifecycleState.resumed:
        add(const ArStarted());
    }
  }

  void _onGravityUpdated(ArGravityUpdated event, Emitter<ArState> emit) {
    final next = ArVec3(event.x, event.y, event.z);
    _gravity = _smooth(_gravity, next, _gravitySmoothing);
    _updateAttitude(emit);
  }

  void _onMagneticUpdated(ArMagneticUpdated event, Emitter<ArState> emit) {
    final next = ArVec3(event.x, event.y, event.z);
    _magnetic = _smooth(_magnetic, next, _magneticSmoothing);
    _updateAttitude(emit);
  }

  void _onHeadingUpdated(ArHeadingUpdated event, Emitter<ArState> emit) {
    emit(
      state.copyWith(
        heading: event.heading,
        clearHeading: event.heading == null,
      ),
    );
  }

  ArVec3 _smooth(ArVec3? previous, ArVec3 next, double alpha) =>
      previous == null ? next : previous + (next - previous) * alpha;

  void _updateAttitude(Emitter<ArState> emit) {
    final gravity = _gravity;
    final magnetic = _magnetic;
    if (gravity == null || magnetic == null) return;

    final attitude = ArAttitude.fromSensors(
      gravity: gravity,
      magnetic: magnetic,
    );
    if (attitude == null) return;
    if (attitude != state.attitude) {
      emit(state.copyWith(attitude: attitude));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    add(ArLifecycleChanged(state));
  }

  @override
  Future<void> close() {
    WidgetsBinding.instance.removeObserver(this);
    _accelerometerSub?.cancel();
    _magnetometerSub?.cancel();
    _mapSubscription?.cancel();
    return super.close();
  }
}
