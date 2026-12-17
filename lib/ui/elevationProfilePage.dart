import 'dart:math' as math;

import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/state/activityProfile.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/state/map/trackingEngine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart' show Distance, LatLng, LengthUnit;

const _elevationAccent = Color(0xFF18A9E8);

List<double> _cumulativeRouteDistances(List<RoutePoint> points) {
  const distance = Distance();
  final cumulative = List<double>.filled(points.length, 0);
  for (var index = 1; index < points.length; index++) {
    cumulative[index] = cumulative[index - 1];
    final previous = points[index - 1];
    final current = points[index];
    if (!previous.hasValidCoordinates ||
        !current.hasValidCoordinates ||
        current.startsNewTrackSegment) {
      continue;
    }
    cumulative[index] += distance.as(
      LengthUnit.Meter,
      LatLng(previous.latitude, previous.longitude),
      LatLng(current.latitude, current.longitude),
    );
  }
  return cumulative;
}

/// Group valid profile samples by explicit track boundaries. Missing elevation
/// samples are bridged visually between their neighboring valid samples.
List<List<int>> elevationProfileSegmentsFor(
  List<RoutePoint> points,
  List<int> validIndexes,
) {
  final segments = <List<int>>[];
  var current = <int>[];
  for (final index in validIndexes) {
    var crossesTrackBoundary = false;
    if (current.isNotEmpty) {
      for (var skipped = current.last + 1; skipped <= index; skipped++) {
        if (points[skipped].startsNewTrackSegment) {
          crossesTrackBoundary = true;
          break;
        }
      }
    }
    if (crossesTrackBoundary) {
      segments.add(current);
      current = <int>[];
    }
    current.add(index);
  }
  if (current.isNotEmpty) segments.add(current);
  return segments;
}

ActivityProfile? elevationProfileForState(MapNavigationState state) {
  final loaded = state.isRouteLoaded && !state.showRecordedElevation;
  final activity = loaded
      ? state.loadedRouteActivityModel
      : state.recordingActivityModel;
  return state.isRecording || activity == null
      ? null
      : ActivityProfile.of(activity);
}

List<double> elevationHeightsFor(
  List<RoutePoint> points, {
  ActivityProfile? profile,
}) => profile == null
    ? points.map((point) => point.altitude).toList(growable: false)
    : RouteElevationProgress(points, profile: profile).elevation;

double? latestFiniteElevation(List<double> heights) {
  for (var i = heights.length - 1; i >= 0; i--) {
    if (heights[i].isFinite) return heights[i];
  }
  return null;
}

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
            previous.loadedRouteActivityModel !=
                current.loadedRouteActivityModel ||
            previous.recordingActivityModel != current.recordingActivityModel ||
            previous.isRecording != current.isRecording ||
            previous.isRouteLoaded != current.isRouteLoaded ||
            previous.showRecordedElevation != current.showRecordedElevation ||
            !identical(previous.routeResult, current.routeResult),
        builder: (context, state) {
          final loaded = state.isRouteLoaded && !state.showRecordedElevation;
          final routePoints = loaded
              ? state.loadedRoutePoints
              : state.recordedRoutePoints;

          return LayoutBuilder(
            builder: (context, constraints) => ColoredBox(
              key: const ValueKey('elevation-profile-background'),
              color: Colors.white,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ElevationProfileControl(
                    points: routePoints,
                    profile: elevationProfileForState(state),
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
  const ElevationProfileControl({
    required this.points,
    this.height,
    this.profile,
    this.selectedRoutePointIndex,
    this.onSelectedRoutePointIndexChanged,
    super.key,
  });

  final List<RoutePoint> points;
  final ActivityProfile? profile;
  final int? selectedRoutePointIndex;
  final ValueChanged<int>? onSelectedRoutePointIndexChanged;

  /// Feste Höhe; `null` füllt den verfügbaren Platz.
  final double? height;

  @override
  Widget build(BuildContext context) {
    final heights = elevationHeightsFor(points, profile: profile);
    final valid = [
      for (var i = 0; i < points.length; i++)
        if (heights[i].isFinite && points[i].hasValidCoordinates) i,
    ];
    final maxAltitude = valid.isEmpty
        ? null
        : valid.map((index) => heights[index]).reduce(math.max);

    final card = Container(
      key: const ValueKey('elevation-profile-card'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Colors.black, width: 1.2),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(7, 5, 7, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ElevationHeader(maxAltitude: maxAltitude),
            const SizedBox(height: 3),
            Expanded(
              child: valid.isEmpty
                  ? const _EmptyState()
                  : _ElevationProfileGestureArea(
                      points: points,
                      heights: heights,
                      validIndexes: valid,
                      selectedRoutePointIndex: selectedRoutePointIndex,
                      onSelectedOriginalIndexChanged:
                          onSelectedRoutePointIndexChanged,
                    ),
            ),
          ],
        ),
      ),
    );

    final content = Padding(
      padding: const EdgeInsets.all(8),
      child: card,
    );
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
          Intl.message('Höhenprofil', name: 'heightLabel'),
          style: _headerLabelStyle,
        ),
        /*Text(
          max == null ? 'Max --' : 'Max ${_numberFormat.format(max)} m',
          style: _headerValueStyle,
        ),*/
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text('Noch keine Höhenpunkte verfügbar', style: _emptyStateStyle),
    );
  }
}

