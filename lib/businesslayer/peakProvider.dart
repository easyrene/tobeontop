import 'dart:math' as math;

import 'package:be_on_top/businesslayer/dbDataProvider.dart';
import 'package:be_on_top/datalayer/httpRoutes.dart';
import 'package:be_on_top/domainlayer/peakEntry.dart';
import 'package:be_on_top/domainlayer/overpassPeak.dart';
import 'package:be_on_top/objectbox.g.dart';
import 'package:dio/dio.dart';

enum PeakEntryTab { own, current, browse }

abstract interface class PeakCache {
  void saveAll(List<OverpassPeak> peaks);
  List<OverpassPeak> getAll();
}

class ObjectBoxPeakCache implements PeakCache {
  ObjectBoxPeakCache(this._box);

  final Box<OverpassPeak> _box;

  @override
  void saveAll(List<OverpassPeak> peaks) {
    for (final peak in peaks) {
      final query = _box.query(OverpassPeak_.osmId.equals(peak.osmId)).build();
      try {
        peak.id = query.findFirst()?.id ?? 0;
      } finally {
        query.close();
      }
      _box.put(peak);
    }
  }

  @override
  List<OverpassPeak> getAll() => _box.getAll();
}

abstract interface class PeakDataSource {
  Future<List<PeakEntry>> loadEntries(PeakEntryTab tab);
  Future<List<OverpassPeak>> loadNearbyPeaks({
    required double latitude,
    required double longitude,
    required double radiusMeters,
  });
  bool isWithinFiveMetersOfPeak(double latitude, double longitude);
}

class PeakProvider implements PeakDataSource {
  PeakProvider({required Dio dio, PeakCache? peakCache})
    : _dio = dio,
      _peakCache = peakCache;

  final Dio _dio;
  final PeakCache? _peakCache;
  PeakCache get _localPeaks =>
      _peakCache ?? ObjectBoxPeakCache(DBDataProvider().overpassPeakBox);

  @override
  Future<List<PeakEntry>> loadEntries(PeakEntryTab tab) async {
    final response = switch (tab) {
      PeakEntryTab.own => await _dio.get<dynamic>(
        HttpRoutes.getRoute(Route.myPeakEntries),
      ),
      PeakEntryTab.current => await _dio.get<dynamic>(
        HttpRoutes.getRoute(Route.currentPeakEntries),
      ),
      PeakEntryTab.browse => await _dio.get<dynamic>(
        HttpRoutes.getRoute(Route.peakEntries),
        queryParameters: const {'count': 50},
      ),
    };

    if (response.data is! List) {
      throw const FormatException('Ungültige Gipfelbucheinträge vom Server.');
    }
    return (response.data as List)
        .map(
          (entry) =>
              PeakEntry.fromJson(Map<String, dynamic>.from(entry as Map)),
        )
        .toList();
  }

  @override
  Future<List<OverpassPeak>> loadNearbyPeaks({
    required double latitude,
    required double longitude,
    required double radiusMeters,
  }) async {
    final response = await _dio.post<dynamic>(
      HttpRoutes.getRoute(Route.overpassPeaks),
      data: {
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
      },
    );
    if (response.data is! List) {
      throw const FormatException('Ungültige Gipfel von der Overpass-Abfrage.');
    }
    final peaks = (response.data as List)
        .map(
          (peak) =>
              OverpassPeak.fromJson(Map<String, dynamic>.from(peak as Map)),
        )
        .toList();
    _localPeaks.saveAll(peaks);
    return peaks;
  }

  @override
  bool isWithinFiveMetersOfPeak(double latitude, double longitude) {
    if (!latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180) {
      return false;
    }

    return _localPeaks.getAll().any(
      (peak) =>
          _distanceMeters(latitude, longitude, peak.latitude, peak.longitude) <=
          5,
    );
  }

  double _distanceMeters(
    double latitude1,
    double longitude1,
    double latitude2,
    double longitude2,
  ) {
    const earthRadiusMeters = 6371000.0;
    double radians(double degrees) => degrees * math.pi / 180;

    final latitudeDelta = radians(latitude2 - latitude1);
    final longitudeDelta = radians(longitude2 - longitude1);
    final haversine =
        math.pow(math.sin(latitudeDelta / 2), 2) +
        math.cos(radians(latitude1)) *
            math.cos(radians(latitude2)) *
            math.pow(math.sin(longitudeDelta / 2), 2);
    final boundedHaversine = haversine.clamp(0.0, 1.0);
    return earthRadiusMeters *
        2 *
        math.atan2(
          math.sqrt(boundedHaversine),
          math.sqrt(1 - boundedHaversine),
        );
  }
}
