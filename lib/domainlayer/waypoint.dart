import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:objectbox/objectbox.dart';

enum WaypointType { waypoint, peak }

@Entity()
class Waypoint {
  @Id()
  int id = 0;

  String name = '';
  String description = '';
  List<int> pictureData = [];
  bool tempsave = false;
  int typeIndex = 0;
  double latitude = 0;
  double longitude = 0;
  double altitude = 0;
  ToOne<RoutePoint> routePoints = ToOne<RoutePoint>();

  @Transient()
  WaypointType get type => WaypointType.values[typeIndex];

  set type(WaypointType value) => typeIndex = value.index;
}
