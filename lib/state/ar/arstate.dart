import 'dart:math' as math;

import 'package:equatable/equatable.dart';

class ArVec3 extends Equatable {
  const ArVec3(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;

  ArVec3 operator +(ArVec3 other) =>
      ArVec3(x + other.x, y + other.y, z + other.z);

  ArVec3 operator -(ArVec3 other) =>
      ArVec3(x - other.x, y - other.y, z - other.z);

  ArVec3 operator *(double scale) => ArVec3(x * scale, y * scale, z * scale);

  double get length => math.sqrt(x * x + y * y + z * z);

  ArVec3 cross(ArVec3 other) => ArVec3(
    y * other.z - z * other.y,
    z * other.x - x * other.z,
    x * other.y - y * other.x,
  );

  ArVec3 normalized() {
    final l = length;
    return l == 0 ? this : this * (1 / l);
  }

  @override
  List<Object?> get props => [x, y, z];
}

class ArAttitude extends Equatable {
  const ArAttitude({required this.east, required this.north, required this.up});

  final ArVec3 east;
  final ArVec3 north;
  final ArVec3 up;

  static ArAttitude? fromSensors({
    required ArVec3 gravity,
    required ArVec3 magnetic,
  }) {
    if (gravity.length < 1e-6 || magnetic.length < 1e-6) return null;

    final up = gravity.normalized();
    final eastRaw = magnetic.cross(up);
    if (eastRaw.length < 0.1 * magnetic.length) return null;

    final east = eastRaw.normalized();
    final north = up.cross(east);
    return ArAttitude(east: east, north: north, up: up);
  }

  ArVec3 worldToDevice(double e, double n, double u) =>
      east * e + north * n + up * u;

  @override
  List<Object?> get props => [east, north, up];
}

class ArState extends Equatable {
  const ArState({this.attitude, this.heading});

  final ArAttitude? attitude;
  final double? heading;

  ArState copyWith({
    ArAttitude? attitude,
    double? heading,
    bool clearAttitude = false,
    bool clearHeading = false,
  }) {
    return ArState(
      attitude: clearAttitude ? null : attitude ?? this.attitude,
      heading: clearHeading ? null : heading ?? this.heading,
    );
  }

  @override
  List<Object?> get props => [attitude, heading];
}
