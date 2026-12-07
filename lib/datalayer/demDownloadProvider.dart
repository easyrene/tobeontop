import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/businesslayer/configurationService.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'demProvider.dart';

/// 1°x1°-Kachel, benannt nach ihrer Südwestecke.
class DemTile {
  const DemTile(this.lat, this.lon);
  final int lat;
  final int lon;

  String get name => demTileName(lat, lon);
  String get fileName => '$name.hgt';

  @override
  bool operator ==(Object other) =>
      other is DemTile && other.lat == lat && other.lon == lon;
  @override
  int get hashCode => Object.hash(lat, lon);
}

class _TileNotFound implements Exception {
  const _TileNotFound();
}

class _Cancelled implements Exception {
  const _Cancelled();
}

/// Lädt Höhenkacheln (SRTM-HGT, gzip) herunter und legt sie dort ab, wo DemProvider sie liest.
class DemDownloadProvider extends ChangeNotifier {
  DemDownloadProvider({required this.dir, this.dem, this.urlFor});

  final Directory dir;
  final DemProvider? dem;

  final Uri Function(DemTile tile)? urlFor;

  static const String _baseUrl =
      'https://s3.amazonaws.com/elevation-tiles-prod/skadi';
  static const int _size3601 = 3601 * 3601 * 2;
  static const int _size1201 = 1201 * 1201 * 2;

  bool _running = false;
  bool _cancelled = false;
  HttpClient? _client;
  int _done = 0;
  int _total = 0;
  double _currentFraction = 0;
  DemTile? _current;
  String? _error;
  final Set<DemTile> _unavailable = {};
  double? _ensureLat, _ensureLon;
  bool get running => _running;
  int get doneTiles => _done;
  int get totalTiles => _total;
  DemTile? get currentTile => _current;
  String? get lastError => _error;
  double get progress =>
      _total == 0 ? 0 : ((_done + _currentFraction) / _total).clamp(0.0, 1.0);
  DateTime? _retryAfter;

  void resetEnsure() {
    _ensureLat = null;
    _ensureLon = null;
  }

  /// Standardordner: auf Android das app-eigene externe Verzeichnis (…/files/dem).
  static Future<Directory> defaultDirectory() async {
    final base =
        (Platform.isAndroid ? await getExternalStorageDirectory() : null) ??
        await getApplicationSupportDirectory();
    final d = Directory('${base.path}/dem');
    await d.create(recursive: true);
    return d;
  }

  // ---- Gebiet wählen ------------------------------------------------------

  /// Alle Kacheln, die den Kreis (Bounding Box) um die Position berühren.
  static List<DemTile> tilesAround(double lat, double lon, double radiusKm) {
    final dLat = radiusKm / 111.32;
    final dLon = radiusKm / (111.32 * math.cos(lat * math.pi / 180));
    return tilesForBounds(
      south: lat - dLat,
      west: lon - dLon,
      north: lat + dLat,
      east: lon + dLon,
    );
  }

  static List<DemTile> tilesForBounds({
    required double south,
    required double west,
    required double north,
    required double east,
  }) {
    final tiles = <DemTile>[];
    for (var la = south.floor(); la <= north.floor(); la++) {
      if (la < -60 || la >= 60) continue; // SRTM reicht nur bis 60° Breite
      for (var lo = west.floor(); lo <= east.floor(); lo++) {
        tiles.add(DemTile(la, lo));
      }
    }
    return tiles;
  }

  // ---- Bestand ------------------------------------------------------------

  File _file(DemTile t) => File('${dir.path}/${t.fileName}');

  bool isInstalled(DemTile t) {
    final f = _file(t);
    if (!f.existsSync()) return false;
    final len = f.lengthSync();
    return len == _size3601 || len == _size1201;
  }

  bool isUnavailable(DemTile t) => _unavailable.contains(t);

  List<DemTile> installedTiles() {
    final re = RegExp(r'^([NS])(\d{2})([EW])(\d{3})\.hgt$');
    final out = <DemTile>[];
    for (final e in dir.listSync()) {
      final m = re.firstMatch(e.uri.pathSegments.last);
      if (m == null) continue;
      out.add(
        DemTile(
          int.parse(m[2]!) * (m[1] == 'S' ? -1 : 1),
          int.parse(m[4]!) * (m[3] == 'W' ? -1 : 1),
        ),
      );
    }
    return out;
  }

  Future<void> delete(DemTile t) async {
    dem?.evict(t.lat, t.lon);
    final f = _file(t);
    if (await f.exists()) await f.delete();
    notifyListeners();
  }

  // ---- Download -----------------------------------------------------------

  /// Lädt fehlende Kacheln um eine Position, z. B. beim ersten GPS-Fix. Prüft erst wieder,
  /// wenn du dich mehr als den halben Radius entfernt hast.
  Future<void> ensureAround(
    double lat,
    double lon, {
    double radiusKm = 10,
    bool allowMobileData = false,
  }) async {
    if (_running) {
      return;
    }
    final retry = _retryAfter;
    if (retry != null && DateTime.now().isBefore(retry)) return;

    final la = _ensureLat, lo = _ensureLon;
    if (la != null &&
        lo != null &&
        _distanceKm(lat, lon, la, lo) < radiusKm / 2)
      return;

    _ensureLat = lat;
    _ensureLon = lon;
    _error = null;
    await download(tilesAround(lat, lon, radiusKm));

    if (_error != null) {
      _ensureLat = null;
      _ensureLon = null;
      _retryAfter = DateTime.now().add(const Duration(minutes: 2));
    }
  }

