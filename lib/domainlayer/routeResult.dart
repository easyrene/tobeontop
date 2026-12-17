import 'dart:convert';

import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:objectbox/objectbox.dart';

@Entity()
class RouteResult {
  RouteResult();

  @Id()
  int id = 0;
  @Property(type: PropertyType.date)
  DateTime? date;
  String name = '';
  String? activityProfileKey;
  String? routeStatsJson;
  int durationMilliseconds = 0;
  ToMany<RoutePoint> routePoints = ToMany<RoutePoint>();

  @Transient()
  RouteStats? get routeStats {
    final json = routeStatsJson;
    if (json == null) return null;
    return RouteStats.fromJson(
      Map<String, dynamic>.from(jsonDecode(json) as Map),
    );
  }

  set routeStats(RouteStats? stats) {
    routeStatsJson = stats == null ? null : jsonEncode(stats.toJson());
  }

  @Transient()
  bool isOnline = false;

  @Transient()
  String? onlineId;

  @Transient()
  bool isPublic = false;
}
