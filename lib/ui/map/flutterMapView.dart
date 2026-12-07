import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/businesslayer/speedCalculator.dart';
import 'package:be_on_top/datalayer/mapUrls.dart';
import 'package:be_on_top/datalayer/tileProvider.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/main/mainstate.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/ui/common/iconText.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/map/commonMapControlFunctions.dart';
import 'package:be_on_top/ui/map/overlayFactory.dart';
import 'package:be_on_top/ui/elevationProfilePage.dart';
import 'package:be_on_top/ui/map/waypointCreatePage.dart';
import 'package:be_on_top/ui/map/waypointInfoOverlay.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/state/map/trackingEngine.dart';
import 'package:be_on_top/state/activityProfile.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:intl/intl.dart';
import 'gpsMetric.dart';
import 'flutterMapViewCubit.dart';

enum MapGate { noGps, waiting, ready }

MapGate mapGateFor(MapNavigationState state) {
  if (state.isRouteLoaded && state.currentPosition != null) {
    return MapGate.ready;
  }
  if (!state.gpsAvailable) return MapGate.noGps;
  if (state.currentPosition == null || !state.gpsConsuming) {
    return MapGate.waiting;
  }
  return MapGate.ready;
}

List<RoutePoint> elevationProfilePointsFor(MapNavigationState state) =>
    state.isRecording
    ? state.recordedRoutePoints
    : state.remainingLoadedRoutePoints;

class FlutterMapView extends StatelessWidget with WidgetsBindingObserver {
  const FlutterMapView({super.key});

  @override
  Widget build(BuildContext context) {
    final mapBloc = context.read<MapBloc>();
    final mainBloc = context.read<MainBloc>();
    return BlocProvider(
      lazy: false,
      create: (_) {
        final cubit = FlutterMapViewCubit(
          mapBloc: mapBloc,
          initialState: mapBloc.state,
        );
        if (mapBloc.state.gpsAvailable) {
          if (!mapBloc.state.gpsConsuming) mapBloc.add(StartGPSUpdate());
        } else {
          mapBloc.add(CheckGPSAvailable());
        }

        final showRouteWaypoints = mainBloc.state.config?.showRouteWaypoints;
        if (showRouteWaypoints != null) {
          mapBloc.add(RouteWaypointsVisibilityChanged(showRouteWaypoints));
        }
        return cubit;
      },
      child: const _FlutterMapViewBody(),
    );
  }
}

class _FlutterMapViewBody extends StatelessWidget {
  const _FlutterMapViewBody();

  static String _tileUrlFor(MainState mainState) {
    final config = mainState.config;
    if (config == null) return MapUrls.beOnTopMap;
    return MapUrls.urlFor(
      MapSource.values[config.mapType
          .clamp(0, MapSource.values.length - 1)
          .toInt()],
      customUrl: config.customMapUrl,
    );
  }

  void _onStateChanged(BuildContext context, MapNavigationState state) {
    final viewCubit = context.read<FlutterMapViewCubit>();
    viewCubit.onMapStateChanged(state);

    if (mapGateFor(state) != MapGate.ready) {
      viewCubit.setMapAttached(false);
    }

    if (!state.gpsAvailable) {
      context.read<MapBloc>().add(CheckGPSAvailable());
    } else if (state.status != MapStatus.tracking || !state.gpsConsuming) {
      context.read<MapBloc>().add(StartGPSUpdate());
    }
  }

