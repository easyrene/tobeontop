import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

class WaypointInfoOverlay extends StatelessWidget {
  const WaypointInfoOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (previous, current) =>
          previous.selectedWaypoint != current.selectedWaypoint ||
          previous.selectedWaypointPhotoIndex !=
              current.selectedWaypointPhotoIndex ||
          !identical(
            previous.selectedWaypointPhotos,
            current.selectedWaypointPhotos,
          ) ||
          previous.waypointPhotoError != current.waypointPhotoError,
      builder: (context, state) {
        final waypoint = state.selectedWaypoint;
        if (waypoint == null) return const SizedBox.shrink();

        return Card(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          waypoint.name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Schließen',
                        onPressed: () => context.read<MapBloc>().add(
                          const WaypointInfoOverlayDismissed(),
                        ),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  if (waypoint.description.trim().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(waypoint.description),
                  ],
                  const SizedBox(height: 8),
                  if (state.waypointPhotoError case final error?)
                    Text(error)
                  else if (state.selectedWaypointPhotos.isEmpty)
                    const Text('Kein Foto vorhanden.')
                  else
                    SizedBox(
                      height: 170,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              state.selectedWaypointPhotos[state
                                  .selectedWaypointPhotoIndex],
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Center(
                                child: Icon(Icons.broken_image_outlined),
                              ),
                            ),
                            if (state.selectedWaypointPhotos.length > 1) ...[
                              Align(
                                alignment: Alignment.centerLeft,
                                child: IconButton.filledTonal(
                                  tooltip: 'Vorheriges Foto',
                                  onPressed: () => context.read<MapBloc>().add(
                                    const WaypointPhotoNavigationRequested(-1),
                                  ),
                                  icon: const Icon(Icons.chevron_left),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerRight,
                                child: IconButton.filledTonal(
                                  tooltip: 'Nächstes Foto',
                                  onPressed: () => context.read<MapBloc>().add(
                                    const WaypointPhotoNavigationRequested(1),
                                  ),
                                  icon: const Icon(Icons.chevron_right),
                                ),
                              ),
                              Positioned(
                                right: 8,
                                bottom: 8,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      '${state.selectedWaypointPhotoIndex + 1}'
                                      ' / ${state.selectedWaypointPhotos.length}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
