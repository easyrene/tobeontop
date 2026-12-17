import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Packt [data] als einzige Datei [fileName] in ein ZIP-Archiv (Deflate).
///
/// Ohne zusätzliche Pakete: die Kompression kommt aus `dart:io`, CRC32 und
/// die ZIP-Header sind hier selbst geschrieben. Das Ergebnis ist ein
/// gewöhnliches ZIP (kein ZIP64, also bis 4 GB je Datei), das jedes
/// Entpack-Programm und jede Server-Bibliothek lesen kann.
///
/// Bei großen Daten in einem Isolate aufrufen (`Isolate.run`), die
/// Kompression von mehreren MB blockiert sonst den UI-Thread.
Uint8List zipSingleFile(
    String fileName,
    List<int> data, {
      DateTime? modified,
      int level = 6,
    }) {
  final name = utf8.encode(fileName);
  final raw = data is Uint8List ? data : Uint8List.fromList(data);
  final compressed = ZLibCodec(level: level, raw: true).encode(raw);
  final crc = zipCrc32(raw);

  final when = modified ?? DateTime.now();
  final dosTime = (when.hour << 11) | (when.minute << 5) | (when.second ~/ 2);
  final year = when.year < 1980 ? 0 : (when.year > 2107 ? 127 : when.year - 1980);
  final dosDate = (year << 9) | (when.month << 5) | when.day;

  const flags = 0x0800; // Dateinamen sind UTF-8
  const methodDeflate = 8;

  const localHeaderSize = 30;
  const centralHeaderSize = 46;
  const endRecordSize = 22;
  final total =
      localHeaderSize +
          name.length +
          compressed.length +
          centralHeaderSize +
          name.length +
          endRecordSize;

  final w = _ByteWriter(total);

  // Local file header
  w
    ..u32(0x04034b50)
    ..u16(20) // benötigte Version
    ..u16(flags)
    ..u16(methodDeflate)
    ..u16(dosTime)
    ..u16(dosDate)
    ..u32(crc)
    ..u32(compressed.length)
    ..u32(raw.length)
    ..u16(name.length)
    ..u16(0) // Länge Extra-Feld
    ..bytes(name)
    ..bytes(compressed);

  // Central directory
  final centralStart = w.position;
  w
    ..u32(0x02014b50)
    ..u16(20) // erstellt mit Version
    ..u16(20) // benötigte Version
    ..u16(flags)
    ..u16(methodDeflate)
    ..u16(dosTime)
    ..u16(dosDate)
    ..u32(crc)
    ..u32(compressed.length)
    ..u32(raw.length)
    ..u16(name.length)
    ..u16(0) // Extra-Feld
    ..u16(0) // Kommentar
    ..u16(0) // Datenträger-Nr.
    ..u16(0) // interne Attribute
    ..u32(0) // externe Attribute
    ..u32(0) // Offset des Local file header
    ..bytes(name);
  final centralSize = w.position - centralStart;

  // End of central directory
  w
    ..u32(0x06054b50)
    ..u16(0) // diese Datenträger-Nr.
    ..u16(0) // Datenträger mit Central directory
    ..u16(1) // Einträge auf diesem Datenträger
    ..u16(1) // Einträge gesamt
    ..u32(centralSize)
    ..u32(centralStart)
    ..u16(0); // Kommentarlänge

  return w.result;
}

class _ByteWriter {
  _ByteWriter(int size) : _out = Uint8List(size) {
    _view = ByteData.sublistView(_out);
  }

  final Uint8List _out;
  late final ByteData _view;
  int position = 0;

  Uint8List get result => _out;

  void u16(int value) {
    _view.setUint16(position, value, Endian.little);
    position += 2;
  }

  void u32(int value) {
    _view.setUint32(position, value, Endian.little);
    position += 4;
  }

  void bytes(List<int> value) {
    _out.setRange(position, position + value.length, value);
    position += value.length;
  }
}

final Uint32List _crcTable = _buildCrcTable();

Uint32List _buildCrcTable() {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}

/// CRC32 (wie in ZIP und PNG verwendet).
int zipCrc32(List<int> bytes) {
  var c = 0xFFFFFFFF;
  for (final b in bytes) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}
