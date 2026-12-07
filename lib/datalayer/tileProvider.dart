import 'dart:async';
import 'dart:math';

import 'package:be_on_top/domainlayer/bbox.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_map_tile_caching_plus/flutter_map_tile_caching_plus.dart';
import 'package:latlong2/latlong.dart';

/// Provides a persistent FMTC-backed tile layer and region downloader.
///
/// FMTCObjectBoxBackend must be initialized and [storeName] created before
/// this service is used. This app currently performs that setup in main.dart.
class TileProvider {
  TileProvider({
    this.storeName = defaultStoreName,
    this.urlTemplate = defaultUrlTemplate,
    this.userAgentPackageName = defaultUserAgentPackageName,
  }) : _store = FMTCStore(storeName),
       _provider = FMTCTileProvider(
         stores: {storeName: BrowseStoreStrategy.readUpdateCreate},
       );

  static const String defaultStoreName = 'BeOnTopTileCache';
  static const String defaultUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String defaultUserAgentPackageName = 'com.simplebit.be_on_top';

  final String storeName;
  final String urlTemplate;
  final String userAgentPackageName;
  final FMTCStore _store;
  final FMTCTileProvider _provider;
  final Object _downloadInstanceId = Object();

  /// Builds a map layer that reads and writes tiles through the persistent
  /// cache. Reuse this service rather than constructing it during every build.
  fm.TileLayer createLayer() => fm.TileLayer(
    urlTemplate: urlTemplate,
    userAgentPackageName: userAgentPackageName,
    tileProvider: _provider,
  );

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

  int lonToTileX(double lon, int z) =>
      ((lon + 180.0) / 360.0 * (1 << z)).floor();

  int latToTileY(double lat, int z) {
    final latRad = lat * pi / 180;
    return ((1 - log(tan(latRad) + 1 / cos(latRad)) / pi) / 2 * (1 << z))
        .floor();
  }

  List<({int z, int x, int y})> tilesForBBox(BBox b, int minZ, int maxZ) {
    final tiles = <({int z, int x, int y})>[];
    for (var z = minZ; z <= maxZ; z++) {
      final maxIdx = (1 << z) - 1;
      final x1 = lonToTileX(b.minLon, z).clamp(0, maxIdx);
      final x2 = lonToTileX(b.maxLon, z).clamp(0, maxIdx);
      final y1 = latToTileY(b.maxLat, z).clamp(0, maxIdx); // Norden = kleineres y
      final y2 = latToTileY(b.minLat, z).clamp(0, maxIdx);
      for (var x = x1; x <= x2; x++) {
        for (var y = y1; y <= y2; y++) {
          tiles.add((z: z, x: x, y: y));
        }
      }
    }
    return tiles;
  }

  /// Downloads the specified bounds at each zoom level and stores the tiles
  /// in the same cache used by [createLayer].
  ///
  /// The tile source must explicitly permit bulk/offline downloads. In
  /// particular, the public OpenStreetMap tile server does not permit bulk
  /// prefetching; configure [urlTemplate] to a suitable provider before
  /// calling this method.
  ///
  /// Listen to the returned stream for progress. Call [cancelDownload] to
  /// cancel the active download.
  Stream<DownloadProgress> downloadRegion({
    required double lat,
    required double lon,
    required int minZoom,
    required int maxZoom,
    int parallelThreads = 2,
    int? rateLimit = 1,
  }) {
    if (minZoom < 0 || maxZoom < minZoom || maxZoom > 30) {
      throw ArgumentError(
        'Zoom levels must satisfy 0 <= minZoom <= maxZoom <= 30.',
      );
    }
    if (parallelThreads < 1) {
      throw ArgumentError.value(parallelThreads, 'parallelThreads');
    }
    if (rateLimit != null && rateLimit < 1) {
      throw ArgumentError.value(rateLimit, 'rateLimit');
    }


    BBox bounds = bboxFromCenter(lat, lon, 1000);

    final region = RectangleRegion(bounds as fm.LatLngBounds).toDownloadable(
      minZoom: minZoom,
      maxZoom: maxZoom,
      options: createLayer(),
    );
    final download = _store.download.startForeground(
      region: region,
      parallelThreads: parallelThreads,
      rateLimit: rateLimit,
      skipExistingTiles: true,
      instanceId: _downloadInstanceId,
    );
    return download.downloadProgress;
  }

  /// Cancels the active FMTC foreground download.
  Future<void> cancelDownload() =>
      _store.download.cancel(instanceId: _downloadInstanceId);
}
