import 'dart:math';

class BBox {
  final double minLat, minLon, maxLat, maxLon;
  BBox(this.minLat, this.minLon, this.maxLat, this.maxLon);
}

BBox bboxFromCenter(double lat, double lon, double radiusMeters) {
  const mPerDegLat = 111320.0;
  final dLat = radiusMeters / mPerDegLat;
  final dLon = radiusMeters / (mPerDegLat * cos(lat * pi / 180));
  return BBox(
    (lat - dLat).clamp(-85.0511, 85.0511),
    lon - dLon,
    (lat + dLat).clamp(-85.0511, 85.0511),
    lon + dLon,
  );
}