  /// Lädt nacheinander alle Kacheln, die noch fehlen. Fehler einer Kachel stoppen die
  /// anderen nicht, der erste Fehler steht in [lastError].
  Future<void> download(Iterable<DemTile> tiles) async {
    if (_running) return;
    final todo = tiles
        .where((t) => !isInstalled(t) && !_unavailable.contains(t))
        .toList();
    if (todo.isEmpty) return;

    if (BasicConverter.convertIntToDemType(
              ConfigurationService().config!.demType,
            ) !=
            DemDownloadType.always &&
        !await _onUnmeteredNetwork()) {
      _error = 'Kein WLAN: Download nicht gestartet (mobile Daten erlauben?)';
      notifyListeners();
      return;
    }

    _running = true;
    _cancelled = false;
    _error = null;
    _done = 0;
    _total = todo.length;
    _currentFraction = 0;
    _client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15);
    notifyListeners();

    try {
      for (final tile in todo) {
        if (_cancelled) break;
        _current = tile;
        _currentFraction = 0;
        notifyListeners();
        try {
          await _fetchTile(tile);
        } catch (e) {
          if (_cancelled) break;
          _error ??= '${tile.name}: $e';
        }
        if (_cancelled) break;
        _done++;
        _currentFraction = 0;
        dem?.forgetMissing(); // neue Kachel sofort nutzbar machen
        notifyListeners();
      }
    } finally {
      _client?.close(force: true);
      _client = null;
      _running = false;
      _current = null;
      _currentFraction = 0;
      notifyListeners();
    }
  }

  void cancel() {
    if (!_running) return;
    _cancelled = true;
    _client?.close(force: true); // bricht auch einen laufenden Transfer ab
  }

  Future<void> _fetchTile(DemTile tile) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await _fetchOnce(tile);
        return;
      } on _TileNotFound {
        _unavailable.add(
          tile,
        ); // z. B. Meer: gibt es nicht, nicht erneut versuchen
        return;
      } catch (e) {
        if (_cancelled || attempt >= 3) rethrow;
        await Future<void>.delayed(Duration(seconds: 2 * attempt));
      }
    }
  }

  Future<void> _fetchOnce(DemTile tile) async {
    final uri =
        urlFor?.call(tile) ??
        Uri.parse('$_baseUrl/${tile.name.substring(0, 3)}/${tile.name}.hgt.gz');
    final gz = File('${dir.path}/${tile.name}.hgt.gz.part');
    final raw = File('${dir.path}/${tile.name}.hgt.part');

    try {
      final req = await _client!.getUrl(uri);
      final res = await req.close();
      // S3 antwortet für nicht vorhandene Objekte je nach Rechten mit 403 oder 404
      if (res.statusCode == 404 || res.statusCode == 403) {
        await res.drain<void>();
        throw const _TileNotFound();
      }
      if (res.statusCode != 200) {
        await res.drain<void>();
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }

      final total = res.contentLength; // -1, wenn unbekannt
      var received = 0;
      final watch = Stopwatch()..start();
      final sink = gz.openWrite();
      try {
        await for (final chunk in res) {
          if (_cancelled) throw const _Cancelled();
          sink.add(chunk);
          received += chunk.length;
          if (total > 0 && watch.elapsedMilliseconds > 100) {
            watch.reset();
            _currentFraction = 0.8 * received / total; // Rest: Entpacken
            notifyListeners();
          }
        }
      } finally {
        await sink.close();
      }

      // Entpacken im Stream (kein Laden der 26 MB in den Speicher)
      if (await _isGzip(gz)) {
        await gz.openRead().transform(gzip.decoder).pipe(raw.openWrite());
      } else {
        await gz.rename(raw.path); // Server hat schon entpackt geliefert
      }

      final len = await raw.length();
      if (len != _size3601 && len != _size1201) {
        throw FormatException('Unerwartete Dateigröße: $len Byte');
      }
      await raw.rename(
        _file(tile).path,
      ); // atomar: nie eine halbe Kachel im Zielordner
    } finally {
      for (final f in [gz, raw]) {
        try {
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<bool> _isGzip(File f) async {
    final raf = await f.open();
    try {
      final b = await raf.read(2);
      return b.length == 2 && b[0] == 0x1f && b[1] == 0x8b;
    } finally {
      await raf.close();
    }
  }

  Future<bool> _onUnmeteredNetwork() async {
    final r = await Connectivity().checkConnectivity();
    return r.contains(ConnectivityResult.wifi) ||
        r.contains(ConnectivityResult.ethernet);
  }

  static double _distanceKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    final dLat = (lat1 - lat2) * 111.32;
    final dLon = (lon1 - lon2) * 111.32 * math.cos(lat1 * math.pi / 180);
    return math.sqrt(dLat * dLat + dLon * dLon);
  }
}
