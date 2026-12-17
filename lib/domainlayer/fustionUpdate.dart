class FusionUpdate {
  final int id;
  final double lat;
  final double lon;
  final double speedMps;
  final double yawRadians;
  final double horizontalAccuracyMeters;
  final double alt;
  final int time;
  final double heading;
  final double? originalGpsLatitude;
  final double? originalGpsLongitude;
  final double? originalGpsSpeedMps;
  final double? originalGpsBearingRadians;
  final double? originalGpsAccuracyMeters;
  final double? originalGpsAltitudeMeters;
  final int? gpsMeasurementTimeMs;
  final int? gpsMeasurementElapsedMs;
  final int? gpsMeasurementElapsedNanos;
  final int? gpsReplayRunId;
  final bool hasRawGpsDistanceInputs;
  final int altitudeEpoch;
  final bool isMock;
  final bool isGpsUpdate;

  FusionUpdate({
    required this.id,
    required this.lat,
    required this.lon,
    required this.speedMps,
    required this.yawRadians,
    required this.horizontalAccuracyMeters,
    required this.alt,
    required this.time,
    required this.heading,
    double? originalGpsLatitude,
    double? originalGpsLongitude,
    double? originalGpsSpeedMps,
    double? originalGpsBearingRadians,
    double? originalGpsAccuracyMeters,
    double? originalGpsAltitudeMeters,
    bool useAltitudeAsRawFallback = true,
    this.gpsMeasurementTimeMs,
    this.gpsMeasurementElapsedMs,
    this.gpsMeasurementElapsedNanos,
    this.gpsReplayRunId,
    bool? hasRawGpsDistanceInputs,
    this.altitudeEpoch = 0,
    this.isMock = false,
    this.isGpsUpdate = false,
  }) : originalGpsLatitude = originalGpsLatitude ?? lat,
       originalGpsLongitude = originalGpsLongitude ?? lon,
       originalGpsSpeedMps = originalGpsSpeedMps ?? speedMps,
       originalGpsBearingRadians = originalGpsBearingRadians ?? yawRadians,
       originalGpsAccuracyMeters =
           originalGpsAccuracyMeters ?? horizontalAccuracyMeters,
       hasRawGpsDistanceInputs =
           hasRawGpsDistanceInputs ??
           (originalGpsLatitude != null &&
               originalGpsLongitude != null &&
               originalGpsSpeedMps != null &&
               originalGpsSpeedMps.isFinite &&
               originalGpsSpeedMps >= 0 &&
               originalGpsAccuracyMeters != null &&
               originalGpsAccuracyMeters.isFinite &&
               originalGpsAccuracyMeters > 0),
       originalGpsAltitudeMeters =
           originalGpsAltitudeMeters ??
           (useAltitudeAsRawFallback && alt.isFinite ? alt : null);

  FusionUpdate copyWith({
    int? id,
    double? lat,
    double? lon,
    double? speedMps,
    double? yawRadians,
    double? horizontalAccuracyMeters,
    double? alt,
    int? time,
    double? heading,
    double? originalGpsLatitude,
    double? originalGpsLongitude,
    double? originalGpsSpeedMps,
    double? originalGpsBearingRadians,
    double? originalGpsAccuracyMeters,
    double? originalGpsAltitudeMeters,
    bool? isGpsUpdate,
  }) {
    return FusionUpdate(
      id: id ?? this.id,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      speedMps: speedMps ?? this.speedMps,
      yawRadians: yawRadians ?? this.yawRadians,
      horizontalAccuracyMeters:
          horizontalAccuracyMeters ?? this.horizontalAccuracyMeters,
      alt: alt ?? this.alt,
      time: time ?? this.time,
      heading: heading ?? this.heading,
      originalGpsLatitude: originalGpsLatitude ?? this.originalGpsLatitude,
      originalGpsLongitude: originalGpsLongitude ?? this.originalGpsLongitude,
      originalGpsSpeedMps: originalGpsSpeedMps ?? this.originalGpsSpeedMps,
      originalGpsBearingRadians:
          originalGpsBearingRadians ?? this.originalGpsBearingRadians,
      originalGpsAccuracyMeters:
          originalGpsAccuracyMeters ?? this.originalGpsAccuracyMeters,
      originalGpsAltitudeMeters:
          originalGpsAltitudeMeters ?? this.originalGpsAltitudeMeters,
      useAltitudeAsRawFallback: false,
      gpsMeasurementTimeMs: gpsMeasurementTimeMs,
      gpsMeasurementElapsedMs: gpsMeasurementElapsedMs,
      gpsMeasurementElapsedNanos: gpsMeasurementElapsedNanos,
      gpsReplayRunId: gpsReplayRunId,
      hasRawGpsDistanceInputs: hasRawGpsDistanceInputs,
      altitudeEpoch: altitudeEpoch,
      isMock: isMock,
      isGpsUpdate: isGpsUpdate ?? this.isGpsUpdate,
    );
  }

  factory FusionUpdate.fromMap(Map<dynamic, dynamic> map) {
    return FusionUpdate(
      id: (map['id'] as num?)?.toInt() ?? 0,
      lat: map['lat'] as double,
      lon: map['lon'] as double,
      speedMps: map['speed'] as double,
      yawRadians: map['yaw'] as double,
      horizontalAccuracyMeters: (map['accuracy'] as num).toDouble(),
      alt: (map['alt'] as num?)?.toDouble() ?? double.nan,
      time: map['time'] as int,
      heading: (map['heading'] as num).toDouble(),
      originalGpsLatitude: (map['originalGpsLatitude'] as num?)?.toDouble(),
      originalGpsLongitude: (map['originalGpsLongitude'] as num?)?.toDouble(),
      originalGpsSpeedMps: (map['originalGpsSpeedMps'] as num?)?.toDouble(),
      originalGpsBearingRadians: (map['originalGpsBearingRadians'] as num?)
          ?.toDouble(),
      originalGpsAccuracyMeters: (map['originalGpsAccuracyMeters'] as num?)
          ?.toDouble(),
      originalGpsAltitudeMeters: (map['originalGpsAltitudeMeters'] as num?)
          ?.toDouble(),
      useAltitudeAsRawFallback: false,
      gpsMeasurementTimeMs: (map['gpsMeasurementTimeMs'] as num?)?.toInt(),
      gpsMeasurementElapsedMs: (map['gpsMeasurementElapsedMs'] as num?)
          ?.toInt(),
      gpsMeasurementElapsedNanos: (map['gpsMeasurementElapsedNanos'] as num?)
          ?.toInt(),
      gpsReplayRunId: (map['gpsReplayRunId'] as num?)?.toInt(),
      altitudeEpoch: (map['altitudeEpoch'] as num?)?.toInt() ?? 0,
      isMock: map['isMock'] as bool? ?? false,
      isGpsUpdate: map['isGpsUpdate'] as bool? ?? false,
    );
  }
}
