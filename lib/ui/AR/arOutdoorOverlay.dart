import 'dart:math' as math;

import 'package:be_on_top/businesslayer/routingProvider.dart';
import 'package:be_on_top/businesslayer/view3dDataProvider.dart';
import 'package:be_on_top/state/ar/arstate.dart';
import 'package:be_on_top/state/view3dbloc.dart';
import 'package:be_on_top/ui/AR/arProjection.dart';
import 'package:material_ui/material_ui.dart';

enum ArLayer {
  routes('Routenverläufe'),
  start('Startpunkte'),
  finish('Ziele'),
  sections('Teilstrecken'),
  peaks('Berggipfel'),
  climbing('Kletterrouten'),
  viaFerrata('Klettersteige'),
  distances('Entfernungen');

  const ArLayer(this.label);
  final String label;
}

bool showsClimbingDetails(View3dActivity activity) => switch (activity) {
  View3dActivity.hiking || View3dActivity.climbing ||
  View3dActivity.viaFerrata => true,
  _ => false,
};

String formatArDistance(double meters) => meters < 1000
    ? '${meters.round()} m'
    : '${(meters / 1000).toStringAsFixed(1)} km';

typedef TerrainHeight = double? Function(double latitude, double longitude);

class ArOutdoorData {
  ArOutdoorData(View3dState state, TerrainHeight terrain)
    : _routes = [
        for (final route in state.routes)
          _ArRoute(
            name: route.name,
            difficulty: route.difficulty,
            sections: route.sections.isNotEmpty
                ? route.sections
                : [OutdoorRouteSection(points: route.points)],
            layer: route.isClimbing || state.activity == View3dActivity.climbing
                ? ArLayer.climbing
                : ArLayer.routes,
            hasStart: route.hasStart,
            hasEnd: route.hasEnd,
            terrain: terrain,
          ),
        for (final route in state.viaFerratas) _ferrata(route, terrain),
      ],
      _peaks = [
        if (state.activity != View3dActivity.running)
          for (final peak in state.peaks)
            (
              name: peak.name,
              point: OutdoorRoutePoint(
                latitude: peak.latitude,
                longitude: peak.longitude,
                elevationMeters: peak.elevationMeters ?? terrain(peak.latitude, peak.longitude),
              ),
            ),
      ];

  final List<_ArRoute> _routes;
  final List<({String name, OutdoorRoutePoint point})> _peaks;

  static _ArRoute _ferrata(ViaFerrataRoute route, TerrainHeight terrain) => _ArRoute(
    name: route.name,
    difficulty: route.difficulty,
    sections: route.sections.isNotEmpty
        ? route.sections
        : [OutdoorRouteSection(points: [
            for (final point in route.points)
              OutdoorRoutePoint(
                latitude: point.latitude,
                longitude: point.longitude,
                elevationMeters: point.elevationMeters,
              ),
          ])],
    layer: ArLayer.viaFerrata,
    hasStart: route.hasStart,
    hasEnd: route.hasEnd,
    terrain: terrain,
  );

