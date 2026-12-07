class OutdoorRoutePoint {
  const OutdoorRoutePoint({
    required this.latitude,
    required this.longitude,
    this.elevationMeters,
  });

  final double latitude;
  final double longitude;
  final double? elevationMeters;
}

class OutdoorRouteSection {
  const OutdoorRouteSection({
    required this.points,
    this.name,
    this.difficulty,
  });

  final List<OutdoorRoutePoint> points;
  final String? name;
  final String? difficulty;
}
