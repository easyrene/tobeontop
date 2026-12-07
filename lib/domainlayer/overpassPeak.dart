import 'package:objectbox/objectbox.dart';

@Entity()
class OverpassPeak {
  OverpassPeak({
    this.id = 0,
    required this.osmId,
    required this.name,
    required this.latitude,
    required this.longitude,
    this.elevationMeters,
  });

  @Id()
  int id;

  @Unique()
  String osmId;
  String name;
  double latitude;
  double longitude;
  double? elevationMeters;

  factory OverpassPeak.fromJson(Map<String, dynamic> json) {
    final latitude = json['latitude'];
    final longitude = json['longitude'];
    final elevation = json['elevationMeters'];
    if (json['id'] is! String ||
        json['name'] is! String ||
        latitude is! num ||
        longitude is! num ||
        (elevation != null && elevation is! num)) {
      throw const FormatException(
        'Ungültiger Gipfel von der Overpass-Abfrage.',
      );
    }

    return OverpassPeak(
      osmId: json['id'] as String,
      name: json['name'] as String,
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      elevationMeters: (elevation as num?)?.toDouble(),
    );
  }
}
