import 'dart:ui';

import 'package:be_on_top/businesslayer/track/trackProvider.dart';
import 'package:be_on_top/datalayer/authRepository.dart';
import 'package:be_on_top/state/ar/arbloc.dart';
import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/auth/authState.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/main/mainevent.dart';
import 'package:be_on_top/state/main/mainstate.dart';
import 'package:be_on_top/state/main/pageNavigationEvent.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/peak/peakBloc.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeState.dart';
import 'package:be_on_top/state/view3dbloc.dart';
import 'package:be_on_top/ui/beOnTopTheme.dart';
import 'package:be_on_top/ui/common/constants.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/main/startupPage.dart';
import 'package:be_on_top/businesslayer/peakProvider.dart';
import 'package:be_on_top/ui/navigation/routes.dart';
import 'package:be_on_top/ui/routeList/routeListPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'businesslayer/businessRepository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map_tile_caching_plus/flutter_map_tile_caching_plus.dart';

final _appNavigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Orientierung sofort sperren, nicht erst nach der Initialisierung.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  // Fehler nicht mehr stillschweigend verschlucken, sondern ins Log schreiben.
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Unhandled: $error\n$stack');
    return true;
  };

  await FMTCObjectBoxBackend().initialise();
  await const FMTCStore(defaultStoreName).manage.create();
  await BusinessRepository.get().init();

  runApp(const BeOnTopApp());
}

class BeOnTopApp extends StatelessWidget {
  const BeOnTopApp({super.key});

  MainBloc createMainBloc(BuildContext context) {
    BusinessRepository repo = context.read<BusinessRepository>();
    return MainBloc(businessRepository: repo);
  }

  MapBloc createMapBloc(RouteBloc rb) {
    return MapBloc(routeBloc: rb);
  }

  @override
  Widget build(BuildContext context) {
    return RepositoryProvider(
      create: (context) => BusinessRepository.get(),
      dispose: (repository) => repository.dispose(),
      child: RepositoryProvider<AuthRepository>(
        create: (context) =>
            AuthRepository(onUserUpdated: BusinessRepository.get().saveUser),
        dispose: (repository) => repository.dispose(),
        child: MultiBlocProvider(
          providers: [
            BlocProvider<RouteBloc>(
              create: (context) {
                final authRepository = context.read<AuthRepository>();
                return RouteBloc(
                  trackProvider: TrackProvider(
                    dio: authRepository.authenticatedDio,
                  ),
                  isAuthenticated: () => authRepository.isAuthenticated,
                );
              },
            ),
            BlocProvider<MainBloc>(
              create: (context) => createMainBloc(context),
            ),
            BlocProvider<MapBloc>(
              create: (context) => createMapBloc(context.read<RouteBloc>()),
            ),
            BlocProvider<AuthBloc>(
              create: (context) => AuthBloc(context.read<AuthRepository>()),
            ),
            BlocProvider<PeakBloc>(
              create: (context) => PeakBloc(
                dataSource: PeakProvider(
                  dio: context.read<AuthRepository>().authenticatedDio,
                  //peakBox: DBDataProvider().overpassPeakBox,
                ),
              ),
            ),
            BlocProvider<View3dBloc>(
              create: (context) => View3dBloc(mapBloc: context.read<MapBloc>()),
            ),
            BlocProvider<ArBloc>(
              create: (context) => ArBloc(mapBloc: context.read<MapBloc>()),
            ),
          ],
          child: const AppView(),
        ),
      ),
    );
  }
}

class AppView extends StatelessWidget {
  const AppView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthBloc, AuthState>(
      listenWhen: (previous, current) =>
          !previous.requiresReauthentication &&
          current.requiresReauthentication,
      listener: (context, state) {
        _appNavigatorKey.currentState!.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const StartupPage()),
          (route) => false,
        );
      },
      child: BlocListener<RouteBloc, RouteState>(
        listenWhen: (previous, current) =>
            current.state == RouteStatus.externalRouteImported ||
            current.state == RouteStatus.externalRouteImportFailed,
        listener: (context, state) async {
          final mainBloc = context.read<MainBloc>();
          if (mainBloc.state.state == MainStatus.init) {
            await mainBloc.stream.firstWhere(
              (mainState) => mainState.state != MainStatus.init,
            );
          }
          mainBloc.add(const PageNavigationEvent(RouteListPage.screenIndex));
        },
        child: MaterialApp(
          navigatorKey: _appNavigatorKey,
          title: "Be On Top",
          home: BlocBuilder<MainBloc, MainState>(
            builder: (context, state) {
              return buildWidget(context, state);
            },
          ),
          routes: Routes.createWidgetRoutes(),
          theme: BeOnTopTheme.light,
        ),
      ),
    );
  }

  Widget buildWidget(BuildContext context, MainState state) {
    if (state.state == MainStatus.init) {
      context.read<MainBloc>().add(AppStarting());
      context.read<MapBloc>().add(CheckGPSAvailable());
      return WidgetFactory.createLoadingScreen('Lade...');
    } else if (state.state == MainStatus.failure) {
      return WidgetFactory.createFailureScreen(
        'Fehler beim Initialisierungsvorgang.\r\nStarten Sie die App neu.',
      );
    } else if (state.state == MainStatus.loaded) {
      //return MainPage();
      return StartupPage();
    } else {
      //return StartupPage();
      return WidgetFactory.createFailureScreen(
        'Fehler beim Startvorgang.\r\nStarten Sie die App neu.',
      );
    }
  }
}
