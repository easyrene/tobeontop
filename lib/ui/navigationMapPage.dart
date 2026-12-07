import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
// mapsforge_flutter has no top-level `mapsforge_flutter.dart` barrel file.
// MapModel, MapModelHelper, MapsforgeView, MapPosition, TileView, and
// LabelView all live in the `mapsforge` library; overlay widgets like
// ZoomOverlay live in the separate `overlay` library. See the package's
// "Libraries" list on pub.dev if a class you need isn't in either.
import 'package:mapsforge_flutter/mapsforge.dart';
import 'package:mapsforge_flutter/overlay.dart';

/// Drop this page into a Navigator route, or wrap it in your own
/// BlocProvider higher up the tree if you'd rather share one bloc
/// instance across screens.
class NavigationMapPage extends StatelessWidget {
  const NavigationMapPage({super.key});

  static int screenIndex = 0;
  static String route = '/map';

  @override
  Widget build(BuildContext context) {

    return BlocProvider(
      create: (_) => MapBloc()..add(const MapStarted()),
      child: BlocListener<MapBloc, MapNavigationState>(
        /*listenWhen: (previousState, state) {
          return Scaffold();
        },*/
        listener: (context, state) {
        },
        child: BlocBuilder<MapBloc, MapNavigationState>(
          builder: (context, state) {
            return Scaffold();
          },
        ),
      ),
    );
      //const _NavigationMapView(),
  }
}

/*
class _NavigationMapView extends StatelessWidget {
  const _NavigationMapView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Navigation'),
        actions: [
          BlocBuilder<MapNavigationBloc, MapNavigationState>(
            buildWhen: (a, b) => a.renderMode != b.renderMode,
            builder: (context, state) {
              final isOffline = state.renderMode == RenderMode.offline;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isOffline ? Icons.cloud_off : Icons.cloud_done,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Switch(
                      value: isOffline,
                      onChanged: (value) => context
                          .read<MapNavigationBloc>()
                          .add(MapModeToggled(value)),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
      body: BlocConsumer<MapNavigationBloc, MapNavigationState>(
        listener: (context, state) {
          if (state.errorMessage != null) {
            ScaffoldMessenger.of(context)
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(state.errorMessage!)));
          }
        },
        builder: (context, state) {
          switch (state.loadStatus) {
            case MapLoadStatus.initial:
            case MapLoadStatus.loading:
              return const Center(child: CircularProgressIndicator());
            case MapLoadStatus.error:
              return _ErrorRetry(
                message: state.errorMessage ?? 'Something went wrong.',
                onRetry: () => context
                    .read<MapNavigationBloc>()
                    .add(const MapStarted()),
              );
            case MapLoadStatus.ready:
              return _MapReadyBody(state: state);
          }
        },
      ),
    );
  }
}*/

/*
class _MapReadyBody extends StatelessWidget {
  const _MapReadyBody({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    final mapModel = state.mapModel;
    if (mapModel == null) {
      return const Center(child: Text('Map model unavailable.'));
    }

    return Stack(
      children: [
        GestureDetector(
          onLongPressStart: (details) {
            // Placeholder: translate the tap into a lat/lon using your
            // MapModel's screen<->geo conversion (varies by mapsforge
            // version), then dispatch DestinationSelected. Wiring the
            // exact screen-to-coordinate call is left to you since it
            // depends on the ViewModel/MapModel API in your pinned
            // version — see doc/enhanced_usage in the mapsforge_flutter
            // repo for the current conversion helper.
          },
          child: MapsforgeView(mapModel: mapModel),
        ),
        Positioned(
          top: 12,
          right: 12,
          child: ZoomOverlay(mapModel: mapModel),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 16,
          child: _NavigationPanel(state: state),
        ),
      ],
    );
  }
}*/

/*
class _NavigationPanel extends StatelessWidget {
  const _NavigationPanel({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<MapNavigationBloc>();
    final route = state.route;

    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              state.currentPosition == null
                  ? 'Waiting for GPS fix…'
                  : 'Position: '
                  '${state.currentPosition!.latitude.toStringAsFixed(5)}, '
                  '${state.currentPosition!.longitude.toStringAsFixed(5)}'
                  '${state.currentPosition!.altitude != null ? ', ${state.currentPosition!.altitude!.toStringAsFixed(0)} m alt' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (state.destination != null)
              Text(
                'Destination: '
                    '${state.destination!.latitude.toStringAsFixed(5)}, '
                    '${state.destination!.longitude.toStringAsFixed(5)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            if (route != null) ...[
              const SizedBox(height: 6),
              Text(
                '${(route.distanceMeters / 1000).toStringAsFixed(1)} km · '
                    '${route.estimatedDuration.inMinutes} min'
                    '${route.isOfflineEstimate ? '  (offline estimate)' : ''}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (_elevationGain(route.points) != null)
                Text(
                  '↑ ${_elevationGain(route.points)!.toStringAsFixed(0)} m gain',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _pickSampleDestination(context),
                    child: const Text('Pick destination'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: state.destination == null
                        ? null
                        : () => state.isNavigating
                        ? bloc.add(const NavigationStopped())
                        : bloc.add(const NavigationStarted()),
                    child: Text(state.isNavigating ? 'Stop' : 'Navigate'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }*/

  /// Stand-in for real destination picking (search box, map long-press,
  /// place search API, etc). Wire this up to whatever input UX you want.
/*  void _pickSampleDestination(BuildContext context) {
    context.read<MapNavigationBloc>().add(
      DestinationSelected(RoutePoint.withoutAlt(48.2082, 16.3738)),
    );
  }*/

  /// Sums positive altitude deltas between consecutive points. Returns
  /// null if fewer than two points carry altitude data (e.g. an offline
  /// route where only the origin has a known altitude).
/*  double? _elevationGain(List<RoutePoint> points) {
    final withAltitude = points.where((p) => p.altitude != null).toList();
    if (withAltitude.length < 2) return null;

    var gain = 0.0;
    for (var i = 1; i < withAltitude.length; i++) {
      final delta = withAltitude[i].altitude! - withAltitude[i - 1].altitude!;
      if (delta > 0) gain += delta;
    }
    return gain;
  }
}*/

/*class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            ElevatedButton(onPressed: onRetry, child: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}*/