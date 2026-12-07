import 'dart:convert';
import 'dart:typed_data';

class PeakEntry {
  const PeakEntry({
    required this.id,
    required this.name,
    required this.textEntry,
    required this.date,
    required this.image,
  });

  final int id;
  final String name;
  final String textEntry;
  final DateTime date;
  final Uint8List image;

  factory PeakEntry.fromJson(Map<String, dynamic> json) {
    final imageData = json['image'];
    return PeakEntry(
      id: _readId(json['id']),
      name: _readString(json, 'name'),
      textEntry: _readString(json, 'textEntry'),
      date: DateTime.parse(_readString(json, 'date')),
      image: imageData is String && imageData.isNotEmpty
          ? Uint8List.fromList(base64Decode(imageData))
          : Uint8List(0),
    );
  }
}

int _readId(Object? value) {
  if (value is int && value > 0) return value;
  throw const FormatException('Ungültige Gipfelbucheintrags-ID.');
}

String _readString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Ungültiger Wert "$key" im Gipfelbucheintrag.');
}
