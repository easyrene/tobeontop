import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'zipWriter.dart' show zipCrc32;

/// Eine entpackte Datei aus einem ZIP-Archiv.
class ZipEntryData {
  const ZipEntryData(this.name, this.data);

  final String name;
  final Uint8List data;
}

/// Obergrenze für die Summe aller entpackten Dateien. Schützt vor "ZIP-Bomben",
/// kleinen Archiven, die zu riesigen Datenmengen entpacken.
const int kZipMaxUncompressedBytes = 256 * 1024 * 1024;

/// Gegenstück zu `zipSingleFile`: Gibt den Inhalt einer Datei aus dem ZIP
/// zurück. Mit [fileName] wird genau diese Datei gesucht, sonst die erste.
///
/// Wirft eine [FormatException], wenn das Archiv beschädigt ist, die Datei
/// fehlt oder die Prüfsumme nicht stimmt.
Uint8List unzipSingleFile(
    List<int> zipBytes, {
      String? fileName,
      int maxUncompressedBytes = kZipMaxUncompressedBytes,
    }) {
  final entries = unzip(zipBytes, maxUncompressedBytes: maxUncompressedBytes);
  if (entries.isEmpty) {
    throw const FormatException('Das ZIP enthält keine Dateien.');
  }
  if (fileName == null) return entries.first.data;

  for (final entry in entries) {
    if (entry.name == fileName) return entry.data;
  }
  throw FormatException('Die Datei "$fileName" fehlt im ZIP.');
}

/// Entpackt alle Dateien (Ordner-Einträge werden übersprungen) in den Speicher.
///
/// Unterstützt werden gespeicherte und mit Deflate komprimierte Einträge, wie
/// sie `zipSingleFile` und alle gängigen Programme erzeugen, auch mit
/// "Data Descriptor" und Archiv-Kommentar. Nicht unterstützt: Verschlüsselung
/// und ZIP64 (Archive über 4 GB).
///
/// Gelesen wird über das Central Directory am Ende der Datei, so wie es auch
/// Entpack-Programme tun. Dateinamen werden nur zurückgegeben, nie als Pfad
/// benutzt. Wer entpackte Dateien auf die Platte schreibt, muss Namen mit `..`
/// oder absolutem Pfad selbst abfangen.
List<ZipEntryData> unzip(
    List<int> zipBytes, {
      int maxUncompressedBytes = kZipMaxUncompressedBytes,
    }) {
  final bytes = zipBytes is Uint8List ? zipBytes : Uint8List.fromList(zipBytes);
  final view = ByteData.sublistView(bytes);

  final end = _findEndRecord(view, bytes.length);
  final entryCount = view.getUint16(end + 10, Endian.little);
  final centralOffset = view.getUint32(end + 16, Endian.little);
  if (entryCount == 0xFFFF || centralOffset == 0xFFFFFFFF) {
    throw const FormatException('ZIP64 wird nicht unterstützt.');
  }

  final entries = <ZipEntryData>[];
  var total = 0;
  var pos = centralOffset;

  for (var i = 0; i < entryCount; i++) {
    _require(
      pos + 46 <= bytes.length &&
          view.getUint32(pos, Endian.little) == 0x02014b50,
      'Beschädigtes ZIP (Central Directory).',
    );
    final flags = view.getUint16(pos + 8, Endian.little);
    final method = view.getUint16(pos + 10, Endian.little);
    final crc = view.getUint32(pos + 16, Endian.little);
    final compressedSize = view.getUint32(pos + 20, Endian.little);
    final size = view.getUint32(pos + 24, Endian.little);
    final nameLength = view.getUint16(pos + 28, Endian.little);
    final extraLength = view.getUint16(pos + 30, Endian.little);
    final commentLength = view.getUint16(pos + 32, Endian.little);
    final localOffset = view.getUint32(pos + 42, Endian.little);

    _require(
      pos + 46 + nameLength <= bytes.length,
      'Beschädigtes ZIP (Dateiname).',
    );
    final nameBytes = Uint8List.sublistView(
      bytes,
      pos + 46,
      pos + 46 + nameLength,
    );
    pos += 46 + nameLength + extraLength + commentLength;

    // Bit 11: Dateiname ist UTF-8, sonst (klassisch) ein 8-Bit-Zeichensatz.
    final name = (flags & 0x0800) != 0
        ? utf8.decode(nameBytes, allowMalformed: true)
        : latin1.decode(nameBytes);
    if (name.endsWith('/')) continue; // Ordner

    if ((flags & 0x0001) != 0) {
      throw FormatException('Verschlüsselte Datei im ZIP: $name');
    }
    if (compressedSize == 0xFFFFFFFF ||
        size == 0xFFFFFFFF ||
        localOffset == 0xFFFFFFFF) {
      throw const FormatException('ZIP64 wird nicht unterstützt.');
    }

    total += size;
    if (total > maxUncompressedBytes) {
      throw const FormatException('Die entpackten Daten sind zu groß.');
    }

    // Den Anfang der Daten gibt der Local file header an. Dessen Namens- und
    // Extra-Länge können von denen im Central Directory abweichen.
    _require(
      localOffset + 30 <= bytes.length &&
          view.getUint32(localOffset, Endian.little) == 0x04034b50,
      'Beschädigtes ZIP (Local file header).',
    );
    final localNameLength = view.getUint16(localOffset + 26, Endian.little);
    final localExtraLength = view.getUint16(localOffset + 28, Endian.little);
    final start = localOffset + 30 + localNameLength + localExtraLength;
    _require(
      start + compressedSize <= bytes.length,
      'Beschädigtes ZIP (Daten abgeschnitten).',
    );
    final compressed = Uint8List.sublistView(
      bytes,
      start,
      start + compressedSize,
    );

    final Uint8List data;
    switch (method) {
      case 0: // gespeichert
        data = Uint8List.fromList(compressed);
      case 8: // Deflate
        data = _inflate(compressed, size, name);
      default:
        throw FormatException('Nicht unterstützte Kompression ($method): $name');
    }

    _require(
      data.length == size && zipCrc32(data) == crc,
      'Prüfsumme stimmt nicht, die Datei ist beschädigt: $name',
    );
    entries.add(ZipEntryData(name, data));
  }
  return entries;
}

