import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart';

sealed class ArEvent extends Equatable {
  const ArEvent();

  @override
  List<Object?> get props => [];
}

class ArStarted extends ArEvent {
  const ArStarted();
}

class ArStopped extends ArEvent {
  const ArStopped();
}

class ArLifecycleChanged extends ArEvent {
  const ArLifecycleChanged(this.lifecycleState);

  final AppLifecycleState lifecycleState;

  @override
  List<Object?> get props => [lifecycleState];
}

class ArGravityUpdated extends ArEvent {
  const ArGravityUpdated(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  @override
  List<Object?> get props => [x, y, z];
}

class ArMagneticUpdated extends ArEvent {
  const ArMagneticUpdated(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  @override
  List<Object?> get props => [x, y, z];
}

class ArHeadingUpdated extends ArEvent {
  const ArHeadingUpdated(this.heading);

  final double? heading;

  @override
  List<Object?> get props => [heading];
}
