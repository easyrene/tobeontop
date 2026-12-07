import 'dart:io';

import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/businesslayer/routeLogic.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/main/pageNavigationEvent.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeEvent.dart';
import 'package:be_on_top/state/route/routeState.dart';
import 'package:be_on_top/ui/appAction.dart';
import 'package:be_on_top/ui/map/flutterMapView.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:share_plus/share_plus.dart';

class RouteListPage extends StatelessWidget {
  RouteListPage({super.key});

  static const int screenIndex = 5;
  static const String route = '/routeList';

  final RouteLogic _routeLogic = RouteLogic();

  void _openRoute(RouteResult route, BuildContext context) {
    context.read<MapBloc>().add(LoadRouteResult(route));
    context.read<MainBloc>().add(const PageNavigationEvent(0));
  }

  Future<bool?> _confirmDeleteRoute(RouteResult route, BuildContext context) {
    final canDeleteOnline = route.isOnline && route.onlineId != null;
    var deleteOnline = false;
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Route löschen'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Soll die Route wirklich gelöscht werden?'),
              if (canDeleteOnline)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Online'),
                  value: deleteOnline,
                  onChanged: (value) =>
                      setState(() => deleteOnline = value ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Nein'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(deleteOnline),
              child: const Text('Ja'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _requestDeleteRoute(
    RouteResult route,
    BuildContext context,
  ) async {
    final deleteOnline = await _confirmDeleteRoute(route, context);
    if (deleteOnline != null && context.mounted) {
      _deleteRoute(route, context, deleteOnline: deleteOnline);
    }
  }

  void _showOnlineOnlyDeleteMessage(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Diese Route ist nur online gespeichert. '
          'Aktiviere „Online“, um sie zu löschen.',
        ),
      ),
    );
  }

  void _deleteRoute(
    RouteResult route,
    BuildContext context, {
    required bool deleteOnline,
  }) {
    if (deleteOnline && route.onlineId != null) {
      context.read<RouteBloc>().add(
        DeleteTrack(route.onlineId!, localRoute: route),
      );
      return;
    }

    if (route.id == 0 && route.isOnline) {
      _showOnlineOnlyDeleteMessage(context);
      return;
    }

    if (route.id != 0) {
      BusinessRepository.get().deleteRouteResult(route);
    }
    context.read<RouteBloc>().add(const GetAllRouteResults());
  }

  Future<void> _exportRoute(RouteResult route, BuildContext context) async {
    try {
      final documentsDirectory = await getApplicationDocumentsDirectory();
      final baseName = route.name.trim().isEmpty ? 'route' : route.name.trim();
      final fileName = '${_routeLogic.safeFileName(baseName)}_${route.id}.gpx';
      final file = File('${documentsDirectory.path}/$fileName');
      await file.writeAsString(_routeLogic.createGpx(route));
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], text: 'Exported report'),
      );
    } on Exception catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('GPX-Export fehlgeschlagen: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<RouteBloc, RouteState>(
      /*listenWhen: (previousState, state) {
          return Scaffold();
        },*/
      listener: (context, state) {
        if (state.resultList.isEmpty &&
            state.state == RouteStatus.init &&
            state.state != RouteStatus.listLoaded) {
          context.read<RouteBloc>().add(GetAllRouteResults());
        }
        if (state.state == RouteStatus.importFailed &&
            state.errorMessage != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(state.errorMessage!)));
        }
        if ((state.state == RouteStatus.routeSaveFailed ||
                state.state == RouteStatus.routeDeleteFailed ||
                state.state == RouteStatus.listLoaded) &&
            state.errorMessage != null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(state.errorMessage!)));
        }
      },
      child: BlocBuilder<RouteBloc, RouteState>(
        builder: (context, state) {
          if (state.resultList.isEmpty &&
              state.state == RouteStatus.init &&
              state.state != RouteStatus.listLoaded) {
            context.read<RouteBloc>().add(GetAllRouteResults());
          }
          return Scaffold(
            floatingActionButton: SpeedDial(
              icon: Icons.add,
              activeIcon: Icons.close,
              backgroundColor: Colors.blue,
              foregroundColor: Colors.white,
              children: [
                SpeedDialChild(
                  child: const Icon(Icons.file_upload_outlined),
                  label: 'Importieren',
                  onTap: () =>
                      context.read<RouteBloc>().add(const ImportRoute()),
                ),
                SpeedDialChild(
                  child: const Icon(Icons.link),
                  label: 'Aus Zwischenablage importieren',
                  onTap: () => context.read<RouteBloc>().add(
                    const ImportRouteFromClipboard(),
                  ),
                ),
              ],
            ),
            body: Column(
              children: [
                if (state.state == RouteStatus.externalRouteImportFailed &&
                    state.errorMessage != null)
                  MaterialBanner(
                    content: Text(state.errorMessage!),
                    actions: [
                      TextButton(
                        onPressed: () => context.read<RouteBloc>().add(
                          const GetAllRouteResults(),
                        ),
                        child: const Text('OK'),
                      ),
                    ],
                  ),
                Expanded(
                  child: state.resultList.isEmpty
                      ? const Center(child: Text('Keine gespeicherten Routen'))
                      : ListView.separated(
                          padding: const EdgeInsets.all(12),
                          itemCount: state.resultList.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final route = state.resultList[index];
                            var deleteOnline = false;
                            return Dismissible(
                              key: ValueKey(
                                '${route.onlineId ?? route.id}:${state.updateCnt}',
                              ),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                ),
                                color: Colors.red,
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                ),
                              ),
                              confirmDismiss: (_) async {
                                final confirmation = await _confirmDeleteRoute(
                                  route,
                                  context,
                                );
                                if (!context.mounted) return false;
                                if (confirmation == null) return false;
                                if (route.id == 0 &&
                                    route.isOnline &&
                                    !confirmation) {
                                  _showOnlineOnlyDeleteMessage(context);
                                  return false;
                                }
                                deleteOnline = confirmation;
                                return true;
                              },
                              onDismissed: (_) {
                                _deleteRoute(
                                  route,
                                  context,
                                  deleteOnline: deleteOnline,
                                );
                              },
                              child: Card(
                                child: ListTile(
                                  leading: Icon(
                                    route.isOnline
                                        ? Icons.cloud_done_outlined
                                        : Icons.route,
                                  ),
                                  title: Text(
                                    route.name.isEmpty
                                        ? 'Unbenannte Route'
                                        : route.name,
                                  ),
                                  subtitle: Text(
                                    '${route.routePoints.length} Punkte${route.date == null ? '' : ' - ${DateFormat.yMd().add_Hm().format(route.date!)}'}',
                                  ),
                                  onTap: () => _openRoute(route, context),
                                  trailing: PopupMenuButton<AppAction>(
                                    onSelected: (action) {
                                      if (action == AppAction.open) {
                                        _openRoute(route, context);
                                      }
                                      if (action == AppAction.edit) {}
                                      if (action == AppAction.delete) {
                                        _requestDeleteRoute(route, context);
                                      }
                                      if (action == AppAction.export) {
                                        _exportRoute(route, context);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: AppAction.open,
                                        child: Text('Öffnen'),
                                      ),
                                      PopupMenuItem(
                                        value: AppAction.edit,
                                        child: Text('Bearbeiten'),
                                      ),
                                      PopupMenuItem(
                                        value: AppAction.delete,
                                        child: Text('Löschen'),
                                      ),
                                      PopupMenuItem(
                                        value: AppAction.export,
                                        child: Text('Route Teilen...'),
                                      ),
                                      PopupMenuItem(
                                        value: AppAction.versus,
                                        child: Text('Gegner hinzufügen...'),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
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
