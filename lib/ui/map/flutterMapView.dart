import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/state/mainbloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/ui/map/commonControlFunctions.dart';
import 'package:be_on_top/ui/map/overlayFactory.dart';
import 'package:be_on_top/ui/elevationProfilePage.dart';
import 'package:be_on_top/ui/map/waypointCreatePage.dart';
import 'package:be_on_top/ui/widgetfactory.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:intl/intl.dart';

import 'gpsMetric.dart';

class FlutterMapView extends StatefulWidget {
  const FlutterMapView({super.key});

  @override
  State<FlutterMapView> createState() => _FlutterMapViewState();
}

class _FlutterMapViewState extends State<FlutterMapView> {
  final MapController controller = MapController();
  final GlobalKey _mapKey = GlobalKey();
  bool _followPosition = true;
  bool _programmaticMove = false;
  int _selectedRoutePointIndex = 0;
  int? _selectedRouteId;

  void _selectNearestRoutePoint(MapNavigationState state, LatLng location) {
    final points = state.recordedRoutePoints;
    var nearestIndex = 0;
    var nearestDistance = double.infinity;
    for (var index = 0; index < points.length; index++) {
      final distance = Geolocator.distanceBetween(
        location.latitude,
        location.longitude,
        points[index].latitude,
        points[index].longitude,
      );
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = index;
      }
    }
    if (nearestIndex != _selectedRoutePointIndex) {
      setState(() => _selectedRoutePointIndex = nearestIndex);
    }
  }

  void _handleRoutePointPointerMove(
      MapNavigationState state,
      PointerMoveEvent event,
      ) {
    final renderObject = _mapKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox) return;
    final mapOffset = renderObject.globalToLocal(event.position);
    _selectNearestRoutePoint(
      state,
      controller.camera.screenOffsetToLatLng(mapOffset),
    );
  }

  void _centerOnMe(MapNavigationState state) {
    final position = state.currentPosition;
    if (position == null) return;
    _followPosition = true;
    _moveProgrammatically(LatLng(position.lat, position.lon), 16);
  }

  void _moveProgrammatically(LatLng center, double zoom) {
    _programmaticMove = true;
    controller.move(center, zoom);
    Future<void>.microtask(() => _programmaticMove = false);
  }

  void _zoomIn() {
    final camera = controller.camera;
    controller.move(camera.center, (camera.zoom + 1).clamp(3.0, 22.0));
  }

  void _zoomOut() {
    final camera = controller.camera;
    controller.move(camera.center, camera.zoom - 1);
  }

  void _onStateChanged(BuildContext context, MapNavigationState state) {
    if (state.routeResult?.id != _selectedRouteId) {
      _selectedRouteId = state.routeResult?.id;
      _selectedRoutePointIndex = 0;
    }
    if (!state.gpsAvailable) {
      context.read<MapBloc>().add(CheckGPSAvailable());
    } else if (state.status != MapStatus.tracking) {
      context.read<MapBloc>().add(StartGPSUpdate());
    } else if (_followPosition && !_programmaticMove) {
      _moveProgrammatically(
        LatLng(state.currentPosition!.lat, state.currentPosition!.lon),
        controller.camera.zoom,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MapBloc, MapNavigationState>(
      listenWhen: (previous, current) =>
      previous.gpsAvailable != current.gpsAvailable ||
          previous.status != current.status ||
          previous.routeResult?.id != current.routeResult?.id ||
          previous.currentPosition?.lat != current.currentPosition?.lat ||
          previous.currentPosition?.lon != current.currentPosition?.lon,
      listener: _onStateChanged,
      child: BlocBuilder<MapBloc, MapNavigationState>(
        builder: (context, state) {
          final position = state.currentPosition;
          if (position == null) {
            return WidgetFactory.createLoadingScreen('Warte auf GPS Signal...');
          }
          return Scaffold(
            body: Stack(
              children: [
                FlutterMap(
                  key: _mapKey,
                  mapController: controller,
                  options: MapOptions(
                    initialCenter: LatLng(position.lat, position.lon),
                    initialZoom: 16,
                    onMapEvent: (event) {
                      if (!_programmaticMove && event is MapEventMove) {
                        setState(() => _followPosition = false);
                      }
                    },
                  ),
                  children: OverlayFactory.createMapOverlays(
                    state: state,
                    selectedRoutePointIndex: _selectedRoutePointIndex,
                    onRoutePointPointerMove: (event) =>
                        _handleRoutePointPointerMove(state, event),
                  ),
                ),
                GpsInfoSheet(routePointIndex: _selectedRoutePointIndex),
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: _TopBar(state: state),
                ),
                Positioned(
                  right: 12,
                  bottom: 120,
                  child: _MapControls(
                    state: state,
                    onCenter: () => _centerOnMe(state),
                    onZoomIn: _zoomIn,
                    onZoomOut: _zoomOut,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Container(
              decoration: MapUiStyles.pillDecoration(color: MapUiStyles.panel),
              padding: MapUiStyles.pillPadding,
              child: _IconText(
                icon: Icons.circle,
                iconColor: MapUiStyles.accent,
                iconSize: 9,
                gap: 7,
                text: _formatElapsedTime(state.totalDuration),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Material(
              color: MapUiStyles.mapControlBackground,
              elevation: 3,
              shape: const RoundedRectangleBorder(
                borderRadius: MapUiStyles.pillRadius,
              ),
              clipBehavior: Clip.antiAlias,
              child: Padding(
                padding: MapUiStyles.pillPadding,
                child: _IconText(
                  icon: Icons.gps_fixed,
                  iconColor: state.gpsAvailable
                      ? MapUiStyles.accent
                      : MapUiStyles.mutedText,
                  iconSize: 16,
                  gap: 6,
                  text: _gpsStatusLabel(state),
                  style: MapUiStyles.statusText,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: MapUiStyles.pillDecoration(
            color: MapUiStyles.activityPill,
          ),
          padding: MapUiStyles.pillPadding,
          child: _IconText(
            icon: Icons.terrain,
            iconColor: Colors.black,
            iconSize: 16,
            gap: 6,
            text: CommonConrolFunctions.activityModelLabel(state.activityModel),
            style: MapUiStyles.statusText,
          ),
        ),
      ],
    );
  }
}

class _IconText extends StatelessWidget {
  const _IconText({
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    required this.gap,
    required this.text,
    required this.style,
  });

  final IconData icon;
  final Color iconColor;
  final double iconSize;
  final double gap;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: iconColor, size: iconSize),
        SizedBox(width: gap),
        Text(text, style: style),
      ],
    );
  }
}

class _MapControls extends StatelessWidget {
  const _MapControls({
    required this.state,
    required this.onCenter,
    required this.onZoomIn,
    required this.onZoomOut,
  });

  final MapNavigationState state;
  final VoidCallback onCenter;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingActionButton.small(
          heroTag: 'center_on_me',
          backgroundColor: MapUiStyles.accent,
          foregroundColor: Colors.black,
          onPressed: onCenter,
          child: const Icon(Icons.my_location),
        ),
        const SizedBox(height: 8),
        Material(
          color: MapUiStyles.mapControlBackground,
          elevation: 3,
          shape: const RoundedRectangleBorder(
            borderRadius: MapUiStyles.controlRadius,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Zoom in',
                onPressed: onZoomIn,
                icon: const Icon(Icons.add),
              ),
              const SizedBox(
                width: 24,
                child: Divider(height: 1, color: MapUiStyles.mapControlDivider),
              ),
              IconButton(
                tooltip: 'Zoom out',
                onPressed: onZoomOut,
                icon: const Icon(Icons.remove),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _ActionsSpeedDial(state: state),
      ],
    );
  }
}

class _ActionsSpeedDial extends StatelessWidget {
  const _ActionsSpeedDial({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    final position = state.currentPosition!;
    return SpeedDial(
      icon: Icons.add,
      activeIcon: Icons.close,
      backgroundColor: MapUiStyles.speedDial,
      foregroundColor: Colors.white,
      spacing: 8,
      spaceBetweenChildren: 8,
      direction: SpeedDialDirection.up,
      children: [
        if (state.isRecording && state.recordedRoutePoints.isNotEmpty)
          SpeedDialChild(
            child: const Icon(Icons.add_location_alt_outlined),
            label: Intl.message('Wegpunkt hinzufügen', name: 'addWaypoint'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => WaypointCreatePage(
                  routePoint: state.recordedRoutePoints.last,
                ),
              ),
            ),
          ),
        SpeedDialChild(
          child: const Icon(Icons.save_outlined),
          label: Intl.message('Karte offline speichern', name: 'saveMap'),
          onTap: () => context.read<MapBloc>().add(
            DownloadMapParts(3, 16, position.lat, position.lon),
          ),
        ),
        SpeedDialChild(
          child: Icon(
            Icons.fiber_manual_record,
            color: state.isRecording ? Colors.red : Colors.black,
            size: 32,
          ),
          label: state.isRecording
              ? Intl.message('Stop tracking', name: 'stopTracking')
              : Intl.message('Start tracking', name: 'startTracking'),
          onTap: () => _toggleRecording(context, state),
        ),
        SpeedDialChild(
          child: const Icon(Icons.delete_outline),
          label: Intl.message('Clear track', name: 'clearTrack'),
          onTap: () {},
        ),
      ],
    );
  }
}

Future<void> _toggleRecording(
    BuildContext context,
    MapNavigationState state,
    ) async {
  if (state.isRecording) {
    CommonConrolFunctions.stopRecording(context);
    return;
  }
  bool? demDownload = false;
  if (BasicConverter.convertIntToDemType(
    context.read<MainBloc>().state.config!.demType,
  ) ==
      DemDownloadType.ask) {
    demDownload = await WidgetFactory.showYesNoDialog(
      context,
      title: 'Höhenprofil...',
      message:
      'Sollen die Höhendaten heruntergeladen werden um die Genauigkeit zu erhöhen?',
    );
  }
  if (!context.mounted) return;
  CommonConrolFunctions.chooseActivityAndStartRecording(context, state.activityModel, demDownload,);
}

String _formatElapsedTime(int milliseconds) {
  final duration = Duration(milliseconds: milliseconds);
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

String _gpsStatusLabel(MapNavigationState state) {
  if (!state.gpsAvailable) return 'GPS unavailable';
  final accuracy = state.currentPosition?.horizontalAccuracyMeters;
  return accuracy != null && accuracy > 20 ? 'GPS weak' : 'GPS good';
}

String _formatDistance(double meters) {
  return meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.toStringAsFixed(0)} m';
}

/// Strecke, Auf- und Abstieg vom Start bis zum gewählten Routenpunkt.
(double, double, double) _routeProgress(List<RoutePoint> points, int index) {
  var distance = 0.0;
  var ascent = 0.0;
  var descent = 0.0;
  for (var i = 1; i <= index; i++) {
    final previous = points[i - 1];
    final point = points[i];
    distance += Geolocator.distanceBetween(
      previous.latitude,
      previous.longitude,
      point.latitude,
      point.longitude,
    );
    final altitudeDifference = point.altitude - previous.altitude;
    if (altitudeDifference > 0) {
      ascent += altitudeDifference;
    } else {
      descent -= altitudeDifference;
    }
  }
  return (distance, ascent, descent);
}

class GpsInfoSheet extends StatelessWidget {
  const GpsInfoSheet({required this.routePointIndex, super.key});

  final int routePointIndex;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.12,
      minChildSize: 0.12,
      maxChildSize: 0.38,
      snap: true,
      snapSizes: const [0.12, 0.38],
      builder: (context, scrollController) {
        return BlocBuilder<MapBloc, MapNavigationState>(
          builder: (context, state) {
            final routePoints = state.recordedRoutePoints;
            final reviewingRoute =
                state.isRouteLoaded &&
                    !state.isRecording &&
                    routePoints.isNotEmpty;
            final (distance, ascent, descent) = reviewingRoute
                ? _routeProgress(
              routePoints,
              routePointIndex.clamp(0, routePoints.length - 1),
            )
                : (
            state.routeStats.totalDistance,
            state.routeStats.totalAscent,
            state.routeStats.totalDescent,
            );
            return Material(
              elevation: 10,
              color: MapUiStyles.panel,
              borderRadius: MapUiStyles.pillRadius,
              clipBehavior: Clip.antiAlias,
              child: CustomScrollView(
                controller: scrollController,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          GpsMetric(
                            label: 'Distance',
                            value: _formatDistance(distance),
                          ),
                          GpsMetric(
                            label: 'Ascent',
                            value: '${ascent.toStringAsFixed(0)} m',
                            highlighted: true,
                          ),
                          GpsMetric(
                            label: 'Descent',
                            value: '${descent.toStringAsFixed(0)} m',
                            highlighted: true,
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 5, bottom: 3),
                      child: ElevationProfileControl(points: routePoints),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

