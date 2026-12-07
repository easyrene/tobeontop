import 'dart:io';
import 'dart:typed_data';

/// Höhenmodell aus SRTM-.hgt-Kacheln: 1°x1°, Int16 big-endian, Zeile 0 = Nordrand,
/// Spalte 0 = Westrand, -32768 = keine Daten. Dateiname = Südwestecke, z. B. N47E011.hgt.

String demTileName(int latI, int lonI) => '${latI >= 0 ? 'N' : 'S'}${latI.abs().toString().padLeft(2, '0')}'
    '${lonI >= 0 ? 'E' : 'W'}${lonI.abs().toString().padLeft(3, '0')}';

class DemProvider {
  DemProvider();

  String? dir;
  final Map<String, _Tile?> _tiles = {}; // null = Kachel fehlt, nicht erneut suchen
  /// Kachelname nach der Südwestecke, z. B. N47E011.

  void init(String dir) {
    this.dir = dir;
  }

  void forgetMissing() => _tiles.removeWhere((_, t) => t == null);

  /// Vor dem Löschen einer Kachel aufrufen, gibt das Datei-Handle frei.
  void evict(int latI, int lonI) => _tiles.remove('${demTileName(latI, lonI)}.hgt')?.file.closeSync();

  /// Bilinear interpolierte Höhe in Metern, null ohne Daten.
  double? elevation(double lat, double lon) {
    final latI = lat.floor();
    final lonI = lon.floor();
    final tile = _tile(latI, lonI);
    if (tile == null) return null;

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
    if (top.$1 == _void || top.$2 == _void || bottom.$1 == _void || bottom.$2 == _void) {
      return null;
    }
    final a = top.$1 * (1 - fc) + top.$2 * fc;
    final b = bottom.$1 * (1 - fc) + bottom.$2 * fc;
    return a * (1 - fr) + b * fr;
  }

  _Tile? _tile(int latI, int lonI) {
    final name = '${latI >= 0 ? 'N' : 'S'}${latI.abs().toString().padLeft(2, '0')}'
        '${lonI >= 0 ? 'E' : 'W'}${lonI.abs().toString().padLeft(3, '0')}.hgt';
    final f = File('${dir}/$name');
    return _tiles.putIfAbsent(name, () => _open(File('${dir}/$name')));
  }

  _Tile? _open(File file) {
    if (!file.existsSync()) return null;
    final len = file.lengthSync();
    final n = _isqrt(len ~/ 2); // 3601 oder 1201
    if (n < 2 || n * n * 2 != len) return null;
    return _Tile(file.openSync(), n);
  }

  static int _isqrt(int v) {
    var r = 0;
    while ((r + 1) * (r + 1) <= v) {
      r++;
    }
    return r;
  }

  void close() {
    for (final t in _tiles.values) {
      t?.file.closeSync();
    }
    _tiles.clear();
  }

  static const int _void = -32768;
}

class _Tile {
  _Tile(this.file, this.n);

  final RandomAccessFile file;
  final int n;
  final Uint8List _buf = Uint8List(4);

  /// Zwei benachbarte Zellen einer Zeile (col, col+1).
  (int, int)? pair(int row, int col) {
    file.setPositionSync((row * n + col) * 2);
    if (file.readIntoSync(_buf, 0, 4) < 4) return null;
    final bd = ByteData.sublistView(_buf);
    return (bd.getInt16(0, Endian.big), bd.getInt16(2, Endian.big));
  }
}