  Future<void> _addWaypoint(BuildContext context) async {
    final points = context.read<MapBloc>().state.recordedRoutePoints;
    if (points.isEmpty) return;
    final waypoint = await Navigator.of(context).push<Waypoint>(
      MaterialPageRoute<Waypoint>(
        builder: (_) => WaypointCreatePage(routePoint: points.last),
      ),
    );
    if (waypoint != null && context.mounted) {
      context.read<FlutterMapViewCubit>().waypointCreated();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MapBloc, MapNavigationState>(
      listenWhen: (previous, current) =>
          previous.gpsAvailable != current.gpsAvailable ||
          previous.gpsConsuming != current.gpsConsuming ||
          previous.status != current.status ||
          previous.routeResult?.id != current.routeResult?.id ||
          !identical(previous.routeResult, current.routeResult) ||
          !identical(
            previous.remainingLoadedRoutePoints,
            current.remainingLoadedRoutePoints,
          ) ||
          previous.mapReady != current.mapReady ||
          previous.currentPosition?.lat != current.currentPosition?.lat ||
          previous.currentPosition?.lon != current.currentPosition?.lon,
      listener: _onStateChanged,
      child: BlocListener<MainBloc, MainState>(
        listenWhen: (previous, current) =>
            previous.config?.showRouteWaypoints !=
            current.config?.showRouteWaypoints,
        listener: (context, mainState) {
          final show = mainState.config?.showRouteWaypoints;
          if (show != null) {
            context.read<MapBloc>().add(RouteWaypointsVisibilityChanged(show));
          }
        },
        child: BlocSelector<MapBloc, MapNavigationState, MapGate>(
          selector: mapGateFor,
          builder: (context, gate) {
            switch (gate) {
              case MapGate.noGps:
                return WidgetFactory.createFailureScreen(
                  'Die Karte ist ohne Zugriff auf das GPS nicht verfügbar.',
                );
              case MapGate.waiting:
                return WidgetFactory.createLoadingScreen(
                  'Warte auf GPS Signal...',
                );
              case MapGate.ready:
                return _buildMapScreen(context);
            }
          },
        ),
      ),
    );
  }

  Widget _buildMapScreen(BuildContext context) {
    final mapState = context.read<MapBloc>().state;
    final routePoints = mapState.routeResult?.routePoints;
    final routeStart =
        mapState.isRouteLoaded &&
            !mapState.isRecording &&
            routePoints != null &&
            routePoints.isNotEmpty
        ? routePoints.first
        : null;
    final start = routeStart == null
        ? LatLng(mapState.currentPosition!.lat, mapState.currentPosition!.lon)
        : LatLng(routeStart.latitude, routeStart.longitude);
    final viewCubit = context.read<FlutterMapViewCubit>();
    return Scaffold(
      body: Stack(
        children: [
          BlocSelector<MainBloc, MainState, String>(
            selector: _tileUrlFor,
            builder: (context, tileUrlTemplate) => FlutterMap(
              key: viewCubit.mapKey,
              mapController: viewCubit.controller,
              options: MapOptions(
                initialCenter: start,
                initialZoom: routeStart == null
                    ? 16
                    : FlutterMapViewCubit.routeReviewZoom,
                onMapReady: viewCubit.onMapReady,
                onMapEvent: (event) {
                  if (event is MapEventMove &&
                      (event.source == MapEventSource.onDrag ||
                          event.source == MapEventSource.onMultiFinger)) {
                    context.read<FlutterMapViewCubit>().setFollowing(false);
                  }
                },
              ),
              children: OverlayFactory.createMapOverlays(
                tileUrlTemplate: tileUrlTemplate,
                tileLayer: context.read<MapBloc>().tileProvider.createLayer(
                  urlTemplate: tileUrlTemplate,
                ),
                onRoutePointPointerMove: viewCubit.handleRoutePointPointerMove,
              ),
            ),
          ),
          const GpsInfoSheet(),
          const Positioned(top: 12, left: 12, right: 12, child: _TopBar()),
          const Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: WaypointInfoOverlay(),
          ),
          Positioned(
            right: 12,
            bottom: 120,
            child: _MapControls(
              onCenter: viewCubit.centerOnMe,
              onZoomIn: viewCubit.zoomIn,
              onZoomOut: viewCubit.zoomOut,
              onToggleRouteWaypoints: viewCubit.toggleRouteWaypoints,
              onAddWaypoint: () => _addWaypoint(context),
            ),
          ),
          const Positioned(left: 12, top: 64, child: _TileSourceIndicator()),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Obere Leiste
// -----------------------------------------------------------------------------

class _TopBar extends StatelessWidget {
  const _TopBar();

  @override
  Widget build(BuildContext context) {
    final activityModel = context.select((MapBloc b) => b.state.activityModel);
    final totalDuration = context.select((MapBloc b) => b.state.totalDuration);
    final gpsAvailable = context.select((MapBloc b) => b.state.gpsAvailable);
    final accuracy = context.select(
      (MapBloc b) => b.state.currentPosition?.horizontalAccuracyMeters,
    );

    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Expanded(
                child: Container(
                  decoration: MapUiStyles.pillDecoration(
                    color: MapUiStyles.activityPill,
                  ),
                  padding: MapUiStyles.pillPadding,
                  child: Row(
                    children: [
                      const Icon(Icons.terrain, color: Colors.black, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          CommonMapConrolFunctions.activityModelLabel(
                            activityModel,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: MapUiStyles.statusText,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                decoration: MapUiStyles.pillDecoration(
                  color: MapUiStyles.panel,
                ),
                padding: MapUiStyles.pillPadding,
                child: IconText(
                  icon: Icons.circle,
                  iconColor: MapUiStyles.accent,
                  iconSize: 9,
                  gap: 7,
                  text: _formatElapsedTime(totalDuration),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Material(
          color: MapUiStyles.mapControlBackground,
          elevation: 3,
          shape: const RoundedRectangleBorder(
            borderRadius: MapUiStyles.pillRadius,
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: MapUiStyles.pillPadding,
            child: IconText(
              icon: Icons.gps_fixed,
              iconColor: gpsAvailable
                  ? MapUiStyles.accent
                  : MapUiStyles.mutedText,
              iconSize: 16,
              gap: 6,
              text: _gpsStatusLabel(gpsAvailable, accuracy),
              style: MapUiStyles.statusText,
            ),
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Karten-Buttons
// -----------------------------------------------------------------------------

class _MapControls extends StatelessWidget {
  const _MapControls({
    required this.onCenter,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onToggleRouteWaypoints,
    required this.onAddWaypoint,
  });

  final VoidCallback onCenter;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onToggleRouteWaypoints;
  final VoidCallback onAddWaypoint;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BlocSelector<FlutterMapViewCubit, FlutterMapViewState, bool>(
          selector: (state) => state.following,
          builder: (context, isFollowing) => FloatingActionButton.small(
            heroTag: 'center_on_me',
            backgroundColor: isFollowing ? MapUiStyles.accent : Colors.white,
            foregroundColor: Colors.black,
            onPressed: onCenter,
            child: Icon(
              isFollowing ? Icons.my_location : Icons.location_searching,
            ),
          ),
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
        _ActionsSpeedDial(
          onToggleRouteWaypoints: onToggleRouteWaypoints,
          onAddWaypoint: onAddWaypoint,
        ),
      ],
    );
  }
}

class _ActionsSpeedDial extends StatelessWidget {
  const _ActionsSpeedDial({
    required this.onToggleRouteWaypoints,
    required this.onAddWaypoint,
  });

  final VoidCallback onToggleRouteWaypoints;
  final VoidCallback onAddWaypoint;

  @override
  Widget build(BuildContext context) {
    // Nur die drei Werte, die das Menü wirklich anzeigt.
    final isRecording = context.select((MapBloc b) => b.state.isRecording);
    final hasRecordedPoints = context.select(
      (MapBloc b) => b.state.recordedRoutePoints.isNotEmpty,
    );
    final showRouteWaypoints = context.select(
      (MapBloc b) => b.state.showRouteWaypoints,
    );

    return SpeedDial(
      icon: Icons.add,
      activeIcon: Icons.close,
      backgroundColor: MapUiStyles.speedDial,
      foregroundColor: Colors.white,
      spacing: 8,
      spaceBetweenChildren: 8,
      direction: SpeedDialDirection.up,
      children: [
        if (isRecording && hasRecordedPoints)
          SpeedDialChild(
            child: const Icon(Icons.add_location_alt_outlined),
            label: Intl.message('Wegpunkt hinzufügen', name: 'addWaypoint'),
            onTap: onAddWaypoint,
          ),
        SpeedDialChild(
          child: Icon(
            showRouteWaypoints ? Icons.location_on : Icons.location_off,
          ),
          label: showRouteWaypoints
              ? Intl.message(
                  'Routen-Wegpunkte ausblenden',
                  name: 'hideRouteWaypoints',
                )
              : Intl.message(
                  'Routen-Wegpunkte anzeigen',
                  name: 'showRouteWaypoints',
                ),
          onTap: onToggleRouteWaypoints,
        ),
        SpeedDialChild(
          child: const Icon(Icons.save_outlined),
          label: Intl.message('Karte offline speichern', name: 'saveMap'),
          onTap: () {
            final bloc = context.read<MapBloc>();
            final position = bloc.state.currentPosition;
            if (position == null) return;
            final config = context.read<MainBloc>().state.config;
            final urlTemplate = config == null
                ? MapUrls.beOnTopMap
                : MapUrls.urlFor(
                    MapSource.values[config.mapType
                        .clamp(0, MapSource.values.length - 1)
                        .toInt()],
                    customUrl: config.customMapUrl,
                  );
            bloc.add(
              DownloadMapParts(
                3,
                16,
                position.lat,
                position.lon,
                urlTemplate: urlTemplate,
              ),
            );
          },
        ),
        SpeedDialChild(
          child: Icon(
            Icons.fiber_manual_record,
            color: isRecording ? Colors.red : Colors.black,
            size: 32,
          ),
          label: isRecording
              ? Intl.message('Stop tracking', name: 'stopTracking')
              : Intl.message('Start tracking', name: 'startTracking'),
          onTap: () => _toggleRecording(context),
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

Future<void> _toggleRecording(BuildContext context) async {
  final mapState = context.read<MapBloc>().state;
  if (mapState.isRecording) {
    CommonMapConrolFunctions.stopRecording(context);
    return;
  }
  bool? demDownload = false;
  final config = context.read<MainBloc>().state.config!;
  // Nur nachfragen, wenn Höhendaten überhaupt heruntergeladen werden dürfen.
  if (config.demDownload &&
      BasicConverter.convertIntToDemType(config.demType) ==
          DemDownloadType.ask) {
    demDownload = await WidgetFactory.showYesNoDialog(
      context,
      title: 'Höhenprofil...',
      message:
          'Sollen die Höhendaten heruntergeladen werden um die Genauigkeit zu erhöhen?',
    );
  }
  if (!context.mounted) return;
  CommonMapConrolFunctions.chooseActivityAndStartRecording(
    context,
    mapState.activityModel,
    demDownload,
  );
}

String _formatElapsedTime(int milliseconds) {
  final duration = Duration(milliseconds: milliseconds);
  final hours = duration.inHours.toString().padLeft(2, '0');
  final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$hours:$minutes:$seconds';
}

String _gpsStatusLabel(bool gpsAvailable, double? accuracyMeters) {
  if (!gpsAvailable) return 'GPS unavailable';
  return accuracyMeters != null && accuracyMeters > 20
      ? 'GPS weak'
      : 'GPS good';
}

String _formatDistance(double meters) {
  return meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(1)} km'
      : '${meters.toStringAsFixed(0)} m';
}

// -----------------------------------------------------------------------------
// Info-Sheet
// -----------------------------------------------------------------------------

/// Kumulierte Strecke, Auf- und Abstieg je Routenpunkt. Wird einmal pro
/// Punkteliste berechnet; die Auswahl eines Punktes ist danach ein Array-Zugriff
/// statt einer Schleife über den halben Track.
class _RouteProgressTable {
  _RouteProgressTable(List<RoutePoint> points, ActivityProfile profile)
    : distance = List<double>.filled(points.length, 0.0),
      elevation = RouteElevationProgress(points, profile: profile) {
    for (var i = 1; i < points.length; i++) {
      final previous = points[i - 1];
      final point = points[i];
      distance[i] =
          distance[i - 1] +
          Geolocator.distanceBetween(
            previous.latitude,
            previous.longitude,
            point.latitude,
            point.longitude,
          );
    }
  }

  final List<double> distance;
  final RouteElevationProgress elevation;

  List<double> get ascent => elevation.ascent;
  List<double> get descent => elevation.descent;
}

class GpsInfoSheet extends StatelessWidget {
  const GpsInfoSheet({super.key});
  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.18,
      minChildSize: 0.06,
      maxChildSize: 0.38,
      snap: true,
      snapSizes: const [0.06, 0.18, 0.38],
      // Dieser Builder läuft bei jedem Ziehen des Sheets. Deshalb enthält er
      // keine Bloc-Builder und keine Berechnungen: Die Inhalte sind eigene
      // Widgets, die nur auf ihre Daten hören (das Höhenprofil ist `const`
      // und wird beim Ziehen gar nicht neu gebaut).
      builder: (context, scrollController) {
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
                  child: const _GpsMetrics(),
                ),
              ),
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: EdgeInsets.only(top: 5, bottom: 3),
                  child: _ElevationSection(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ElevationSection extends StatelessWidget {
  const _ElevationSection();

  @override
  Widget build(BuildContext context) {
    return BlocSelector<MapBloc, MapNavigationState, List<RoutePoint>>(
      selector: elevationProfilePointsFor,
      builder: (context, points) => ElevationProfileControl(points: points),
    );
  }
}

class _GpsMetrics extends StatefulWidget {
  const _GpsMetrics();

  @override
  State<_GpsMetrics> createState() => _GpsMetricsState();
}

class _GpsMetricsState extends State<_GpsMetrics> {
  List<RoutePoint>? _tablePoints;
  ActivityProfile? _tableProfile;
  _RouteProgressTable? _table;

  _RouteProgressTable _tableFor(
    List<RoutePoint> points,
    ActivityProfile profile,
  ) {
    if (!identical(points, _tablePoints) || profile != _tableProfile) {
      _tablePoints = points;
      _tableProfile = profile;
      _table = _RouteProgressTable(points, profile);
    }
    return _table!;
  }

  Widget _row(
    double distance,
    double ascent,
    double descent, {
    required double? speedMps,
    required double? altitude,
    required bool showRouteStats,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            GpsMetric(
              label: 'Geschwindigkeit',
              value: speedMps == null
                  ? '--'
                  : '${SpeedCalculator.toKmh(speedMps).toStringAsFixed(1)} km/h',
              highlighted: true,
            ),
            GpsMetric(
              label: 'Höhe',
              value: altitude == null ? '--' : '${altitude.toStringAsFixed(0)} m',
              highlighted: true,
            ),
          ],
        ),
        if (showRouteStats) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              GpsMetric(label: 'Strecke', value: _formatDistance(distance)),
              GpsMetric(
                label: 'Bergauf',
                value: '${ascent.toStringAsFixed(0)} m',
              ),
              GpsMetric(
                label: 'Bergab',
                value: '${descent.toStringAsFixed(0)} m',
              ),
            ],
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      // Nur neu bauen, wenn sich etwas ändert, das hier angezeigt wird.
      buildWhen: (p, c) =>
          !identical(
            p.remainingLoadedRoutePoints,
            c.remainingLoadedRoutePoints,
          ) ||
          p.isRouteLoaded != c.isRouteLoaded ||
          p.isRecording != c.isRecording ||
          p.activityModel != c.activityModel ||
          p.currentPosition?.speedMps != c.currentPosition?.speedMps ||
          p.currentPosition?.alt != c.currentPosition?.alt ||
          p.routeStats.totalDistance != c.routeStats.totalDistance ||
          p.routeStats.totalAscent != c.routeStats.totalAscent ||
          p.routeStats.totalDescent != c.routeStats.totalDescent,
      builder: (context, state) {
        final position = state.currentPosition;
        final routePoints = state.remainingLoadedRoutePoints;
        final reviewingRoute =
            state.isRouteLoaded && !state.isRecording && routePoints.isNotEmpty;

        if (!reviewingRoute) {
          return _row(
            state.routeStats.totalDistance,
            state.routeStats.totalAscent,
            state.routeStats.totalDescent,
            speedMps: position?.speedMps,
            altitude: position?.alt,
            showRouteStats: state.isRecording,
          );
        }

        final table = _tableFor(
          routePoints,
          ActivityProfile.of(state.activityModel),
        );
        return BlocSelector<FlutterMapViewCubit, FlutterMapViewState, int>(
          selector: (viewState) => viewState.selectedRoutePointIndex,
          builder: (context, index) {
            final i = index.clamp(0, routePoints.length - 1);
            return _row(
              table.distance[i],
              table.ascent[i],
              table.descent[i],
              speedMps: position?.speedMps,
              altitude: position?.alt,
              showRouteStats: state.isRecording,
            );
          },
        );
      },
    );
  }
}

class _TileSourceIndicator extends StatelessWidget {
  const _TileSourceIndicator();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TileSource?>(
      valueListenable: context.read<MapBloc>().tileProvider.tileSource,
      builder: (context, tileSource, _) {
        final icon = switch (tileSource) {
          TileSource.cache => Icons.cloud_off,
          TileSource.online => Icons.cloud_done,
          TileSource.unavailable => Icons.cloud_off,
          null => Icons.cloud_queue,
        };
        final color = switch (tileSource) {
          TileSource.cache => Colors.black,
          TileSource.online => Colors.blue,
          TileSource.unavailable => Colors.red,
          null => Colors.grey,
        };
        final message = switch (tileSource) {
          TileSource.cache => 'Letzte Kartenkachel aus dem Cache geladen',
          TileSource.online => 'Letzte Kartenkachel aus dem Internet geladen',
          TileSource.unavailable =>
            'Letzte Kartenkachel weder im Cache noch online verfügbar',
          null => 'Kartenkacheln werden geladen',
        };

        return Tooltip(
          message: message,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(shape: BoxShape.circle),
            child: Transform.translate(
              offset: const Offset(0, 3),
              child: Icon(icon, color: color, size: 22),
            ),
          ),
        );
      },
    );
  }
}
