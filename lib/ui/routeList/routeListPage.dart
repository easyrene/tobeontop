import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/main/pageNavigationEvent.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeEvent.dart';
import 'package:be_on_top/state/route/routeState.dart';
import 'package:be_on_top/ui/appAction.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/routeList/routeSharePage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';

class RouteListPage extends StatelessWidget {
  const RouteListPage({super.key});

  static const int screenIndex = 4;
  static const String route = '/routeList';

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

  Widget _listStatus(RouteState state) {
    return state.state == RouteStatus.listLoaded
        ? Center(child: Text('Es sind noch keine Routen vorhanden.'))
        : WidgetFactory.createLoadingWidget();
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
                  label: 'Datei importieren',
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
                      ? Center(child: _listStatus(state))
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
                                  leading: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (route.id != 0)
                                        const Icon(
                                          Icons.save_outlined,
                                          size: 20,
                                        ),
                                      if (route.isOnline)
                                        const Icon(
                                          Icons.cloud_done_outlined,
                                          size: 20,
                                        ),
                                      if (route.id == 0 && !route.isOnline)
                                        const Icon(Icons.route),
                                    ],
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
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) =>
                                                RouteSharePage(route: route),
                                          ),
                                        );
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: AppAction.open,
                                        child: Text('Öffnen'),
                                      ),
                                      /*PopupMenuItem(
                                        value: AppAction.edit,
                                        child: Text('Bearbeiten'),
                                      ),*/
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
