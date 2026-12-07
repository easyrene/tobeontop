import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:objectbox/objectbox.dart';

@Entity()
class RouteResult {
  RouteResult();

  @Id()
  int id = 0;
  @Property(type: PropertyType.date)
  DateTime? date;
  String name = '';
  ToMany<RoutePoint> routePoints = ToMany<RoutePoint>();

  @Transient()
  bool isOnline = false;

  @Transient()
  String? onlineId;
}
