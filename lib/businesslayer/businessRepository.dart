import 'dart:typed_data';

import 'package:be_on_top/businesslayer/basic/basicFunctions.dart';
import 'package:be_on_top/businesslayer/httpProvider.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/user.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:be_on_top/objectbox.g.dart';
import 'package:objectbox/objectbox.dart';

import 'dbDataProvider.dart';

class BusinessRepository {
  late final DBDataProvider _db;
  static final _instance = BusinessRepository();

  static BusinessRepository get() => _instance;

  Future<void> init() async {
    _db = await DBDataProvider.create(false);
  }

  Future<User?> getUser() async {
    var users = _db.userBox.getAll();
    if (users.isEmpty) return null;
    return users.first;
  }

  Future<void> deleteUser() async {
    await _db.userBox.removeAllAsync();
  }

  Future<void> saveUser(User user) async {
    if (user.id == 0) {
      final users = _db.userBox.getAll();
      if (users.isNotEmpty) {
        user.id = users.first.id;
      }
    }
    user.id = await _db.userBox.putAsync(user);
  }

  Future<Configuration> loadConfig() async {
    Configuration result;
    List<Configuration> configs = _db.configBox.getAll();
    if (configs.isEmpty) {
      result = Configuration();
      _db.configBox.put(result);
    } else {
      result = configs.first;
    }
    return result;
  }

  List<Waypoint> getTempWaypoints() {
    Query<Waypoint> query = _db.waypointBox
        .query(Waypoint_.tempsave.equals(true))
        .build();
    List<Waypoint> points = query.find();
    query.close();
    return points;
  }

  void updateWaypoint(Waypoint w, RoutePoint r) async {
    w.routePoints.target = r;
    r.wayPoints.add(w);
    w.tempsave = false;
    _db.waypointBox.put(w);
    _db.routePointBox.put(r);
  }

  Future<void> saveConfig(Configuration config) async {
    await _db.configBox.putAsync(config);
  }

  void dispose() {
    _db.close();
  }

  void saveRouteResult(RouteResult routeResult) {
    _db.routeResult.put(routeResult);
  }

  void saveRecordedRouteResult(RouteResult routeResult) {
    _db.store.runInTransaction(TxMode.write, () {
      _db.routeResult.put(routeResult);
      /*final routePointIds = routeResult.routePoints
          .map((routePoint) => routePoint.id)
          .toSet();*/
      int id = 0;
      for (final waypoint in _db.waypointBox.getAll()) {
        if (!waypoint.tempsave) continue;
        for (int i = id; i < routeResult.routePoints.length; i++) {
          //final routePointId = waypoint.routePoints.targetId;
          RoutePoint p = routeResult.routePoints[i];
          print(
            '${waypoint.longitude} ${p.longitude} ${waypoint.altitude} ${p.altitude}',
          );
          if (waypoint.longitude == p.longitude &&
              waypoint.latitude == p.latitude) {
            waypoint.routePoints.target = p;
            waypoint.tempsave = false;
            _db.waypointBox.put(waypoint);
            id = i;
            break;
          }
        }
      }
    });
  }

  List<RouteResult> loadRouteResults() {
    final results = _db.routeResult.getAll();
    results.sort(
      (a, b) => (b.date ?? DateTime.fromMillisecondsSinceEpoch(0)).compareTo(
        a.date ?? DateTime.fromMillisecondsSinceEpoch(0),
      ),
    );
    return results;
  }

  void deleteRouteResult(RouteResult routeResult) {
    _db.routeResult.remove(routeResult.id);
  }

  List<RouteResult> getAllResults() {
    return _db.routeResult.getAll();
  }

  Waypoint saveWaypoint({
    required String name,
    required String description,
    required List<Uint8List> pictures,
    required bool tempsave,
    required double longitude,
    required double latitude,
    required double altitude,
    WaypointType type = WaypointType.waypoint,
  }) {
    final waypoint = Waypoint()
      ..name = name.trim()
      ..description = description.trim()
      ..pictureData = BasicFunctions.encodePictures(pictures)
      ..tempsave = tempsave
      ..type = type
      ..longitude = longitude
      ..latitude = latitude
      ..altitude = altitude;
    _db.waypointBox.put(waypoint);
    return waypoint;
  }

  Future<List<Waypoint>> fetchAndSavePeaks({
    required double latitude,
    required double longitude,
    double radiusMeters = 20000,
    HttpProvider? httpProvider,
  }) async {
    final peaks = await (httpProvider ?? HttpProvider()).fetchPeaks(
      latitude: latitude,
      longitude: longitude,
      radiusMeters: radiusMeters,
    );

    return _db.store.runInTransaction(TxMode.write, () {
      return peaks.map((peak) {
        final routePoint = RoutePoint(
          peak.latitude,
          peak.longitude,
          0,
          0,
          0,
          0,
          DateTime.now(),
          peak.latitude,
          peak.longitude,
          0,
          0,
          0,
        );
        final waypoint = Waypoint()
          ..name = peak.name
          ..type = WaypointType.peak
          ..routePoints.targetId = _db.routePointBox.put(routePoint);
        _db.waypointBox.put(waypoint);
        return waypoint;
      }).toList();
    });
  }

  List<Waypoint> loadWaypoints() => _db.waypointBox.getAll();

  void deleteTemporaryWaypoints() {
    final temporaryWaypoints = _db.waypointBox
        .getAll()
        .where((waypoint) => waypoint.tempsave)
        .toList();
    final temporaryPointIds = temporaryWaypoints
        .map((waypoint) => waypoint.routePoints.targetId)
        .where((id) => id != 0)
        .toSet();

    _db.store.runInTransaction(TxMode.write, () {
      for (final waypoint in temporaryWaypoints) {
        _db.waypointBox.remove(waypoint.id);
      }
      for (final pointId in temporaryPointIds) {
        _db.routePointBox.remove(pointId);
      }
    });
  }

  void initFirstStartup() {
    loadConfig();
  }
}