// ---------------------------------------------------------------------------
// Diagramm
// ---------------------------------------------------------------------------

class _ElevationProfilePainter extends CustomPainter {
  const _ElevationProfilePainter(
    this.points,
    this.heights,
    this.validIndexes, {
    this.selectedPointIndex,
  });

  final List<RoutePoint> points;
  final List<double> heights;
  final List<int> validIndexes;
  final int? selectedPointIndex;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty || validIndexes.isEmpty || size.isEmpty) return;

    final yOf = _altitudeToY(size.height);
    final cumulative = _cumulativeDistances();
    final totalDistance = cumulative.last;

    double xOf(int originalIndex) => totalDistance > 0
        ? size.width * cumulative[originalIndex] / totalDistance
        : points.length == 1
        ? 0.0
        : size.width * originalIndex / (points.length - 1);

    final line = Path();
    final area = Path();
    for (final segmentIndexes in elevationProfileSegmentsFor(
      points,
      validIndexes,
    )) {
      final firstIndex = segmentIndexes.first;
      final lastIndex = segmentIndexes.last;
      area.moveTo(xOf(firstIndex), size.height);
      for (var i = 0; i < segmentIndexes.length; i++) {
        final index = segmentIndexes[i];
        final point = Offset(xOf(index), yOf(heights[index]));
        if (i == 0) {
          line.moveTo(point.dx, point.dy);
          area.lineTo(point.dx, point.dy);
        } else {
          line.lineTo(point.dx, point.dy);
          area.lineTo(point.dx, point.dy);
        }
      }
      area
        ..lineTo(xOf(lastIndex), size.height)
        ..close();
    }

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

    if (selectedPointIndex != null &&
        selectedPointIndex! >= 0 &&
        selectedPointIndex! < points.length &&
        heights[selectedPointIndex!].isFinite) {
      final position = Offset(
        xOf(selectedPointIndex!),
        yOf(heights[selectedPointIndex!]),
      );
      canvas.drawCircle(
        position,
        8,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..isAntiAlias = true,
      );
      canvas.drawCircle(
        position,
        5,
        Paint()
          ..color = Colors.blue
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
  }

  double Function(double altitude) _altitudeToY(double height) {
    var minAltitude = double.infinity;
    var maxAltitude = double.negativeInfinity;
    for (final index in validIndexes) {
      minAltitude = math.min(minAltitude, heights[index]);
      maxAltitude = math.max(maxAltitude, heights[index]);
    }
    final altitudeRange = maxAltitude - minAltitude;
    final padding = altitudeRange == 0 ? 1.0 : altitudeRange * 0.08;
    final displayMin = minAltitude - padding;
    final displayRange = altitudeRange + padding * 2;

    return (altitude) => height * (1 - (altitude - displayMin) / displayRange);
  }

  List<double> _cumulativeDistances() {
    return _cumulativeRouteDistances(points);
  }

  @override
  bool shouldRepaint(covariant _ElevationProfilePainter oldDelegate) =>
      !identical(oldDelegate.points, points) ||
      !identical(oldDelegate.heights, heights) ||
      !identical(oldDelegate.validIndexes, validIndexes) ||
      oldDelegate.selectedPointIndex != selectedPointIndex;
}

class _ElevationProfileGestureArea extends StatefulWidget {
  const _ElevationProfileGestureArea({
    required this.points,
    required this.heights,
    required this.validIndexes,
    this.selectedRoutePointIndex,
    this.onSelectedOriginalIndexChanged,
  });

  final List<RoutePoint> points;
  final List<double> heights;
  final List<int> validIndexes;
  final int? selectedRoutePointIndex;
  final ValueChanged<int>? onSelectedOriginalIndexChanged;

  @override
  State<_ElevationProfileGestureArea> createState() =>
      _ElevationProfileGestureAreaState();
}

class _ElevationProfileGestureAreaState
    extends State<_ElevationProfileGestureArea> {
  final GlobalKey _gestureKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: _gestureKey,
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) => _handlePosition(details.localPosition),
      onHorizontalDragUpdate: (details) =>
          _handlePosition(details.localPosition),
      onVerticalDragUpdate: (details) =>
          _handlePosition(details.localPosition),
      child: CustomPaint(
        painter: _ElevationProfilePainter(
          widget.points,
          widget.heights,
          widget.validIndexes,
          selectedPointIndex: widget.selectedRoutePointIndex,
        ),
        size: Size.infinite,
      ),
    );
  }

  void _handlePosition(Offset localPosition) {
    final renderObject = _gestureKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final index = _indexAtPosition(localPosition, renderObject.size.width);
    if (index != null) {
      widget.onSelectedOriginalIndexChanged?.call(index);
    }
  }

  int? _indexAtPosition(Offset position, double width) {
    if (width <= 0 || widget.validIndexes.isEmpty) return null;

    final cumulative = _cumulativeRouteDistances(widget.points);

    final target = position.dx.clamp(0, width) / width;
    final total = cumulative.last;
    var nearest = widget.validIndexes.first;
    var nearestDistance = double.infinity;
    for (final originalIndex in widget.validIndexes) {
      final x = total > 0
          ? cumulative[originalIndex] / total
          : widget.points.length == 1
          ? 0.0
          : originalIndex / (widget.points.length - 1);
      final delta = (x - target).abs();
      if (delta < nearestDistance) {
        nearestDistance = delta;
        nearest = originalIndex;
      }
    }
    return nearest;
  }
}
