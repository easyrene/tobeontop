import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:objectbox/objectbox.dart';

@Entity()
class Route {
  @Id()
  int id = 0;
  String name = '';
  String description = '';
  int dateTime=0;

  Route();

  ToMany<RouteResult> results = ToMany<RouteResult>();

}