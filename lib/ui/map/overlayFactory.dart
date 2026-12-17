import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:be_on_top/businesslayer/track/trackHandler.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/datalayer/mapUrls.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'flutterMapViewCubit.dart';

// -----------------------------------------------------------------------------
// Ableitungen aus dem State. Die Overlays vergleichen deren Identität, um zu
// entscheiden, ob sie neu bauen müssen.
// -----------------------------------------------------------------------------

const List<RoutePoint> _noPoints = <RoutePoint>[];

/// Verbleibende Punkte der geladenen Route (leer, wenn keine geladen ist).
List<RoutePoint> _loadedPoints(MapNavigationState s) =>
    s.isRouteLoaded ? s.loadedRoutePoints : _noPoints;

/// Feste Endpunkte der geladenen Route, unabhängig vom Tracking-Fortschritt.
List<RoutePoint> _routeEndpointPoints(MapNavigationState s) =>
    s.isRouteLoaded ? s.loadedRoutePoints : _noPoints;

/// Punkte, für die Richtungspfeile gezeichnet werden (nur beim Ansehen).
List<RoutePoint> _directionPoints(MapNavigationState s) {
  if (!s.isRouteLoaded || s.showRecordedElevation) return _noPoints;
  final points = s.loadedRoutePoints;
  return points.length > 1 ? points : _noPoints;
}

RoutePoint? _recordingStart(MapNavigationState s) =>
    s.isRecording && s.recordedRoutePoints.isNotEmpty
        ? s.recordedRoutePoints.first
        : null;

/// Eine geladene Route wird angesehen (nicht aufgezeichnet).
bool _isReviewing(MapNavigationState s) =>
    s.isRouteLoaded &&
        !s.showRecordedElevation &&
        s.loadedRoutePoints.any((point) => point.hasValidCoordinates);

class OverlayFactory {
  static const double _routeEndpointOverlapDistanceMeters = 1;
  static const double _routeDirectionMarkerSpacingMeters = 125;
  static const int _maxRouteDirectionMarkers = 24;

  static List<Widget> createMapOverlays({
    required ValueChanged<PointerMoveEvent> onRoutePointPointerMove,
    String? tileUrlTemplate = MapUrls.beOnTopMap,
    TileLayer? tileLayer,
  }) {
    return [
      if (tileLayer != null)
        tileLayer
      else if (tileUrlTemplate != null && tileUrlTemplate.isNotEmpty)
        TileLayer(
          urlTemplate: tileUrlTemplate,
          userAgentPackageName: 'com.simplebit.be_on_top',
          // Weniger Kacheln im Speicher halten und fehlgeschlagene nicht cachen.
          keepBuffer: 1,
          evictErrorTileStrategy:
          EvictErrorTileStrategy.notVisibleRespectMargin,
        ),
      const _TrackingPolylineOverlay(),
      const _RoutePolylineOverlay(),
      const _RouteDirectionOverlay(),
      const _AccuracyCircleOverlay(),
      const _RecordingStartOverlay(),
      const _RouteEndpointOverlay(),
      const _RouteWaypointOverlay(),
      const _OpponentPositionOverlay(),
      _PositionMarkerOverlay(onRoutePointPointerMove: onRoutePointPointerMove),
    ];
  }

  /// Normalisiert den Heading auf 0..360. Ungültige Werte (NaN, Infinity)
  /// ergeben 0, damit `Transform.rotate` nicht fehlschlägt.
  static double markerRotationDegreesFromHeading(double headingDegrees) {
    if (!headingDegrees.isFinite) return 0.0;
    return ((headingDegrees % 360.0) + 360.0) % 360.0;
  }

  static List<Polyline> buildRoutePolylines(List<RoutePoint> routePoints) {
    if (routePoints.length < 2) return const [];
    final polylines = <Polyline>[];
    var segment = <LatLng>[];
    void addSegment() {
      if (segment.length >= 2) {
        polylines.add(
          Polyline(points: segment, strokeWidth: 5, color: Colors.red),
        );
      }
      segment = <LatLng>[];
    }

    for (final point in routePoints) {
      if (!point.hasValidCoordinates) {
        addSegment();
        continue;
      }
      if (point.startsNewTrackSegment) addSegment();
      segment.add(LatLng(point.latitude, point.longitude));
    }
    addSegment();
    return polylines;
  }

