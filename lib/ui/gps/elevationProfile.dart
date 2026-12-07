import 'package:material_ui/material_ui.dart';

/// A single sample on the elevation profile.
class ElevationPoint {
  final double distanceMeters; // cumulative distance from the start of the track
  final double altitudeMeters;

  const ElevationPoint({required this.distanceMeters, required this.altitudeMeters});
}

/// Displays a "height line" — an elevation profile chart plotting altitude
/// against cumulative distance, with a gradient fill under the line,
/// min/max altitude labels, and an optional marker for the current position
/// (e.g. driven by live [FusionUpdate]s while a track is in progress).
class ElevationProfile extends StatelessWidget {
  final List<ElevationPoint> points;

  /// Distance (meters) of the current live position along the track, if any.
  /// Draws a marker dot + vertical guide line at that point. Pass null to
  /// omit it (e.g. when just reviewing a completed track).
  final double? currentDistanceMeters;

  final Color lineColor;
  final Color fillColorTop;
  final Color fillColorBottom;

  const ElevationProfile({
    super.key,
    required this.points,
    this.currentDistanceMeters,
    this.lineColor = const Color(0xFF2E7D32),
    this.fillColorTop = const Color(0x552E7D32),
    this.fillColorBottom = const Color(0x002E7D32),
  });

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const Center(child: Text('No elevation data yet'));
    }
    if (points.length == 1) {
      return Center(
        child: Text('${points.first.altitudeMeters.toStringAsFixed(0)} m'),
      );
    }

    return CustomPaint(
      painter: _ElevationPainter(
        points: points,
        currentDistanceMeters: currentDistanceMeters,
        lineColor: lineColor,
        fillColorTop: fillColorTop,
        fillColorBottom: fillColorBottom,
        textStyle: Theme.of(context).textTheme.labelSmall ?? const TextStyle(fontSize: 11),
      ),
      size: Size.infinite,
    );
  }
}

class _ElevationPainter extends CustomPainter {
  final List<ElevationPoint> points;
  final double? currentDistanceMeters;
  final Color lineColor;
  final Color fillColorTop;
  final Color fillColorBottom;
  final TextStyle textStyle;

  static const double _leftAxisWidth = 40;
  static const double _bottomAxisHeight = 20;
  static const double _topPadding = 16;

  _ElevationPainter({
    required this.points,
    required this.currentDistanceMeters,
    required this.lineColor,
    required this.fillColorTop,
    required this.fillColorBottom,
    required this.textStyle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final chartRect = Rect.fromLTWH(
      _leftAxisWidth,
      _topPadding,
      size.width - _leftAxisWidth,
      size.height - _topPadding - _bottomAxisHeight,
    );

    final minAlt = points.map((p) => p.altitudeMeters).reduce((a, b) => a < b ? a : b);
    final maxAlt = points.map((p) => p.altitudeMeters).reduce((a, b) => a > b ? a : b);
    // Pad the altitude range a little so the line doesn't touch the top/bottom edge.
    final altPadding = ((maxAlt - minAlt) * 0.1).clamp(2.0, double.infinity);
    final displayMin = minAlt - altPadding;
    final displayMax = maxAlt + altPadding;

    final maxDistance = points.last.distanceMeters;

    double xFor(double distance) =>
        chartRect.left + (distance / maxDistance) * chartRect.width;
    double yFor(double altitude) =>
        chartRect.bottom -
            ((altitude - displayMin) / (displayMax - displayMin)) * chartRect.height;

    _drawGridAndLabels(canvas, chartRect, displayMin, displayMax, maxDistance, xFor, yFor);
    _drawProfile(canvas, chartRect, xFor, yFor);

    if (currentDistanceMeters != null) {
      _drawCurrentMarker(canvas, chartRect, xFor, yFor, currentDistanceMeters!);
    }
  }

  void _drawGridAndLabels(
      Canvas canvas,
      Rect chartRect,
      double displayMin,
      double displayMax,
      double maxDistance,
      double Function(double) xFor,
      double Function(double) yFor,
      ) {
    final gridPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.25)
      ..strokeWidth = 1;

    // Horizontal gridlines at min / mid / max altitude, with labels.
    final altSteps = [displayMin, (displayMin + displayMax) / 2, displayMax];
    for (final alt in altSteps) {
      final y = yFor(alt);
      canvas.drawLine(Offset(chartRect.left, y), Offset(chartRect.right, y), gridPaint);
      _drawText(canvas, '${alt.toStringAsFixed(0)}m', Offset(0, y - 6), maxWidth: _leftAxisWidth - 4);
    }

    // Distance label at the bottom right (total track distance).
    final distanceLabel = maxDistance >= 1000
        ? '${(maxDistance / 1000).toStringAsFixed(1)} km'
        : '${maxDistance.toStringAsFixed(0)} m';
    _drawText(
      canvas,
      distanceLabel,
      Offset(chartRect.right - 50, chartRect.bottom + 4),
      maxWidth: 50,
    );
    _drawText(canvas, '0', Offset(chartRect.left, chartRect.bottom + 4), maxWidth: 20);
  }

  void _drawProfile(
      Canvas canvas,
      Rect chartRect,
      double Function(double) xFor,
      double Function(double) yFor,
      ) {
    final linePath = Path();
    final fillPath = Path();

    for (var i = 0; i < points.length; i++) {
      final x = xFor(points[i].distanceMeters);
      final y = yFor(points[i].altitudeMeters);
      if (i == 0) {
        linePath.moveTo(x, y);
        fillPath.moveTo(x, chartRect.bottom);
        fillPath.lineTo(x, y);
      } else {
        linePath.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(xFor(points.last.distanceMeters), chartRect.bottom);
    fillPath.close();

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [fillColorTop, fillColorBottom],
      ).createShader(chartRect);
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(linePath, linePaint);
  }

  void _drawCurrentMarker(
      Canvas canvas,
      Rect chartRect,
      double Function(double) xFor,
      double Function(double) yFor,
      double currentDistance,
      ) {
    // Find the altitude at (or nearest to) the current distance via linear interpolation.
    ElevationPoint before = points.first;
    ElevationPoint after = points.last;
    for (var i = 0; i < points.length - 1; i++) {
      if (points[i].distanceMeters <= currentDistance &&
          points[i + 1].distanceMeters >= currentDistance) {
        before = points[i];
        after = points[i + 1];
        break;
      }
    }
    final span = after.distanceMeters - before.distanceMeters;
    final t = span > 0 ? (currentDistance - before.distanceMeters) / span : 0.0;
    final interpolatedAlt = before.altitudeMeters + (after.altitudeMeters - before.altitudeMeters) * t;

    final x = xFor(currentDistance).clamp(chartRect.left, chartRect.right);
    final y = yFor(interpolatedAlt);

    final guidePaint = Paint()
      ..color = Colors.orange.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(x, chartRect.top), Offset(x, chartRect.bottom), guidePaint);

    canvas.drawCircle(Offset(x, y), 5, Paint()..color = Colors.orange);
    canvas.drawCircle(
      Offset(x, y),
      5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  void _drawText(Canvas canvas, String text, Offset offset, {required double maxWidth}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: textStyle),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _ElevationPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.currentDistanceMeters != currentDistanceMeters;
  }
}