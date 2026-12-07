import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'flutterMapView.dart';
import 'mapsforgeMapView.dart';

class MapPage extends StatelessWidget {

  static int screenIndex = 1;

  @override
  Widget build(BuildContext context) {
    return BlocListener<MapBloc, MapNavigationState>(
        listener: (context, state) {
          if (!state.gpsAvailable) {
            context.read<MapBloc>().add(CheckGPSAvailable());
          }
          else if (state.gpsAvailable && state.status != MapStatus.tracking) {
            context.read<MapBloc>().add(StartGPSUpdate());
          }
        }, child:
    BlocBuilder<MapBloc, MapNavigationState>(
        builder: (context, state) {
          return Scaffold(
            appBar: AppBar(
              title: const Text('Map'),
              actions: [
                BlocBuilder<MapBloc, MapNavigationState>(
                  buildWhen: (a, b) => a.renderMode != b.renderMode,
                  builder: (context, state) =>
                      IconButton(
                        tooltip: state.renderMode == RenderMode.online
                            ? 'Zu Offline wechseln'
                            : 'Zu Online wechseln',
                        icon: Icon(
                          state.renderMode == RenderMode.online
                              ? Icons.cloud_outlined
                              : Icons.cloud_off,
                        ),
                        onPressed: () =>
                            context.read<MapBloc>().add(
                              RenderModeChanged(
                                state.renderMode == RenderMode.online
                                    ? RenderMode.offline
                                    : RenderMode.online,
                              ),
                            ),
                      ),
                ),
              ],
            ),
            body: Column(
              children: [
                const _EngineSwitcher(),
                Expanded(
                  child: BlocBuilder<MapBloc, MapNavigationState>(
                    buildWhen: (a, b) =>
                    a.engine != b.engine || a.renderMode != b.renderMode,
                    builder: (context, state) {
                      return state.engine == MapEngine.flutterMap
                          ? FlutterMapView()
                          : MapsforgeMapView(
                        // TODO: echten Pfad zu deiner .map-Datei einsetzen,
                        // z. B. über getApplicationDocumentsDirectory().
                        offlineMapFilePath:
                        '/pfad/zu/deiner/data/deine-region.map',
                      );
                    },
                  ),
                ),
                const _OfflineDownloadBar(),
              ],
            ),
          );
        }));
  }
}

class _EngineSwitcher extends StatelessWidget {
  const _EngineSwitcher();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (a, b) => a.engine != b.engine,
      builder: (context, state) => Padding(
        padding: const EdgeInsets.all(8.0),
        child: SegmentedButton<MapEngine>(
          segments: const [
            ButtonSegment(
              value: MapEngine.flutterMap,
              label: Text('flutter_map'),
              icon: Icon(Icons.map_outlined),
            ),
            ButtonSegment(
              value: MapEngine.mapsForge,
              label: Text('mapsforge_flutter'),
              icon: Icon(Icons.terrain_outlined),
            ),
          ],
          selected: {state.engine},
          onSelectionChanged: (selection) =>
              context.read<MapBloc>().add(EngineChanged(selection.first)),
        ),
      ),
    );
  }
}

/// Nur sichtbar bei flutter_map + offline: Download-Button + Fortschritt.
/// mapsforge_flutter/offline braucht kein Bulk-Download-UI, da es direkt aus
/// einer lokal abgelegten .map-Datei liest statt Tiles herunterzuladen.
class _OfflineDownloadBar extends StatelessWidget {
  const _OfflineDownloadBar();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      builder: (context, state) {
        final show = state.engine == MapEngine.flutterMap &&
            state.renderMode == RenderMode.offline;
        if (!show) return const SizedBox.shrink();

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (state.dlStatus == DownloadStatus.running) ...[
                  LinearProgressIndicator(
                    value:
                    state.downloadProgress == 0 ? null : state.downloadProgress,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '1 / 1 Tiles',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                ],
                if (state.dlStatus == DownloadStatus.failed) ...[
                  Text(
                    'Download fehlgeschlagen: ${state.errorMessage}',
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        icon: const Icon(Icons.download_outlined),
                        label:
                        const Text('Sichtbaren Bereich offline speichern'),
                        onPressed: state.dlStatus == DownloadStatus.running
                            ? null
                            : null/*() => context.read<MapBloc>().add(
                          OfflineDownloadRequested(
                            // TODO: statt fest verdrahteter Bounds die
                            // tatsächlich sichtbaren Kartengrenzen
                            // nehmen (z. B. über einen MapController,
                            // den du dir aus FlutterMapView nach oben
                            // reichst).
                            bounds: LatLngBounds(
                              const LatLng(48.10, 16.20),
                              const LatLng(48.30, 16.55),
                            ),
                            minZoom: 10,
                            maxZoom: 16,
                          ),
                        ),*/
                      ),
                    ),
                    if (state.dlStatus == DownloadStatus.running) ...[
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.cancel_outlined),
                        onPressed: null/*() => context
                            .read<MapBloc>()
                            .add(const OfflineDownloadCancelled()),*/
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}