  ArOutdoorFrame project(ArProjector projector, Set<ArLayer> layers) {
    final lines = <({Offset start, Offset end, Color color, bool estimated})>[];
    final markers = <_ArMarker>[];
    ArClimbingFocus? focus;
    final center = projector.size.center(Offset.zero);
    final focusRadius = math.min(48.0, projector.size.shortestSide * 0.13);
    var closestFocus = focusRadius;
    var focusDistance = double.infinity;
    final showLine = layers.contains(ArLayer.routes);
    final showSections = layers.contains(ArLayer.sections);

    ArVec3 offset(OutdoorRoutePoint p) =>
        projector.localPoint(p.latitude, p.longitude, p.elevationMeters);

    void addMarker(OutdoorRoutePoint point, String name, Color color, ArLayer layer) {
      final local = offset(point);
      if (_horizontalDistance(local) > 10000) return;
      final pixel = projector.visiblePoint(local);
      if (pixel != null) {
        markers.add(_ArMarker(pixel, name, _horizontalDistance(local), color, layer));
      }
    }

    if (layers.contains(ArLayer.peaks)) {
      for (final peak in _peaks) {
        final elevation = peak.point.elevationMeters;
        addMarker(
          peak.point,
          elevation == null ? '${peak.name} · Höhe unbekannt'
              : '${peak.name} · ${elevation.round()} m ü. M.',
          const Color(0xFF80DEEA),
          ArLayer.peaks,
        );
      }
    }

    for (final route in _routes) {
      if (route.technical && !layers.contains(route.layer)) continue;
      if (route.sections.isEmpty) continue;
      final color = route.color;
      (Offset, ArVec3)? bestRoute;
      if (route.hasStart && layers.contains(ArLayer.start)) {
        addMarker(route.sections.first.points.first, 'Start: ${route.name}', color, ArLayer.start);
      }
      if (route.hasEnd && layers.contains(ArLayer.finish)) {
        addMarker(route.sections.last.points.last, 'Ziel: ${route.name}', color, ArLayer.finish);
      }
      if (!showLine && !showSections) continue;
      for (var index = 0; index < route.sections.length; index++) {
        final section = route.sections[index];
        (Offset, ArVec3)? bestSection;
        final sectionName = section.name ?? 'Abschnitt ${index + 1}';

        void consider((Offset, ArVec3) candidate, bool estimated, {bool pointOnly = false}) {
          final distance = _horizontalDistance(candidate.$2);
          if (distance > 10000) return;
          if (bestSection == null || distance < _horizontalDistance(bestSection!.$2)) {
            bestSection = candidate;
          }
          if (bestRoute == null || distance < _horizontalDistance(bestRoute!.$2)) {
            bestRoute = candidate;
          }
          if (!route.technical || distance > 2000) return;
          final centerDistance = (candidate.$1 - center).distance;
          if (centerDistance > focusRadius ||
              (centerDistance > closestFocus + 0.5) ||
              ((centerDistance - closestFocus).abs() <= 0.5 && distance >= focusDistance)) {
            return;
          }
          closestFocus = centerDistance;
          focusDistance = distance;
          focus = ArClimbingFocus(
            name: route.name,
            section: !showSections || pointOnly ? null : sectionName,
            sectionDifficulty: !showSections ? null : section.difficulty,
            routeDifficulty: route.difficulty,
            distanceMeters: distance,
            estimated: estimated,
            pointOnly: pointOnly,
          );
        }

        var previousPoint = section.points.first;
        var previous = offset(previousPoint);
        if (section.points.length == 1) {
          final pixel = projector.visiblePoint(previous);
          if (pixel != null) {
            consider((pixel, previous),
              previousPoint.elevationMeters == null || projector.pose.elevationMeters == null,
              pointOnly: true,
            );
          }
        }
        for (final point in section.points.skip(1)) {
          final current = offset(point);
          final visible = projector.visibleSegment(previous, current);
          if (visible != null) {
            final nearest = visible.closestTo(center);
            if (_horizontalDistance(nearest.$2) <= 10000) {
              final estimated = previousPoint.elevationMeters == null ||
                  point.elevationMeters == null || projector.pose.elevationMeters == null;
              if (showLine) {
                lines.add((start: visible.start, end: visible.end, color: color, estimated: estimated));
              }
              consider(nearest, estimated);
            }
          }
          previousPoint = point;
          previous = current;
        }
        final target = bestSection;
        if (showSections && target != null && section.points.length > 1) {
          final grade = section.difficulty;
          markers.add(_ArMarker(
            target.$1,
            '$sectionName · ${route.name}${grade == null ? '' : ' · $grade'}',
            _horizontalDistance(target.$2),
            color,
            ArLayer.sections,
          ));
        }
      }
      final target = bestRoute;
      if (showLine && target != null) {
        markers.add(_ArMarker(target.$1, route.name, _horizontalDistance(target.$2), color, ArLayer.routes));
      }
    }
    markers.sort((a, b) {
      final priority = a.priority.compareTo(b.priority);
      return priority != 0 ? priority : a.distance.compareTo(b.distance);
    });
    return ArOutdoorFrame._(lines, markers, focus, layers.contains(ArLayer.distances));
  }
}

double _horizontalDistance(ArVec3 point) => math.sqrt(point.x * point.x + point.y * point.y);

