import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/route.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/overpassPeak.dart';
import 'package:be_on_top/domainlayer/user.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:be_on_top/objectbox.g.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class DBDataProvider {
  late final Store store;
  static late DBDataProvider _instance;

  factory DBDataProvider() => _instance;

  Box<Configuration> configBox;
  Box<Route> routeBox;
  Box<RouteResult> routeResult;
  Box<RoutePoint> routePointBox;
  Box<Waypoint> waypointBox;
  Box<User> userBox;
  Box<OverpassPeak> overpassPeakBox;

  DBDataProvider.withStore(this.store)
    : routeBox = store.box<Route>(),
      configBox = store.box<Configuration>(),
      routeResult = store.box<RouteResult>(),
      routePointBox = store.box<RoutePoint>(),
      waypointBox = store.box<Waypoint>(),
      userBox = store.box<User>(),
      overpassPeakBox = store.box<OverpassPeak>();

  static Future<DBDataProvider> create(bool memory) async {
    final docsDir = await getApplicationDocumentsDirectory();
    // Future<Store> openStore() {...} is defined in the generated objectbox.g.dart
    if (memory) {
      _instance = DBDataProvider.withStore(
        Store(getObjectBoxModel(), directory: "memory:tobeontop-db"),
      );
    } else {
      _instance = DBDataProvider.withStore(
        await openStore(directory: p.join(docsDir.path, "tobeontop-db")),
      );
    }
    return _instance;
  }

  void close() {
    store.close();
  }
}
