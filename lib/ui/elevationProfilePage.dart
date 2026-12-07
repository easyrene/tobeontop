import 'dart:math' as math;

import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;

const _elevationAccent = Color(0xFF18A9E8);

const _headerLabelStyle = TextStyle(
  color: Colors.black,
  fontSize: 15,
  fontWeight: FontWeight.w500,
);
const _headerValueStyle = TextStyle(
  color: Colors.black,
  fontSize: 15,
  fontWeight: FontWeight.w600,
);
const _emptyStateStyle = TextStyle(color: Colors.black87, fontSize: 14);

// ---------------------------------------------------------------------------
// Seite
// ---------------------------------------------------------------------------

class ElevationProfilePage extends StatelessWidget {
  const ElevationProfilePage({super.key});

  static const int screenIndex = 2;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Höhenprofil')),
      body: BlocBuilder<MapBloc, MapNavigationState>(
        buildWhen: (previous, current) =>
            previous.recordedRoutePoints != current.recordedRoutePoints ||
            previous.remainingLoadedRoutePoints !=
                current.remainingLoadedRoutePoints ||
            previous.isRecording != current.isRecording,
        builder: (context, state) {
          final routePoints = state.isRouteLoaded && !state.isRecording
              ? state.remainingLoadedRoutePoints
              : state.recordedRoutePoints;
          final points = routePoints
              .where((point) => point.altitude.isFinite)
              .toList(growable: false);

          return LayoutBuilder(
            builder: (context, constraints) => ColoredBox(
              key: const ValueKey('elevation-profile-background'),
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevationProfileControl(
                    points: points,
                    height: constraints.maxHeight * 0.4,
                  ),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Karte mit Kopfzeile und Diagramm
// ---------------------------------------------------------------------------

class ElevationProfileControl extends StatelessWidget {
  const ElevationProfileControl({required this.points, this.height, super.key});

  final List<RoutePoint> points;

  /// Feste Höhe; `null` füllt den verfügbaren Platz.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final maxAltitude = points.isEmpty
        ? null
        : points.map((point) => point.altitude).reduce(math.max);

    final card = Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 1.2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 10, 7),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ElevationHeader(maxAltitude: maxAltitude),
            const SizedBox(height: 3),
            Expanded(
              child: points.isEmpty
                  ? const _EmptyState()
                  : CustomPaint(
                painter: _ElevationProfilePainter(points),
                size: Size.infinite,
              ),
            ),
          ],
        ),
      ),
    );

    final content = Padding(padding: const EdgeInsets.all(8), child: card);
    const key = ValueKey('elevation-profile-chart');

    return height == null
        ? SizedBox.expand(key: key, child: content)
        : SizedBox(key: key, height: height, child: content);
  }
}

class _ElevationHeader extends StatelessWidget {
  const _ElevationHeader({required this.maxAltitude});

  final double? maxAltitude;

  static final _numberFormat = NumberFormat('#,##0', 'en_US');

  @override
  Widget build(BuildContext context) {
    final max = maxAltitude;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          Intl.message('Höhe', name: 'heightLabel'),
          style: _headerLabelStyle,
        ),
        Text(
          max == null ? 'Max --' : 'Max ${_numberFormat.format(max)} m',
          style: _headerValueStyle,
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        'Noch keine Höhenpunkte verfügbar',
        style: _emptyStateStyle,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Diagramm
// ---------------------------------------------------------------------------

class _ElevationProfilePainter extends CustomPainter {
  const _ElevationProfilePainter(this.points);

  final List<RoutePoint> points;

  static const _distance = Distance();

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || size.isEmpty) return;

    final yOf = _altitudeToY(size.height);
    final line = _buildLine(size, yOf);

    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      area,
      Paint()
        ..color = _elevationAccent.withValues(alpha: 0.55)
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = _elevationAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..isAntiAlias = true
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(
      Offset(size.width, yOf(points.last.altitude)),
      2.5,
      Paint()..color = _elevationAccent,
    );
  }

  /// Liefert eine Funktion Höhe -> y-Koordinate (mit 8 % Rand oben/unten).
  double Function(double altitude) _altitudeToY(double height) {
    var minAltitude = double.infinity;
    var maxAltitude = double.negativeInfinity;
    for (final point in points) {
      minAltitude = math.min(minAltitude, point.altitude);
      maxAltitude = math.max(maxAltitude, point.altitude);
    }
    final altitudeRange = maxAltitude - minAltitude;
    final padding = altitudeRange == 0 ? 1.0 : altitudeRange * 0.08;
    final displayMin = minAltitude - padding;
    final displayRange = altitudeRange + padding * 2;

    return (altitude) => height * (1 - (altitude - displayMin) / displayRange);
  }

  Path _buildLine(Size size, double Function(double) yOf) {
    final cumulative = _cumulativeDistances();
    final totalDistance = cumulative.last;
    final path = Path();

    for (var index = 0; index < points.length; index++) {
      final x = totalDistance > 0
          ? size.width * cumulative[index] / totalDistance
          : points.length == 1
          ? 0.0
          : size.width * index / (points.length - 1);
      final y = yOf(points[index].altitude);
      if (index == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    // Einzelner Punkt: waagerechte Linie über die gesamte Breite.
    if (points.length == 1) {
      final y = yOf(points.first.altitude);
      path
        ..moveTo(0, y)
        ..lineTo(size.width, y);
    }
    return path;
  }

  /// Kumulierte Strecke in Metern entlang der Punkte (Index 0 = 0 m).
  List<double> _cumulativeDistances() {
    final cumulative = List<double>.filled(points.length, 0);
    for (var index = 1; index < points.length; index++) {
      final previous = points[index - 1];
      final current = points[index];
      cumulative[index] =
          cumulative[index - 1] +
              _distance.as(
                LengthUnit.Meter,
                LatLng(previous.latitude, previous.longitude),
                LatLng(current.latitude, current.longitude),
              );
    }
    return cumulative;
  }

  @override
  bool shouldRepaint(covariant _ElevationProfilePainter oldDelegate) =>
      !identical(oldDelegate.points, points);
}