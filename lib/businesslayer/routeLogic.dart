import 'dart:convert';
import 'dart:io';

import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:gpx/gpx.dart';
import 'package:http/http.dart' as http;

typedef RouteUrlFetcher = Future<http.Response> Function(Uri uri);
typedef RouteClipboardReader = Future<String?> Function();

class RouteLogic {
  /// For debugger-only inspection of raw GPS input. Keep false for normal exports.
  static bool debugExportRawGps = false;

  RouteLogic({
    RouteUrlFetcher? urlFetcher,
    RouteClipboardReader? clipboardReader,
  }) : _urlFetcher = urlFetcher ?? http.get,
       _clipboardReader = clipboardReader ?? _readClipboard;

  final RouteUrlFetcher _urlFetcher;
  final RouteClipboardReader _clipboardReader;

  Future<RouteResult?> importRoute() async {
    final file = await FilePicker.pickFile(
      dialogTitle: 'GPX-Route importieren',
      type: FileType.custom,
      allowedExtensions: const ['gpx'],
    );
    if (file == null) return null;

    final contents = utf8.decode(await file.readAsBytes());
    final fallbackName = file.name.replaceFirst(
      RegExp(r'\.gpx$', caseSensitive: false),
      '',
    );
    return parseGpx(contents, fallbackName: fallbackName);
  }

  Future<RouteResult> importRouteFromClipboard() async {
    final clipboardUrl = (await _clipboardReader())?.trim();
    if (clipboardUrl == null || clipboardUrl.isEmpty) {
      throw const FormatException(
        'Die Zwischenablage enthält keine Internetadresse.',
      );
    }

    final uri = Uri.tryParse(clipboardUrl);
    if (uri == null ||
        !uri.hasAuthority ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException(
        'Die Zwischenablage enthält keine gültige HTTP- oder HTTPS-Adresse.',
      );
    }

    final response = await _urlFetcher(
      uri,
    ).timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw HttpException(
        'Der Server hat die GPX-Datei mit HTTP ${response.statusCode} nicht bereitgestellt.',
        uri: uri,
      );
    }

    final fileName = uri.pathSegments.isEmpty
        ? uri.host
        : uri.pathSegments.last.replaceFirst(
            RegExp(r'\.gpx$', caseSensitive: false),
            '',
          );
    return parseGpx(response.body, fallbackName: fileName);
  }

  static Future<String?> _readClipboard() async {
    return (await Clipboard.getData(Clipboard.kTextPlain))?.text;
  }

  RouteResult parseGpx(
    String contents, {
    String fallbackName = 'Importierte Route',
  }) {
    late final Gpx gpx;
    try {
      gpx = GpxReader().fromString(contents);
    } on FormatException catch (error) {
      throw FormatException('Ungültige GPX-Datei: ${error.message}');
    } on StateError {
      throw const FormatException('Die Datei enthält keine gültige GPX-Datei.');
    }

    final trackSegments = gpx.trks
        .expand((track) => track.trksegs)
        .map((segment) => segment.trkpts)
        .where((segment) => segment.isNotEmpty)
        .toList();
    final routeSegments = gpx.rtes
        .map((route) => route.rtepts)
        .where((segment) => segment.isNotEmpty)
        .toList();
    final importedSegments = trackSegments.isNotEmpty
        ? trackSegments
        : routeSegments;
    final importedPoints = importedSegments.expand((segment) => segment);
    if (importedPoints.isEmpty) {
      throw const FormatException(
        'Die GPX-Datei enthält keine Track- oder Routenpunkte.',
      );
    }

    DateTime? firstPointDate;
    for (final point in importedPoints) {
      if (point.time != null) {
        firstPointDate = point.time;
        break;
      }
    }
    final routeDate = gpx.metadata?.time ?? firstPointDate ?? DateTime.now();
    final route = RouteResult()
      ..name = _routeName(gpx, fallbackName)
      ..date = routeDate;

    for (
      var segmentIndex = 0;
      segmentIndex < importedSegments.length;
      segmentIndex++
    ) {
      final segment = importedSegments[segmentIndex];
      for (var pointIndex = 0; pointIndex < segment.length; pointIndex++) {
        final point = segment[pointIndex];
        final latitude = point.lat;
        final longitude = point.lon;
        if (latitude == null ||
            longitude == null ||
            latitude < -90 ||
            latitude > 90 ||
            longitude < -180 ||
            longitude > 180) {
          throw const FormatException(
            'Die GPX-Datei enthält ungültige Koordinaten.',
          );
        }

        final altitude = point.ele ?? 0;
        route.routePoints.add(
          RoutePoint(
            latitude,
            longitude,
            altitude,
            0,
            0,
            0,
            point.time ?? routeDate,
            latitude,
            longitude,
            altitude,
            0,
            0,
            startsNewTrackSegment: pointIndex == 0,
          ),
        );
      }
    }
    return route;
  }

  RouteResult parseGpxBytes(
    List<int> contents, {
    String fallbackName = 'Importierte Route',
  }) {
    return parseGpx(utf8.decode(contents), fallbackName: fallbackName);
  }

  String createGpx(RouteResult route) {
    final buffer = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
        '<gpx version="1.1" creator="Be on top" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">',
      )
      ..writeln('  <trk>')
      ..writeln(
        '    <name>${_escapeXml(route.name.isEmpty ? 'Route' : route.name)}</name>',
      );

    DateTime? previousTime;
    var segmentOpen = false;
    for (final point in route.routePoints) {
      if (segmentOpen &&
          (point.startsNewTrackSegment ||
              (previousTime != null &&
                  point.time.difference(previousTime) >
                      const Duration(seconds: 10)))) {
        buffer.writeln('    </trkseg>');
        segmentOpen = false;
      }
      if (!segmentOpen) {
        buffer.writeln('    <trkseg>');
        segmentOpen = true;
      }
      final latitude = debugExportRawGps ? point.origLatitude : point.latitude;
      final longitude = debugExportRawGps
          ? point.origLongitude
          : point.longitude;
      final altitude = debugExportRawGps ? point.origAltitude : point.altitude;
      buffer
        ..writeln('      <trkpt lat="$latitude" lon="$longitude">')
        ..writeln('        <ele>$altitude</ele>')
        ..writeln(
          '        <time>${point.time.toUtc().toIso8601String()}</time>',
        )
        ..writeln('      </trkpt>');
      previousTime = point.time;
    }
    if (segmentOpen) {
      buffer.writeln('    </trkseg>');
    }

    buffer
      ..writeln('  </trk>')
      ..writeln('</gpx>');
    return buffer.toString();
  }

  String safeFileName(String value) {
    final safeName = value.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_').trim();
    return safeName.isEmpty ? 'route' : safeName;
  }

  String _routeName(Gpx gpx, String fallbackName) {
    final name = gpx.trks
        .map((track) => track.name)
        .followedBy(gpx.rtes.map((route) => route.name))
        .followedBy([gpx.metadata?.name])
        .whereType<String>()
        .map((value) => value.trim())
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    if (name.isNotEmpty) return name;

    final fallback = fallbackName.trim();
    return fallback.isEmpty ? 'Importierte Route' : fallback;
  }

  String _escapeXml(String value) {
    return value
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
