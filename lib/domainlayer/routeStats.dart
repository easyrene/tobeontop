import 'package:latlong2/latlong.dart';
import 'package:equatable/equatable.dart';

class RouteStats extends Equatable {
  final double totalDistance;
  final double totalAscent;
  final double totalDescent;
  final double highestPoint;
  final double lowestPoint;
  final bool hasElevation;
  final bool elevationLoopClosed;
  final double precision;
  final double speed;
  final double maxSpeed;
  final double minSpeed;
  final double avgSpeed;
  final double pace;
  final List<LatLng> trackingPoints;

  const RouteStats({
    this.totalDistance = 0,
    this.totalAscent = 0,
    this.totalDescent = 0,
    this.highestPoint = 0,
    this.lowestPoint = 0,
    this.hasElevation = false,
    this.elevationLoopClosed = false,
    this.precision = 0,
    this.speed = 0,
    this.maxSpeed = 0,
    this.minSpeed = 0,
    this.avgSpeed = 0,
    this.pace = 0,
    this.trackingPoints = const [],
  });

  Map<String, Object> toJson() => {
    'totalDistance': _finite(totalDistance),
    'totalAscent': _finite(totalAscent),
    'totalDescent': _finite(totalDescent),
    'highestPoint': _finite(highestPoint),
    'lowestPoint': _finite(lowestPoint),
    'hasElevation': hasElevation,
    'elevationLoopClosed': elevationLoopClosed,
    'precision': _finite(precision),
    'speed': _finite(speed),
    'maxSpeed': _finite(maxSpeed),
    'minSpeed': _finite(minSpeed),
    'avgSpeed': _finite(avgSpeed),
    'pace': _finite(pace),
  };

  factory RouteStats.fromJson(Map<String, dynamic> json) => RouteStats(
    totalDistance: _number(json['totalDistance']),
    totalAscent: _number(json['totalAscent']),
    totalDescent: _number(json['totalDescent']),
    highestPoint: _number(json['highestPoint']),
    lowestPoint: _number(json['lowestPoint']),
    hasElevation: json['hasElevation'] as bool? ?? false,
    elevationLoopClosed: json['elevationLoopClosed'] as bool? ?? false,
    precision: _number(json['precision']),
    speed: _number(json['speed']),
    maxSpeed: _number(json['maxSpeed']),
    minSpeed: _number(json['minSpeed']),
    avgSpeed: _number(json['avgSpeed']),
    pace: _number(json['pace']),
  );

  static double _number(Object? value) =>
      value is num && value.isFinite ? value.toDouble() : 0;
  static double _finite(double value) => value.isFinite ? value : 0;

  RouteStats copyWith({
    double? totalDistance,
    double? totalAscent,
    double? totalDescent,
    double? highestPoint,
    double? lowestPoint,
    bool? hasElevation,
    bool? elevationLoopClosed,
    double? precision,
    double? speed,
    double? maxSpeed,
    double? minSpeed,
    double? avgSpeed,
    double? pace,
    List<LatLng>? trackingPoints,
  }) {
    return RouteStats(
      totalDistance: totalDistance ?? this.totalDistance,
      totalAscent: totalAscent ?? this.totalAscent,
      totalDescent: totalDescent ?? this.totalDescent,
      highestPoint: highestPoint ?? this.highestPoint,
      lowestPoint: lowestPoint ?? this.lowestPoint,
      hasElevation: hasElevation ?? this.hasElevation,
      elevationLoopClosed: elevationLoopClosed ?? this.elevationLoopClosed,
      precision: precision ?? this.precision,
      speed: speed ?? this.speed,
      maxSpeed: maxSpeed ?? this.maxSpeed,
      minSpeed: minSpeed ?? this.minSpeed,
      avgSpeed: avgSpeed ?? this.avgSpeed,
      pace: pace ?? this.pace,
      trackingPoints: trackingPoints ?? this.trackingPoints,
    );
  }

  @override
  List<Object?> get props => [
    totalDistance,
    totalAscent,
    totalDescent,
    highestPoint,
    lowestPoint,
    hasElevation,
    elevationLoopClosed,
    precision,
    speed,
    maxSpeed,
    minSpeed,
    avgSpeed,
    pace,
    trackingPoints,
  ];
}