/// Sucht den "End of central directory"-Eintrag, rückwärts vom Dateiende
/// (er kann hinter sich noch einen Kommentar von bis zu 64 KB haben).
int _findEndRecord(ByteData view, int length) {
  if (length < 22) {
    throw const FormatException('Keine ZIP-Datei (zu kurz).');
  }
  final lowest = length - 22 - 0xFFFF < 0 ? 0 : length - 22 - 0xFFFF;
  for (var pos = length - 22; pos >= lowest; pos--) {
    if (view.getUint32(pos, Endian.little) == 0x06054b50) {
      final commentLength = view.getUint16(pos + 20, Endian.little);
      if (pos + 22 + commentLength <= length) return pos;
    }
  }
  throw const FormatException('Keine ZIP-Datei (Ende-Eintrag fehlt).');
}

/// Entpackt Deflate-Daten stückweise und bricht ab, sobald mehr herauskommt,
/// als das ZIP angibt. So füllt auch ein manipuliertes Archiv den Speicher
/// nicht.
Uint8List _inflate(Uint8List compressed, int expectedSize, String name) {
  final sink = _LimitedSink(expectedSize);
  final conversion = ZLibDecoder(raw: true).startChunkedConversion(sink);
  try {
    conversion.add(compressed);
    conversion.close();
  } on FormatException {
    rethrow;
  } catch (_) {
    throw FormatException('Beschädigte komprimierte Daten: $name');
  }
  return sink.takeBytes();
}

class _LimitedSink implements Sink<List<int>> {
  _LimitedSink(this.limit);

  final int limit;
  final BytesBuilder _builder = BytesBuilder();
  int _length = 0;

  @override
  void add(List<int> chunk) {
    _length += chunk.length;
    if (_length > limit) {
      throw const FormatException(
        'Die entpackten Daten sind größer als im ZIP angegeben.',
      );
    }
    _builder.add(chunk);
  }

  @override
  void close() {}

  Uint8List takeBytes() => _builder.takeBytes();
}

void _require(bool condition, String message) {
  if (!condition) throw FormatException(message);
}