class _ArRoute {
  _ArRoute({
    required this.name,
    required this.difficulty,
    required List<OutdoorRouteSection> sections,
    required this.layer,
    required this.hasStart,
    required this.hasEnd,
    required TerrainHeight terrain,
  }) : sections = [
         for (final section in sections)
           if (section.points.isNotEmpty)
             OutdoorRouteSection(
               name: section.name,
               difficulty: section.difficulty,
               points: [
                 for (final point in section.points)
                   point.elevationMeters != null ? point : OutdoorRoutePoint(
                     latitude: point.latitude,
                     longitude: point.longitude,
                     elevationMeters: terrain(point.latitude, point.longitude),
                   ),
               ],
             ),
       ];

  final String name;
  final String? difficulty;
  final List<OutdoorRouteSection> sections;
  final ArLayer layer;
  final bool hasStart;
  final bool hasEnd;
  bool get technical => layer != ArLayer.routes;
  Color get color => switch (layer) {
    ArLayer.climbing => const Color(0xFFFF8A80),
    ArLayer.viaFerrata => const Color(0xFFFFB74D),
    _ => const Color(0xFF9BE564),
  };
}

class ArClimbingFocus {
  const ArClimbingFocus({
    required this.name,
    required this.section,
    required this.sectionDifficulty,
    required this.routeDifficulty,
    required this.distanceMeters,
    required this.estimated,
    required this.pointOnly,
  });

  final String name;
  final String? section;
  final String? sectionDifficulty;
  final String? routeDifficulty;
  final double distanceMeters;
  final bool estimated;
  final bool pointOnly;
}

class _ArMarker {
  const _ArMarker(this.pixel, this.name, this.distance, this.color, this.layer);

  final Offset pixel;
  final String name;
  final double distance;
  final Color color;
  final ArLayer layer;
  int get priority => switch (layer) {
    ArLayer.routes => 1,
    ArLayer.sections => 2,
    _ => 0,
  };
}

class ArOutdoorFrame {
  const ArOutdoorFrame._(this._lines, this._markers, this.focus, this._distances);

  final List<({Offset start, Offset end, Color color, bool estimated})> _lines;
  final List<_ArMarker> _markers;
  final ArClimbingFocus? focus;
  final bool _distances;
}

class ArOutdoorPainter extends CustomPainter {
  const ArOutdoorPainter(this.frame);

  final ArOutdoorFrame frame;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()..strokeWidth = 3..strokeCap = StrokeCap.round;
    for (final line in frame._lines) {
      linePaint.color = line.estimated ? line.color.withValues(alpha: 0.5) : line.color;
      canvas.drawLine(line.start, line.end, linePaint);
    }

    final placed = <Rect>[];
    for (final marker in frame._markers.take(80)) {
      final text = frame._distances
          ? '${formatArDistance(marker.distance)} · ${marker.name}'
          : marker.name;
      final painter = TextPainter(
        text: TextSpan(text: text, style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        )),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: math.min(210.0, math.max(0, size.width - 16)));
      final width = painter.width + 12;
      final left = (marker.pixel.dx - width / 2)
          .clamp(0, math.max(0, size.width - width)).toDouble();
      final height = painter.height + 6;
      final pinPaint = Paint()..color = marker.color;
      final pin = marker.pixel;
      if (marker.layer == ArLayer.peaks) {
        canvas.drawPath(Path()
          ..moveTo(pin.dx, pin.dy - 6)
          ..lineTo(pin.dx - 5, pin.dy + 4)
          ..lineTo(pin.dx + 5, pin.dy + 4)
          ..close(), pinPaint);
      } else {
        canvas.drawCircle(pin, 4, pinPaint);
      }
      for (final top in [pin.dy - height - 9, pin.dy + 9]) {
        final label = Rect.fromLTWH(left, top, width, height);
        if (label.top < 0 || label.bottom > size.height ||
            placed.any((rect) => rect.overlaps(label))) {
          continue;
        }
        placed.add(label.inflate(2));
        canvas.drawRRect(
          RRect.fromRectAndRadius(label, const Radius.circular(7)),
          Paint()..color = Colors.black.withValues(alpha: 0.78),
        );
        painter.paint(canvas, label.topLeft + const Offset(6, 3));
        break;
      }
      painter.dispose();
      if (placed.length >= 16) break;
    }
  }

  @override
  bool shouldRepaint(covariant ArOutdoorPainter oldDelegate) => oldDelegate.frame != frame;
}
