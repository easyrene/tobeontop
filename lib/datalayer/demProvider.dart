import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Höhenmodell aus SRTM-.hgt-Kacheln: 1°x1°, Int16 big-endian, Zeile 0 = Nordrand,
/// Spalte 0 = Westrand, -32768 = keine Daten. Dateiname = Südwestecke, z. B. N47E011.hgt.

String demTileName(int latI, int lonI) =>
    '${latI >= 0 ? 'N' : 'S'}${latI.abs().toString().padLeft(2, '0')}'
        '${lonI >= 0 ? 'E' : 'W'}${lonI.abs().toString().padLeft(3, '0')}';

class DemProvider {
  DemProvider();

  static const int _void = -32768;

  /// Höchstens so viele Kacheln sind gleichzeitig geöffnet (Datei-Handles).
  static const int _maxOpenTiles = 4;

  String? dir;

  /// Geöffnete Kacheln in Zugriffsreihenfolge (älteste zuerst).
  final LinkedHashMap<String, _Tile> _open = LinkedHashMap<String, _Tile>();

  /// Kacheln, die nicht gefunden wurden. Werden nicht erneut gesucht, bis
  /// [forgetMissing] aufgerufen wird.
  final Set<String> _missing = <String>{};
  int _revision = 0;
  int get revision => _revision;

  void init(String dir) {
    this.dir = dir;
  }

  void forgetMissing() {
    _missing.clear();
    _revision++;
  }

  /// Vor dem Löschen einer Kachel aufrufen, gibt das Datei-Handle frei.
  void evict(int latI, int lonI) {
    final name = '${demTileName(latI, lonI)}.hgt';
    _open.remove(name)?.close();
    _missing.remove(name);
    _revision++;
  }

  /// Bilinear interpolierte Höhe in Metern, null ohne Daten.
  double? elevation(double lat, double lon) {
    final latI = lat.floor();
    final lonI = lon.floor();
    final tile = _tile(latI, lonI);
    if (tile == null) return null;
    return _interpolate(tile, lat, lon, latI, lonI);
  }

  /// Debug-Replays können lokal vorhandene Kacheln lesen, ohne den Cache der
  /// Aufzeichnung zu verändern (insbesondere keine fehlenden Kacheln merken).
  double? elevationUncached(double lat, double lon) {
    final base = dir;
    if (base == null) return null;
    final latI = lat.floor();
    final lonI = lon.floor();
    final tile = _openTile(File('$base/${demTileName(latI, lonI)}.hgt'));
    if (tile == null) return null;
    try {
      return _interpolate(tile, lat, lon, latI, lonI);
    } finally {
      tile.close();
    }
  }

  double? _interpolate(_Tile tile, double lat, double lon, int latI, int lonI) {
    final steps = tile.n - 1;
    final row = (latI + 1 - lat) * steps; // 0 = Nordrand
    final col = (lon - lonI) * steps;
    final r0 = row.floor().clamp(0, steps - 1);
    final c0 = col.floor().clamp(0, steps - 1);
    final fr = (row - r0).clamp(0.0, 1.0);
    final fc = (col - c0).clamp(0.0, 1.0);

    final top = tile.pair(r0, c0);
    final bottom = tile.pair(r0 + 1, c0);
    if (top == null || bottom == null) return null;
    if (top.$1 == _void ||
        top.$2 == _void ||
        bottom.$1 == _void ||
        bottom.$2 == _void) {
      return null;
    }
    final a = top.$1 * (1 - fc) + top.$2 * fc;
    final b = bottom.$1 * (1 - fc) + bottom.$2 * fc;
    return a * (1 - fr) + b * fr;
  }

  _Tile? _tile(int latI, int lonI) {
    final base = dir;
    if (base == null) return null;

    final name = '${demTileName(latI, lonI)}.hgt';

    // Zugriffsreihenfolge aktualisieren (aus- und wieder einfügen).
    final cached = _open.remove(name);
    if (cached != null) {
      _open[name] = cached;
      return cached;
    }
    if (_missing.contains(name)) return null;

    final tile = _openTile(File('$base/$name'));
    if (tile == null) {
      _missing.add(name);
      return null;
    }

    // Die am längsten nicht benutzte Kachel schließen.
    if (_open.length >= _maxOpenTiles) {
      _open.remove(_open.keys.first)!.close();
    }
    _open[name] = tile;
    return tile;
  }

  _Tile? _openTile(File file) {
    if (!file.existsSync()) return null;
    final len = file.lengthSync();
    final n = math.sqrt(len / 2).round(); // 3601 oder 1201
    if (n < 2 || n * n * 2 != len) return null;
    return _Tile(file.openSync(), n);
  }

  void close() {
    for (final t in _open.values) {
      t.close();
    }
    _open.clear();
    _missing.clear();
  }
}

class _Tile {
  _Tile(this._file, this.n) : _rowBytes = n * 2;

  /// So viele Zeilen werden zwischengespeichert (je ~7 KB bei 3601 Spalten).
  /// Beim Gehen wechselt die Zeile nur etwa alle 30 m, die meisten Abfragen
  /// treffen also den Cache und lesen nichts von der Platte.
  static const int _maxCachedRows = 8;

  final RandomAccessFile _file;
  final int n;
  final int _rowBytes;
  final LinkedHashMap<int, ByteData> _rows = LinkedHashMap<int, ByteData>();

  /// Zwei benachbarte Zellen einer Zeile (col, col+1).
  (int, int)? pair(int row, int col) {
    final data = _row(row);
    if (data == null) return null;
    final offset = col * 2;
    return (
    data.getInt16(offset, Endian.big),
    data.getInt16(offset + 2, Endian.big),
    );
  }

  ByteData? _row(int row) {
    final cached = _rows.remove(row);
    if (cached != null) {
      _rows[row] = cached; // als zuletzt benutzt markieren
      return cached;
    }

    final buffer = Uint8List(_rowBytes);
    _file.setPositionSync(row * _rowBytes);
    var read = 0;
    while (read < _rowBytes) {
      final r = _file.readIntoSync(buffer, read, _rowBytes);
      if (r <= 0) return null;
      read += r;
    }

    if (_rows.length >= _maxCachedRows) _rows.remove(_rows.keys.first);
    final data = ByteData.sublistView(buffer);
    _rows[row] = data;
    return data;
  }

  void close() {
    _file.closeSync();
    _rows.clear();
  }
}