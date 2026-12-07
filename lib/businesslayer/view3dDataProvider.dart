import 'dart:math' as math;

import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/businesslayer/httpProvider.dart';
import 'package:be_on_top/businesslayer/routingProvider.dart';
import 'package:be_on_top/domainlayer/outdoorActivity.dart';
import 'package:be_on_top/domainlayer/outdoorRouteGeometry.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';

export 'package:be_on_top/domainlayer/outdoorRouteGeometry.dart';

class   OutdoorRouteData {
  const OutdoorRouteData({
    required this.id,
    required this.name,
    required this.points,
    required this.tags,
    required this.distanceMeters,
    this.routeDifficulty,
    this.sections = const [],
    this.isClimbing = false,
    this.hasStart = true,
    this.hasEnd = true,
  });

  final String id;
  final String name;
  final List<OutdoorRoutePoint> points;
  final Map<String, String> tags;
  final double distanceMeters;
  final String? routeDifficulty;
  final List<OutdoorRouteSection> sections;
  final bool isClimbing;
  final bool hasStart;
  final bool hasEnd;

  String? get difficulty =>
      routeDifficulty ??
      tags['via_ferrata:scale'] ??
      tags['via_ferrata_scale'] ??
      tags['sac_scale'] ??
      tags['climbing:grade:uiaa'] ??
      tags['climbing:grade:fr'];
}

class View3dDataResult {
  const View3dDataResult({
    this.peaks = const [],
    this.routes = const [],
    this.viaFerratas = const [],
    this.isOffline = false,
  });

  final List<PeakLocation> peaks;
  final List<OutdoorRouteData> routes;
  final List<ViaFerrataRoute> viaFerratas;
  final bool isOffline;
}

abstract interface class View3dDataSource {
  Future<View3dDataResult> load({
    required double latitude,
    required double longitude,
    required View3dActivity activity,
    required bool online,
  });
}

class View3dDataProvider implements View3dDataSource {
  View3dDataProvider({
    HttpProvider? httpProvider,
    RoutingService? routingService,
    BusinessRepository? repository,
  }) : _httpProvider = httpProvider ?? HttpProvider(),
       _routingService = routingService ?? RoutingService(),
       _repository = repository ?? BusinessRepository.get();

  final HttpProvider _httpProvider;
  final RoutingService _routingService;
  final BusinessRepository _repository;

  @override
  Future<View3dDataResult> load({
    required double latitude,
    required double longitude,
    required View3dActivity activity,
    required bool online,
  }) async {
    if (!online) {
      final peaks = activity != View3dActivity.running
          ? _repository
                .loadWaypoints()
                .where((point) => point.type == WaypointType.peak)
                .map((point) {
                  final routePoint = point.routePoints.target;
                  final routeHeight = routePoint?.altitude ?? 0.0;
                  return PeakLocation(
                    name: point.name,
                    latitude: routePoint?.latitude ?? point.latitude,
                    longitude: routePoint?.longitude ?? point.longitude,
                    elevationMeters: routeHeight != 0 ? routeHeight :
                        (point.altitude != 0 ? point.altitude : null),
                  );
                })
                .where(
                  (point) =>
                      point.latitude.isFinite &&
                      point.longitude.isFinite &&
                      point.name.isNotEmpty &&
                      _distanceMeters(
                            latitude,
                            longitude,
                            point.latitude,
                            point.longitude,
                          ) <=
                          10000,
                )
                .toList()
          : const <PeakLocation>[];
      final ferratas = switch (activity) {
        View3dActivity.hiking || View3dActivity.climbing ||
        View3dActivity.viaFerrata => true,
        _ => false,
      };
      final cachedFerratas = ferratas
          ? await _routingService.searchViaFerratas(
              latitude: latitude,
              longitude: longitude,
              online: false,
            )
          : null;
      return View3dDataResult(
        peaks: peaks,
        viaFerratas: cachedFerratas?.routes ?? const [],
        isOffline: true,
      );
    }

    final response = await _httpProvider.fetchOutdoorData(
      latitude: latitude,
      longitude: longitude,
      activity: _activityName(activity),
      radiusMeters: 10000,
    );
    return View3dDataResult(
      peaks: response.peaks
          .where((peak) => peak.points.isNotEmpty)
          .map(
            (peak) => PeakLocation(
              name: peak.name,
              latitude: peak.points.first.latitude,
              longitude: peak.points.first.longitude,
              elevationMeters: peak.elevationMeters,
            ),
          )
          .toList(),
      routes: response.routes.map(_toRoute).toList(),
      viaFerratas: response.viaFerratas.map(_toViaFerrata).toList(),
    );
  }

  OutdoorRouteData _toRoute(OutdoorApiFeature feature) => OutdoorRouteData(
    id: feature.id,
    name: feature.name,
    points: feature.points.map(_toPoint).toList(),
    tags: const {},
    distanceMeters: feature.distanceMeters,
    routeDifficulty: feature.difficulty,
    sections: _toSections(feature),
    isClimbing: feature.kind == 'climbing',
    hasStart: feature.hasStart,
    hasEnd: feature.hasEnd,
  );

  ViaFerrataRoute _toViaFerrata(OutdoorApiFeature feature) => ViaFerrataRoute(
    osmId: feature.id,
    name: feature.name,
    points: feature.points
        .map(
          (point) => ViaFerrataPoint(
            latitude: point.latitude,
            longitude: point.longitude,
            elevationMeters: point.elevationMeters,
          ),
        )
        .toList(),
    tags: feature.difficulty == null
        ? const {}
        : {'via_ferrata:scale': feature.difficulty!},
    distanceMeters: feature.distanceMeters,
    sections: _toSections(feature),
    hasStart: feature.hasStart,
    hasEnd: feature.hasEnd,
  );

  List<OutdoorRouteSection> _toSections(OutdoorApiFeature feature) => [
    for (final section in feature.sections)
      OutdoorRouteSection(
        points: section.points.map(_toPoint).toList(),
        name: section.name,
        difficulty: section.difficulty,
      ),
  ];

  OutdoorRoutePoint _toPoint(OutdoorApiPoint point) => OutdoorRoutePoint(
    latitude: point.latitude,
    longitude: point.longitude,
    elevationMeters: point.elevationMeters,
  );

  String _activityName(View3dActivity activity) => switch (activity) {
    View3dActivity.hiking => 'hiking',
    View3dActivity.cycling => 'cycling',
    View3dActivity.mountainBiking => 'mountainBiking',
    View3dActivity.climbing => 'climbing',
    View3dActivity.viaFerrata => 'viaFerrata',
    View3dActivity.running => 'running',
  };

  double _distanceMeters(
    double startLatitude,
    double startLongitude,
    double endLatitude,
    double endLongitude,
  ) {
    const earthRadius = 6371000.0;
    final startLat = startLatitude * math.pi / 180;
    final endLat = endLatitude * math.pi / 180;
    final deltaLat = endLat - startLat;
    final deltaLon = (endLongitude - startLongitude) * math.pi / 180;
    final a =
        math.pow(math.sin(deltaLat / 2), 2) +
        math.cos(startLat) *
            math.cos(endLat) *
            math.pow(math.sin(deltaLon / 2), 2);
    return earthRadius * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
}
