import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:be_on_top/domainlayer/outdoorRouteGeometry.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

//https://github.com/Jorl17/open-elevation/blob/master/docs/host-your-own.md
class ViaFerrataPoint {
  const ViaFerrataPoint({
    required this.latitude,
    required this.longitude,
    this.elevationMeters,
  });

  final double latitude;
  final double longitude;
  final double? elevationMeters;

  ViaFerrataPoint withElevation(double? elevation) => ViaFerrataPoint(
    latitude: latitude,
    longitude: longitude,
    elevationMeters: elevation,
  );

  Map<String, Object?> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'elevationMeters': elevationMeters,
  };

  factory ViaFerrataPoint.fromJson(Map<String, dynamic> json) =>
      ViaFerrataPoint(
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        elevationMeters: (json['elevationMeters'] as num?)?.toDouble(),
      );
}

class ViaFerrataRoute {
  const ViaFerrataRoute({
    required this.osmId,
    required this.name,
    required this.points,
    required this.tags,
    required this.distanceMeters,
    this.sections = const [],
    this.hasStart = true,
    this.hasEnd = true,
  });

  final String osmId;
  final String name;
  final List<ViaFerrataPoint> points;
  final Map<String, String> tags;
  final double distanceMeters;
  final List<OutdoorRouteSection> sections;
  final bool hasStart;
  final bool hasEnd;

  String? get difficulty =>
      tags['via_ferrata:scale'] ??
      tags['via_ferrata_scale'] ??
      tags['sac_scale'];

  double? get elevationGainMeters {
    if (points.length < 2 ||
        points.any((point) => point.elevationMeters == null)) {
      return null;
    }
    var gain = 0.0;
    for (var index = 1; index < points.length; index++) {
      final delta =
          points[index].elevationMeters! - points[index - 1].elevationMeters!;
      if (delta > 0) gain += delta;
    }
    return gain;
  }

  Map<String, Object?> toJson() => {
    'osmId': osmId,
    'name': name,
    'points': points.map((point) => point.toJson()).toList(),
    'tags': tags,
    'distanceMeters': distanceMeters,
  };

  factory ViaFerrataRoute.fromJson(
    Map<String, dynamic> json,
  ) => ViaFerrataRoute(
    osmId: json['osmId'] as String,
    name: json['name'] as String,
    points: (json['points'] as List)
        .map(
          (point) =>
              ViaFerrataPoint.fromJson(Map<String, dynamic>.from(point as Map)),
        )
        .toList(),
    tags: Map<String, String>.from(
      (json['tags'] as Map).map(
        (key, value) => MapEntry(key.toString(), value.toString()),
      ),
    ),
    distanceMeters: (json['distanceMeters'] as num).toDouble(),
  );
}

class ViaFerrataSearchResult {
  const ViaFerrataSearchResult({required this.routes, required this.isOffline});

  final List<ViaFerrataRoute> routes;
  final bool isOffline;
}

/// Loads via ferrata geometries from OpenStreetMap and caches them for offline use.
/// Elevations are looked up online and retained in the same local cache.
class RoutingService {
  RoutingService({
    http.Client? client,
    String overpassUrl = 'https://overpass-api.de/api/interpreter',
    String elevationUrl = 'https://api.open-elevation.com/api/v1/lookup',
    Directory? cacheDirectory,
  }) : _client = client ?? http.Client(),
       _overpassUrl = overpassUrl,
       _elevationUrl = elevationUrl,
       _cacheDirectory = cacheDirectory;

  final http.Client _client;
  final String _overpassUrl;
  final String _elevationUrl;
  final Directory? _cacheDirectory;

  Future<ViaFerrataSearchResult> searchViaFerratas({
    required double latitude,
    required double longitude,
    double radiusMeters = 20000,
    bool online = true,
  }) async {
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      throw ArgumentError.value(latitude, 'latitude');
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      throw ArgumentError.value(longitude, 'longitude');
    }
    if (!radiusMeters.isFinite || radiusMeters <= 0 || radiusMeters > 50000) {
      throw ArgumentError.value(radiusMeters, 'radiusMeters');
    }

