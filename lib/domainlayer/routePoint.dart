import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:objectbox/objectbox.dart';

/// A single lat/lon point, used both for the user's live position and
/// for points along a calculated route.
@Entity()
class RoutePoint {
  @Id()
  int id = 0;
  final double latitude;
  final double longitude;
  final double altitude;
  final double yawRad;
  final double speed;
  final double accuracy;
  final DateTime time;
  final double origLatitude;
  final double origLongitude;
  final double origAltitude;
  final double origYawRad;
  final double origSpeed;
  final bool startsNewTrackSegment;
  final String? elevationSource;

  @Transient()
  int iId = 0;

  ToMany<Waypoint> wayPoints = ToMany<Waypoint>();

  bool get hasValidCoordinates =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;

  RoutePoint(
    this.latitude,
    this.longitude,
    this.altitude,
    this.yawRad,
    this.speed,
    this.accuracy,
    this.time,
    this.origLatitude,
    this.origLongitude,
    this.origAltitude,
    this.origYawRad,
    this.origSpeed, {
    this.startsNewTrackSegment = false,
    this.elevationSource,
  });

  //  RoutePoint.withoutAlt(this.latitude, this.longitude, {this.altitude = 0}, this.time = DateTime.now());

  @override
  String toString() => 'RoutePoint($latitude, $longitude, $altitude)';
}
