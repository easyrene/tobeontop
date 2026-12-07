import 'package:be_on_top/datalayer/httpRoutes.dart';
import 'package:dio/dio.dart';

class PeakLocation {
  const PeakLocation({
    required this.name,
    required this.latitude,
    required this.longitude,
    this.elevationMeters,
  });

  final String name;
  final double latitude;
  final double longitude;
  final double? elevationMeters;
}

class OutdoorApiPoint {
  const OutdoorApiPoint({
    required this.latitude,
    required this.longitude,
    this.elevationMeters,
  });

  final double latitude;
  final double longitude;
  final double? elevationMeters;

  factory OutdoorApiPoint.fromJson(Map<String, dynamic> json) =>
      OutdoorApiPoint(
        latitude: _readDouble(json, 'latitude'),
        longitude: _readDouble(json, 'longitude'),
        elevationMeters: _readOptionalDouble(json, 'elevationMeters'),
      );
}

class OutdoorApiSection {
  const OutdoorApiSection({required this.points, this.name, this.difficulty});

  final List<OutdoorApiPoint> points;
  final String? name;
  final String? difficulty;

  factory OutdoorApiSection.fromJson(Map<String, dynamic> json) =>
      OutdoorApiSection(
        points: _readOutdoorPoints(json),
        name: json['name'] as String?,
        difficulty: json['difficulty'] as String?,
      );
}

class OutdoorApiFeature {
  const OutdoorApiFeature({
    required this.id,
    required this.name,
    required this.points,
    this.distanceMeters = 0,
    this.difficulty,
    this.elevationMeters,
    this.kind,
    this.sections = const [],
    this.hasStart = true,
    this.hasEnd = true,
  });

  final String id;
  final String name;
  final List<OutdoorApiPoint> points;
  final double distanceMeters;
  final String? difficulty;
  final double? elevationMeters;
  final String? kind;
  final List<OutdoorApiSection> sections;
  final bool hasStart;
  final bool hasEnd;

  factory OutdoorApiFeature.fromJson(
    Map<String, dynamic> json,
  ) => OutdoorApiFeature(
    id: _readString(json, 'id'),
    name: _readString(json, 'name'),
    points: _readOutdoorPoints(json),
    distanceMeters: _readOptionalDouble(json, 'distanceMeters') ?? 0,
    difficulty: json['difficulty'] as String?,
    elevationMeters: _readOptionalDouble(json, 'elevationMeters'),
    kind: json['kind'] as String?,
    sections: json['sections'] == null
        ? const []
        : _readList(json, 'sections')
              .map((value) => OutdoorApiSection.fromJson(
                Map<String, dynamic>.from(value as Map),
              ))
              .toList(),
    hasStart: json['hasStart'] as bool? ?? true,
    hasEnd: json['hasEnd'] as bool? ?? true,
  );
}

List<OutdoorApiPoint> _readOutdoorPoints(Map<String, dynamic> json) =>
    _readList(json, 'points')
        .map((point) => OutdoorApiPoint.fromJson(
          Map<String, dynamic>.from(point as Map),
        ))
        .toList();

class OutdoorApiData {
  const OutdoorApiData({
    this.routes = const [],
    this.viaFerratas = const [],
    this.peaks = const [],
  });

  final List<OutdoorApiFeature> routes;
  final List<OutdoorApiFeature> viaFerratas;
  final List<OutdoorApiFeature> peaks;

  factory OutdoorApiData.fromJson(Map<String, dynamic> json) => OutdoorApiData(
    routes: _readFeatures(json, 'routes'),
    viaFerratas: _readFeatures(json, 'viaFerratas'),
    peaks: _readFeatures(json, 'peaks'),
  );
}

class HttpProvider {
  HttpProvider({Dio? dio, String? endpoint, String? peaksEndpoint})
    : _dio = dio ?? Dio(),
      _endpoint = endpoint ?? HttpRoutes.getRoute(Route.outdoorData),
      _peaksEndpoint = peaksEndpoint ?? HttpRoutes.getRoute(Route.overpassPeaks);

  final Dio _dio;
  final String _endpoint;
  final String _peaksEndpoint;

  Future<OutdoorApiData> fetchOutdoorData({
    required double latitude,
    required double longitude,
    required String activity,
    double radiusMeters = 10000,
  }) async {
    _validateQuery(latitude, longitude, radiusMeters);
    if (!const {
      'hiking',
      'cycling',
      'mountainBiking',
      'climbing',
      'viaFerrata',
      'running',
    }.contains(activity)) {
      throw ArgumentError.value(activity, 'activity');
    }

    final response = await _dio.post<dynamic>(
      _endpoint,
      data: {
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
        'activity': activity,
      },
      options: Options(
        headers: const {'Accept': 'application/json'},
        responseType: ResponseType.json,
      ),
    );
    if (response.data is! Map) {
      throw const FormatException('Ungültige Outdoor-Daten vom API-Server.');
    }
    return OutdoorApiData.fromJson(
      Map<String, dynamic>.from(response.data as Map),
    );
  }

  Future<List<PeakLocation>> fetchPeaks({
    required double latitude,
    required double longitude,
    double radiusMeters = 20000,
  }) async {
    _validateQuery(latitude, longitude, radiusMeters);
    final response = await _dio.post<dynamic>(
      _peaksEndpoint,
      data: {
        'latitude': latitude,
        'longitude': longitude,
        'radiusMeters': radiusMeters,
      },
      options: Options(
        headers: const {'Accept': 'application/json'},
        responseType: ResponseType.json,
      ),
    );
    final data = response.data;
    if (data is! List) {
      throw const FormatException('Ungültige Gipfeldaten vom API-Server.');
    }
    return [
      for (final item in data) _readPeak(Map<String, dynamic>.from(item as Map)),
    ];
  }

  PeakLocation _readPeak(Map<String, dynamic> peak) => PeakLocation(
    name: _readString(peak, 'name'),
    latitude: _readDouble(peak, 'latitude'),
    longitude: _readDouble(peak, 'longitude'),
    elevationMeters: _readOptionalDouble(peak, 'elevationMeters'),
  );

  void _validateQuery(double latitude, double longitude, double radiusMeters) {
    if (!latitude.isFinite || latitude < -90 || latitude > 90) {
      throw ArgumentError.value(latitude, 'latitude');
    }
    if (!longitude.isFinite || longitude < -180 || longitude > 180) {
      throw ArgumentError.value(longitude, 'longitude');
    }
    if (!radiusMeters.isFinite || radiusMeters <= 0 || radiusMeters > 50000) {
      throw ArgumentError.value(radiusMeters, 'radiusMeters');
    }
  }
}

List<OutdoorApiFeature> _readFeatures(Map<String, dynamic> json, String key) {
  final values = json[key];
  if (values is! List) {
    throw FormatException('Outdoor-Daten enthalten keine Liste "$key".');
  }
  return values
      .map(
        (value) =>
            OutdoorApiFeature.fromJson(Map<String, dynamic>.from(value as Map)),
      )
      .toList();
}

List<dynamic> _readList(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) throw FormatException('Ungültige "$key"-Daten.');
  return value;
}

String _readString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Ungültiger "$key"-Wert.');
  }
  return value;
}

double _readDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num || !value.toDouble().isFinite) {
    throw FormatException('Ungültiger "$key"-Wert.');
  }
  return value.toDouble();
}

double? _readOptionalDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! num || !value.toDouble().isFinite) {
    throw FormatException('Ungültiger "$key"-Wert.');
  }
  return value.toDouble();
}
