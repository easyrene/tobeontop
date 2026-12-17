import 'package:be_on_top/state/auth/authEvent.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/main/mainstate.dart';
import 'package:be_on_top/state/main/pageNavigationEvent.dart';
import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/ui/common/constants.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/navigation/navigation.dart';
import 'package:be_on_top/ui/main/startupPage.dart';
import 'package:be_on_top/ui/map/commonMapControlFunctions.dart';
import 'package:be_on_top/ui/map/mappage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';

class MainPage extends StatelessWidget {
  MainPage({super.key});

  bool _exitDialogOpen = false;

  void handleScreenChanged(int selectedScreen, BuildContext context) {
    context.read<MainBloc>().add(PageNavigationEvent(selectedScreen));
    Navigator.pop(context);
  }

  void handleLogout(BuildContext context) {
    final authBloc = context.read<AuthBloc>();
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    Navigator.of(context).pop();
    authBloc.add(const AuthLoggedOut());
    rootNavigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const StartupPage()),
      (route) => false,
    );
  }

  Widget? getTitle(int screenIndex) {
    if (screenIndex == 1) {
      return Text("Statistik");
    } else if (screenIndex == 2) {
      return Text('Höhenprofil');
    } else if (screenIndex == 5) {
      return Text('Routen');
    } else if (screenIndex == 7) {
      return Text("Einstellungen");
    } else {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<MainBloc, MainState>(
      listener: (context, state) {},
      child: BlocBuilder<MainBloc, MainState>(
        builder: (context, state) {
          return PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, result) {
              if (!didPop) _confirmExit(context);
            },
            child: Scaffold(
              extendBodyBehindAppBar: state.index == MapPage.screenIndex,
              appBar: AppBar(
                elevation: 0,
                scrolledUnderElevation:
                    0, // Material 3: no tint when content scrolls under
                surfaceTintColor: Colors.transparent,
                title: getTitle(state.index), // icons only, no title
                titleTextStyle: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w500,
                ),
                systemOverlayStyle: SystemUiOverlayStyle.light,
                backgroundColor: state.index == MapPage.screenIndex
                    ? Colors.transparent
                    : appbarColorBlau,
                leading: Builder(
                  builder: (context) {
                    return IconButton(
                      icon: Icon(
                        Icons.menu,
                        color: state.index == MapPage.screenIndex
                            ? Colors.black
                            : Colors.white,
                      ),
                      onPressed: () {
                        Scaffold.of(context).openDrawer();
                      },
                    );
                  },
                ),
                actions: [
                  IconButton(
                    icon: Icon(
                      Icons.exit_to_app,
                      color: state.index == MapPage.screenIndex
                          ? Colors.black
                          : Colors.white,
                    ),
                    tooltip: 'Exit',
                    onPressed: () => _confirmExit(context),
                  ),
                ],
              ),
              body: Stack(
                children: [
                  BlocBuilder<MainBloc, MainState>(
                    builder: (context, state) {
                      return Navigation.navigate(state.index, context);
                    },
                  ),
                  const Positioned(
                    right: 12,
                    top: 64,
                    child: _AppBarDownloadIndicator(),
                  ),
                ],
              ),
              drawer: WidgetFactory.createDrawer(
                context.read<MainBloc>().state.index,
                context,
                handleScreenChanged,
                handleLogout: () => handleLogout(context),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmExit(BuildContext context) async {
    if (_exitDialogOpen) return;
    _exitDialogOpen = true;

    final mapBloc = context.read<MapBloc>();
    if (mapBloc.state.recordedRoutePoints.isNotEmpty &&
        !mapBloc.state.isSavedRecordingDisplayed) {
      final routeAction = await showDialog<_ExitRouteAction>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Ungesicherte Route'),
            content: const Text(
              'Soll die ungesicherte Route vor dem Beenden gespeichert werden?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Abbrechen'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_ExitRouteAction.discard),
                child: const Text('Nicht speichern'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(_ExitRouteAction.save),
                child: const Text('Speichern'),
              ),
            ],
          );
        },
      );

      if (!context.mounted || routeAction == null) {
        _exitDialogOpen = false;
        return;
      }

      final routeChanged = mapBloc.stream.firstWhere(
        (state) =>
            state.isSavedRecordingDisplayed ||
            state.recordedRoutePoints.isEmpty,
      );
      if (routeAction == _ExitRouteAction.save) {
        final isAuthenticated = context.read<AuthBloc>().state.isAuthenticated;
        var routeName = '';
        var saveOnline = isAuthenticated ? true : false;
        var saveOffline = true;
        final saveRequest = await showDialog<(String, bool, bool)>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Route speichern'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(labelText: 'Name'),
                    onChanged: (value) => setDialogState(() {
                      routeName = value;
                    }),
                    onSubmitted: (value) {
                      if (value.trim().isNotEmpty &&
                          (saveOnline || saveOffline)) {
                        Navigator.of(
                          dialogContext,
                        ).pop((value, saveOnline, saveOffline));
                      }
                    },
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Offline'),
                    value: saveOffline,
                    onChanged: (value) => setDialogState(() {
                      saveOffline = value ?? false;
                    }),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      isAuthenticated
                          ? 'Online'
                          : 'Online (Anmeldung erforderlich)',
                    ),
                    value: saveOnline,
                    enabled: isAuthenticated,
                    onChanged: isAuthenticated
                        ? (value) => setDialogState(() {
                            saveOnline = value ?? false;
                          })
                        : null,
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Abbrechen'),
                ),
                FilledButton(
                  onPressed:
                      routeName.trim().isNotEmpty && (saveOnline || saveOffline)
                      ? () => Navigator.of(
                          dialogContext,
                        ).pop((routeName, saveOnline, saveOffline))
                      : null,
                  child: const Text('Speichern'),
                ),
              ],
            ),
          ),
        );

        if (!context.mounted ||
            saveRequest == null ||
            saveRequest.$1.trim().isEmpty ||
            (!saveRequest.$2 && !saveRequest.$3)) {
          _exitDialogOpen = false;
          return;
        }
        await CommonMapConrolFunctions.saveRecordedTrack(
          context,
          saveRequest.$1.trim(),
          saveOnline: saveRequest.$2,
          saveOffline: saveRequest.$3,
        );
        await routeChanged;
      } else {
        mapBloc.add(const DiscardRecordedTrack());
        await routeChanged;
      }
    }

    if (!context.mounted) return;
    final shouldExit = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Anwendung beenden'),
          content: const Text('Möchtest du die Anwendung wirklich beenden?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Abbrechen'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Beenden'),
            ),
          ],
        );
      },
    );

    if (shouldExit == true && context.mounted) {
      _terminateApp(context);
    }
    _exitDialogOpen = false;
  }

  void _terminateApp(BuildContext context) {
    // Stop the native foreground service via platform channel
    context.read<MapBloc>().add(StopGPSUpdate(true));
  }
}

enum _ExitRouteAction { save, discard }

class _AppBarDownloadIndicator extends StatelessWidget {
  const _AppBarDownloadIndicator();

  @override
  Widget build(BuildContext context) {
    return BlocSelector<
      MapBloc,
      MapNavigationState,
      ({bool running, bool pulseOn})
    >(
      selector: (state) => (
        running: state.dlStatus == DownloadStatus.running,
        pulseOn: state.downloadPulseOn,
      ),
      builder: (context, download) {
        if (!download.running) return const SizedBox.shrink();
        return TweenAnimationBuilder<double>(
          key: ValueKey(download.pulseOn),
          tween: Tween<double>(
            begin: download.pulseOn ? 0.92 : 1.08,
            end: download.pulseOn ? 1.08 : 0.92,
          ),
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeInOut,
          builder: (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
          child: Container(
            width: 32,
            height: 32,
            decoration: const BoxDecoration(
              color: Colors.blue,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.download_rounded,
              color: Colors.white,
              size: 20,
            ),
          ),
        );
      },
    );
  }
}