  static List<Marker> buildRouteEndpointMarkers(List<RoutePoint> routePoints) {
    final validPoints = routePoints
        .where((point) => point.hasValidCoordinates)
        .toList(growable: false);
    if (validPoints.isEmpty) return const [];

    final first = validPoints.first;
    final last = validPoints.last;
    final endpointsOverlap =
        Geolocator.distanceBetween(
          first.latitude,
          first.longitude,
          last.latitude,
          last.longitude,
        ) <
            _routeEndpointOverlapDistanceMeters;
    return [
      _buildRouteEndpointMarker(
        first,
        Intl.message('S', name: 'routeStartMarker'),
        Colors.green.shade700,
        horizontalOffset: endpointsOverlap ? -18 : 0,
      ),
      _buildRouteEndpointMarker(
        last,
        Intl.message('Z', name: 'routeDestinationMarker'),
        Colors.red.shade700,
        horizontalOffset: endpointsOverlap ? 18 : 0,
      ),
    ];
  }

  static List<Marker> buildRouteWaypointMarkers(
      Iterable<RoutePoint> routePoints, {
        ValueChanged<Waypoint>? onTap,
      }) {
    final markers = <Marker>[];
    final seenWaypoints = <String>{};
    for (final routePoint in routePoints) {
      for (final waypoint in routePoint.wayPoints) {
        final key = waypoint.id == 0
            ? '${waypoint.name}:${waypoint.latitude}:${waypoint.longitude}'
            : '${waypoint.id}';
        if (!seenWaypoints.add(key)) continue;
        markers.add(
          Marker(
            point: LatLng(waypoint.latitude, waypoint.longitude),
            width: 40,
            height: 40,
            // Marker liegt komplett über der Koordinate: Unterkante = Punkt.
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 40,
              height: 40,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Tooltip(
                  message: waypoint.name,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTap == null ? null : () => onTap(waypoint),
                    child: Material(
                      color: Colors.transparent,
                      child: Transform.translate(
                        // Gleicht den Innenrand des Icons aus, damit die
                        // Pinspitze genau auf der Unterkante sitzt.
                        offset: const Offset(0, 3),
                        child: Icon(
                          Icons.location_on,
                          color: Colors.deepOrange.shade700,
                          size: 36,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return markers;
  }

  static List<Marker> buildOpponentPositionMarkers(Iterable<LatLng> positions) {
    final markers = <Marker>[];
    var index = 0;
    for (final position in positions) {
      markers.add(_buildOpponentPositionMarker(position, index));
      index++;
    }
    return markers;
  }

  static List<Marker> buildRouteDirectionMarkers(List<RoutePoint> routePoints) {
    if (routePoints.length < 2) return const [];

    final segments = <_RouteDirectionSegment>[];
    var totalDistance = 0.0;
    for (var index = 1; index < routePoints.length; index++) {
      final start = routePoints[index - 1];
      final end = routePoints[index];
      if (!start.hasValidCoordinates ||
          !end.hasValidCoordinates ||
          end.startsNewTrackSegment) {
        continue;
      }
      final distance = Geolocator.distanceBetween(
        start.latitude,
        start.longitude,
        end.latitude,
        end.longitude,
      );
      if (distance <= 0.1) continue;

      segments.add(
        _RouteDirectionSegment(
          start: start,
          end: end,
          length: distance,
          bearing: Geolocator.bearingBetween(
            start.latitude,
            start.longitude,
            end.latitude,
            end.longitude,
          ),
        ),
      );
      totalDistance += distance;
    }
    if (segments.isEmpty) return const [];

    final markerCount = (totalDistance / _routeDirectionMarkerSpacingMeters)
        .floor()
        .clamp(1, _maxRouteDirectionMarkers)
        .toInt();
    final markers = <Marker>[];
    var segmentIndex = 0;
    var distanceBeforeSegment = 0.0;

    for (var markerIndex = 1; markerIndex <= markerCount; markerIndex++) {
      final targetDistance = totalDistance * markerIndex / (markerCount + 1);
      while (segmentIndex < segments.length - 1 &&
          distanceBeforeSegment + segments[segmentIndex].length <
              targetDistance) {
        distanceBeforeSegment += segments[segmentIndex].length;
        segmentIndex++;
      }

      final segment = segments[segmentIndex];
      final fraction =
      ((targetDistance - distanceBeforeSegment) / segment.length)
          .clamp(0.0, 1.0)
          .toDouble();
      final latitude =
          segment.start.latitude +
              (segment.end.latitude - segment.start.latitude) * fraction;
      final longitude =
          segment.start.longitude +
              (segment.end.longitude - segment.start.longitude) * fraction;
      markers.add(
        Marker(
          point: LatLng(latitude, longitude),
          width: 24,
          height: 24,
          child: Center(
            child: Transform.rotate(
              angle: segment.bearing * math.pi / 180,
              child: Transform.scale(
                scaleX: 0.8,
                child: const Icon(
                  Icons.navigation,
                  color: Colors.white,
                  size: 14,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 2)],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return markers;
  }

  static Marker _buildRouteEndpointMarker(
      RoutePoint point,
      String label,
      Color color, {
        required double horizontalOffset,
      }) {
    return Marker(
      point: LatLng(point.latitude, point.longitude),
      width: 58,
      height: 58,
      // Pinspitze (Unterkante des Markers) liegt auf der Koordinate.
      alignment: Alignment.topCenter,
      child: Transform.translate(
        offset: Offset(horizontalOffset, 0),
        // 58x58 wie bisher (vorher durch die engen Marker-Constraints erzwungen),
        // darauf ist die Pin-Form im Painter ausgelegt.
        child: SizedBox(
          width: 58,
          height: 58,
          child: CustomPaint(
            painter: _RouteEndpointPinPainter(color),
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: 7,
                  child: SizedBox(
                    width: 30,
                    height: 26,
                    child: Center(
                      child: Text(
                        label,
                        style: TextStyle(
                          color: color,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Marker _buildSelectedPointMarker(
      RoutePoint point,
      ValueChanged<PointerMoveEvent> onPointerMove,
      ) {
    return Marker(
      point: LatLng(point.latitude, point.longitude),
      width: 24,
      height: 24,
      child: RawGestureDetector(
        gestures: {
          EagerGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
            EagerGestureRecognizer.new,
                (recognizer) {},
          ),
        },
        child: Listener(
          behavior: HitTestBehavior.deferToChild,
          onPointerMove: onPointerMove,
          // Center: Marker gibt enge Constraints vor, ohne Center würde der
          // Kreis auf 24 px aufgezogen statt 18 px zu bleiben.
          child: Center(
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.blue,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 4,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Marker _buildPositionArrowMarker(
      double lat,
      double lon,
      double headingDegrees,
      ) {
    return Marker(
      point: LatLng(lat, lon),
      width: 56,
      height: 56,
      child: Transform.rotate(
        angle: markerRotationDegreesFromHeading(headingDegrees) * math.pi / 180,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            // Kreis in der Mitte: Rotationszentrum = echte Position.
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.blue,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 4,
                  ),
                ],
              ),
            ),
            // Pfeil sitzt oberhalb des Kreises. Bei Bedarf `top` feinjustieren.
            const Positioned(
              top: -8,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(Icons.arrow_drop_up, color: Colors.white, size: 43),
                  Icon(Icons.arrow_drop_up, color: Colors.blue, size: 34),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Marker _buildOpponentPositionMarker(LatLng position, int index) {
    final color = HSLColor.fromAHSL(
      1,
      (index * 137.508) % 360,
      0.85,
      0.5,
    ).toColor();
    return Marker(
      point: position,
      width: 56,
      height: 56,
      child: Center(
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 4,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Overlay-Widgets: je ein Layer, je eine eigene `buildWhen`-Bedingung.
// -----------------------------------------------------------------------------

/// Aufgezeichneter Track (blau).
class _TrackingPolylineOverlay extends StatelessWidget {
  const _TrackingPolylineOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) => !identical(p.trackingPoints, c.trackingPoints),
      builder: (context, state) {
        final points = TrackHandler().recordedPoints; //state.trackingPoints;
        if (points.isEmpty) return const SizedBox.shrink();
        return PolylineLayer(
          polylines: [
            Polyline(points: points, strokeWidth: 5, color: Colors.blueAccent),
          ],
        );
      },
    );
  }
}

/// Geladene Route (rot). Die Liste wird nur bei Änderung neu umgerechnet.
class _RoutePolylineOverlay extends StatelessWidget {
  const _RoutePolylineOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) => !identical(_loadedPoints(p), _loadedPoints(c)),
      builder: (context, state) {
        final polylines = OverlayFactory.buildRoutePolylines(
          _loadedPoints(state),
        );
        if (polylines.isEmpty) return const SizedBox.shrink();
        return PolylineLayer(polylines: polylines);
      },
    );
  }
}

/// Richtungspfeile. Teuer (Distanz und Peilung pro Segment), läuft deshalb nur,
/// wenn sich die Routenpunkte ändern, nicht bei jedem GPS-Update.
class _RouteDirectionOverlay extends StatelessWidget {
  const _RouteDirectionOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) => !identical(_directionPoints(p), _directionPoints(c)),
      builder: (context, state) {
        final points = _directionPoints(state);
        if (points.isEmpty) return const SizedBox.shrink();
        return MarkerLayer(
          markers: OverlayFactory.buildRouteDirectionMarkers(points),
        );
      },
    );
  }
}

/// Genauigkeitskreis um die aktuelle Position.
class _AccuracyCircleOverlay extends StatelessWidget {
  const _AccuracyCircleOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) =>
      p.currentPosition?.lat != c.currentPosition?.lat ||
          p.currentPosition?.lon != c.currentPosition?.lon ||
          p.currentPosition?.horizontalAccuracyMeters !=
              c.currentPosition?.horizontalAccuracyMeters,
      builder: (context, state) {
        final position = state.currentPosition;
        if (position == null) return const SizedBox.shrink();
        return CircleLayer(
          circles: [
            CircleMarker(
              point: LatLng(position.lat, position.lon),
              radius: position.horizontalAccuracyMeters,
              useRadiusInMeter: true,
              color: MapUiStyles.gpsAccuracyFill,
              borderColor: MapUiStyles.gpsAccuracyOutline,
              borderStrokeWidth: 1.5,
            ),
          ],
        );
      },
    );
  }
}

/// Startpunkt der laufenden Aufzeichnung.
class _RecordingStartOverlay extends StatelessWidget {
  const _RecordingStartOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) => !identical(_recordingStart(p), _recordingStart(c)),
      builder: (context, state) {
        final start = _recordingStart(state);
        if (start == null) return const SizedBox.shrink();
        return MarkerLayer(
          markers: [
            Marker(
              point: LatLng(start.latitude, start.longitude),
              width: 10,
              height: 10,
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.black, width: 2),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Start- und Zielpin der geladenen Route.
class _RouteEndpointOverlay extends StatelessWidget {
  const _RouteEndpointOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) =>
      !identical(_routeEndpointPoints(p), _routeEndpointPoints(c)),
      builder: (context, state) {
        final points = _routeEndpointPoints(state);
        if (points.isEmpty) return const SizedBox.shrink();
        return MarkerLayer(
          markers: OverlayFactory.buildRouteEndpointMarkers(points),
        );
      },
    );
  }
}

class _OpponentPositionOverlay extends StatelessWidget {
  const _OpponentPositionOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      builder: (context, _) {
        final positions = TrackHandler().getNextOpponentPositions();
        if (positions.isEmpty) return const SizedBox.shrink();
        return MarkerLayer(
          markers: OverlayFactory.buildOpponentPositionMarkers(positions),
        );
      },
    );
  }
}

/// Wegpunkte. Solange sie ausgeblendet sind, löst kein Update einen Rebuild aus.
class _RouteWaypointOverlay extends StatelessWidget {
  const _RouteWaypointOverlay();

  @override
  Widget build(BuildContext context) {
    return BlocSelector<FlutterMapViewCubit, FlutterMapViewState, int>(
      selector: (state) => state.waypointRevision,
      builder: (context, _) => BlocBuilder<MapBloc, MapNavigationState>(
        buildWhen: (p, c) =>
        p.showRouteWaypoints != c.showRouteWaypoints ||
            (c.showRouteWaypoints &&
                (!identical(p.routeResult, c.routeResult) ||
                    !identical(
                      p.remainingLoadedRoutePoints,
                      c.remainingLoadedRoutePoints,
                    ) ||
                    !identical(p.recordedRoutePoints, c.recordedRoutePoints))),
        builder: (context, state) {
          if (!state.showRouteWaypoints) return const SizedBox.shrink();
          // Ohne Zwischenlisten: die Punkte werden nur durchlaufen.
          final loaded = state.loadedRoutePoints;
          final markers = OverlayFactory.buildRouteWaypointMarkers(
            loaded.followedBy(state.recordedRoutePoints),
            onTap: (waypoint) =>
                context.read<MapBloc>().add(WaypointSelected(waypoint)),
          );
          if (markers.isEmpty) return const SizedBox.shrink();
          return MarkerLayer(markers: markers);
        },
      ),
    );
  }
}

/// Aktuelle Position (Pfeil) bzw. beim Ansehen einer Route der gewählte Punkt.
/// Nur dieser Layer hört auf die Routenpunkt-Auswahl.
class _PositionMarkerOverlay extends StatelessWidget {
  const _PositionMarkerOverlay({required this.onRoutePointPointerMove});

  final ValueChanged<PointerMoveEvent> onRoutePointPointerMove;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (p, c) {
        if (_isReviewing(p) != _isReviewing(c)) return true;
        if (_isReviewing(c)) {
          return !identical(p.routeResult, c.routeResult) ||
              !identical(
                p.remainingLoadedRoutePoints,
                c.remainingLoadedRoutePoints,
              ) ||
              p.isRecording != c.isRecording ||
              p.showRecordedElevation != c.showRecordedElevation;
        }

        return p.currentPosition?.lat != c.currentPosition?.lat ||
            p.currentPosition?.lon != c.currentPosition?.lon ||
            p.currentPosition?.heading != c.currentPosition?.heading;
      },
      builder: (context, state) {
        if (_isReviewing(state)) {
          final points = state.loadedRoutePoints;
          return BlocSelector<FlutterMapViewCubit, FlutterMapViewState, int>(
            selector: (viewState) => viewState.selectedRoutePointIndex,
            builder: (context, index) {
              final selected =
              points[index.clamp(0, points.length - 1).toInt()];
              return MarkerLayer(
                markers: [
                  OverlayFactory._buildSelectedPointMarker(
                    selected,
                    onRoutePointPointerMove,
                  ),
                ],
              );
            },
          );
        }

        final position = state.currentPosition;
        if (position == null) return const SizedBox.shrink();
        return MarkerLayer(
          markers: [
            OverlayFactory._buildPositionArrowMarker(
              position.lat,
              position.lon,
              position.heading,
            ),
          ],
        );
      },
    );
  }
}

class _RouteDirectionSegment {
  const _RouteDirectionSegment({
    required this.start,
    required this.end,
    required this.length,
    required this.bearing,
  });

  final RoutePoint start;
  final RoutePoint end;
  final double length;
  final double bearing;
}

class _RouteEndpointPinPainter extends CustomPainter {
  const _RouteEndpointPinPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final pin = ui.Path()
      ..moveTo(centerX, size.height - 1)
      ..cubicTo(centerX - 2, size.height - 15, 11, 33, 11, 21)
      ..cubicTo(11, 10, 14, 3, centerX, 3)
      ..cubicTo(size.width - 14, 3, size.width - 11, 10, size.width - 11, 21)
      ..cubicTo(
        size.width - 11,
        33,
        centerX + 2,
        size.height - 15,
        centerX,
        size.height - 1,
      )
      ..close();

    canvas.drawShadow(pin, Colors.black.withValues(alpha: 0.35), 3, true);
    canvas.drawPath(pin, Paint()..color = color);
    canvas.drawPath(
      pin,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawCircle(Offset(centerX, 20), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_RouteEndpointPinPainter oldDelegate) =>
      color != oldDelegate.color;
}