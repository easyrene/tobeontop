import 'package:latlong2/latlong.dart';
import 'package:equatable/equatable.dart';

class RouteStats extends Equatable {
  final double totalDistance;
  final double totalAscent;
  final double totalDescent;
  final double highestPoint;
  final double lowestPoint;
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
    this.precision = 0,
    this.speed = 0,
    this.maxSpeed = 0,
    this.minSpeed = 0,
    this.avgSpeed = 0,
    this.pace = 0,
    this.trackingPoints = const [],
  });

  RouteStats copyWith({
    double? totalDistance,
    double? totalAscent,
    double? totalDescent,
    double? highestPoint,
    double? lowestPoint,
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
    totalDistance, totalAscent, totalDescent,
    highestPoint, lowestPoint, precision,
    speed, maxSpeed, minSpeed, avgSpeed, pace,
    trackingPoints,
  ];
}