    if (online) {
      try {
        final routes = await _fetchOnlineRoutes(
          latitude: latitude,
          longitude: longitude,
          radiusMeters: radiusMeters,
        );
        final elevatedRoutes = await _addElevations(routes);
        try {
          await _mergeIntoCache(elevatedRoutes);
        } on FileSystemException {
          // Return online data even if this device cannot write the cache.
        }
        return ViaFerrataSearchResult(routes: elevatedRoutes, isOffline: false);
      } on Exception {
        // Network or service errors fall back to the last locally cached data.
      }
    }

    final cachedRoutes = await _readCache();
    final nearbyRoutes =
        cachedRoutes
            .where(
              (route) => route.points.any(
                (point) =>
                    _distanceMeters(
                      latitude,
                      longitude,
                      point.latitude,
                      point.longitude,
                    ) <=
                    radiusMeters,
              ),
            )
            .toList()
          ..sort(
            (a, b) => _distanceToRoute(
              latitude,
              longitude,
              a,
            ).compareTo(_distanceToRoute(latitude, longitude, b)),
          );
    return ViaFerrataSearchResult(routes: nearbyRoutes, isOffline: true);
  }

  Future<List<ViaFerrataRoute>> _fetchOnlineRoutes({
    required double latitude,
    required double longitude,
    required double radiusMeters,
  }) async {
    final query =
        '''
[out:json][timeout:25];
(
  way(around:${radiusMeters.round()},$latitude,$longitude)["highway"="via_ferrata"];
  relation(around:${radiusMeters.round()},$latitude,$longitude)["route"="via_ferrata"];
);
out body geom;
''';
    final uri = Uri.parse(
      _overpassUrl,
    ).replace(queryParameters: {'data': query});
    final response = await _client
        .get(uri, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 25));
    if (response.statusCode != 200) {
      throw HttpException('Overpass returned ${response.statusCode}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = data['elements'] as List? ?? const [];
    final routes = <ViaFerrataRoute>[];
    for (final rawElement in elements) {
      final element = Map<String, dynamic>.from(rawElement as Map);
      final geometry = _elementGeometry(element);
      final points = geometry
          .map((coordinate) {
            final item = Map<String, dynamic>.from(coordinate as Map);
            final lat = item['lat'];
            final lon = item['lon'];
            if (lat is! num || lon is! num) return null;
            return ViaFerrataPoint(
              latitude: lat.toDouble(),
              longitude: lon.toDouble(),
            );
          })
          .whereType<ViaFerrataPoint>()
          .toList();
      if (points.length < 2) continue;

      final rawTags = element['tags'] as Map? ?? const {};
      final tags = Map<String, String>.from(
        rawTags.map((key, value) => MapEntry(key.toString(), value.toString())),
      );
      final type = element['type'] as String? ?? 'way';
      final id = element['id'];
      final distance = _polylineLength(points);
      routes.add(
        ViaFerrataRoute(
          osmId: '$type/$id',
          name: tags['name'] ?? tags['ref'] ?? 'Klettersteig $id',
          points: points,
          tags: tags,
          distanceMeters: distance,
        ),
      );
    }
    return routes;
  }

  List<dynamic> _elementGeometry(Map<String, dynamic> element) {
    final geometry = element['geometry'];
    if (geometry is List) return geometry;
    final members = element['members'];
    if (members is! List) return const [];
    return [
      for (final member in members)
        if (member is Map && member['geometry'] is List)
          ...(member['geometry'] as List),
    ];
  }

  Future<List<ViaFerrataRoute>> _addElevations(
    List<ViaFerrataRoute> routes,
  ) async {
    final references = <({int routeIndex, int pointIndex})>[];
    for (var routeIndex = 0; routeIndex < routes.length; routeIndex++) {
      for (
        var pointIndex = 0;
        pointIndex < routes[routeIndex].points.length;
        pointIndex++
      ) {
        references.add((routeIndex: routeIndex, pointIndex: pointIndex));
      }
    }
    if (references.isEmpty) return routes;

    final elevations = List<double?>.filled(references.length, null);
    const batchSize = 50;
    for (var start = 0; start < references.length; start += batchSize) {
      final end = math.min(start + batchSize, references.length);
      final batch = references.sublist(start, end);
      final locations = batch
          .map((reference) {
            final point =
                routes[reference.routeIndex].points[reference.pointIndex];
            return '${point.latitude},${point.longitude}';
          })
          .join('|');
      final uri = Uri.parse(
        _elevationUrl,
      ).replace(queryParameters: {'locations': locations});
      try {
        final response = await _client
            .get(uri, headers: const {'Accept': 'application/json'})
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) continue;
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final results = data['results'] as List? ?? const [];
        for (
          var index = 0;
          index < math.min(results.length, batch.length);
          index++
        ) {
          final elevation = (results[index] as Map)['elevation'];
          if (elevation is num) {
            elevations[start + index] = elevation.toDouble();
          }
        }
      } on Exception {
        // Keep route geometry usable even when elevation data is unavailable.
      }
    }

    final updatedPoints = routes.map((route) => route.points.toList()).toList();
    for (var index = 0; index < references.length; index++) {
      final reference = references[index];
      final points = updatedPoints[reference.routeIndex];
      points[reference.pointIndex] = points[reference.pointIndex].withElevation(
        elevations[index],
      );
    }
    return [
      for (var index = 0; index < routes.length; index++)
        ViaFerrataRoute(
          osmId: routes[index].osmId,
          name: routes[index].name,
          points: updatedPoints[index],
          tags: routes[index].tags,
          distanceMeters: routes[index].distanceMeters,
        ),
    ];
  }

  Future<void> _mergeIntoCache(List<ViaFerrataRoute> routes) async {
    final byId = {for (final route in await _readCache()) route.osmId: route};
    for (final route in routes) {
      byId[route.osmId] = route;
    }
    final file = await _cacheFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'routes': byId.values.map((route) => route.toJson()).toList(),
      }),
      flush: true,
    );
  }

  Future<List<ViaFerrataRoute>> _readCache() async {
    try {
      final file = await _cacheFile();
      if (!await file.exists()) return const [];
      final data =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final routes = data['routes'] as List? ?? const [];
      return routes
          .map(
            (route) => ViaFerrataRoute.fromJson(
              Map<String, dynamic>.from(route as Map),
            ),
          )
          .toList();
    } on Exception {
      return const [];
    }
  }

  Future<File> _cacheFile() async {
    final directory = _cacheDirectory ?? await getApplicationSupportDirectory();
    return File(
      '${directory.path}${Platform.pathSeparator}via_ferrata_cache.json',
    );
  }

  double _distanceToRoute(
    double latitude,
    double longitude,
    ViaFerrataRoute route,
  ) {
    return route.points
        .map(
          (point) => _distanceMeters(
            latitude,
            longitude,
            point.latitude,
            point.longitude,
          ),
        )
        .reduce(math.min);
  }

  double _polylineLength(List<ViaFerrataPoint> points) {
    var length = 0.0;
    for (var index = 1; index < points.length; index++) {
      length += _distanceMeters(
        points[index - 1].latitude,
        points[index - 1].longitude,
        points[index].latitude,
        points[index].longitude,
      );
    }
    return length;
  }

  double _distanceMeters(double lat1, double lon1, double lat2, double lon2) {
    const earthRadius = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final firstLat = _toRadians(lat1);
    final secondLat = _toRadians(lat2);
    final h =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(firstLat) *
            math.cos(secondLat) *
            math.pow(math.sin(dLon / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  double _toRadians(double degrees) => degrees * math.pi / 180;

  void dispose() => _client.close();
}
