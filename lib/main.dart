import 'dart:ui';

import 'package:be_on_top/datalayer/authRepository.dart';
import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/auth/authState.dart';
import 'package:be_on_top/state/mainbloc.dart';
import 'package:be_on_top/state/mainevent.dart';
import 'package:be_on_top/state/mainstate.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/navigationevent.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeState.dart';
import 'package:be_on_top/state/view3dbloc.dart';
import 'package:be_on_top/ui/beOnTopTheme.dart';
import 'package:be_on_top/ui/main/startupPage.dart';
import 'package:be_on_top/ui/mainpage.dart';
import 'package:be_on_top/ui/routeListPage.dart';
import 'package:be_on_top/ui/routes.dart';
import 'package:be_on_top/ui/widgetfactory.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'businesslayer/businessRepository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_map_tile_caching_plus/flutter_map_tile_caching_plus.dart';

final _appNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PlatformDispatcher.instance.onError = (error, stack) {
    return true;
  };

  await FMTCObjectBoxBackend().initialise();
  await const FMTCStore('MapTileCache').manage.create();

  BusinessRepository.get().init().then((void x) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]).then((
      _,
    ) {
      runApp(const BeOnTopApp());
    });
  });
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
        create: (context) => AuthRepository(),
        dispose: (repository) => repository.dispose(),
        child: MultiBlocProvider(
          providers: [
            BlocProvider<RouteBloc>(create: (context) => RouteBloc()),
            BlocProvider<MainBloc>(
              create: (context) => createMainBloc(context),
            ),
            BlocProvider<MapBloc>(
              create: (context) => createMapBloc(context.read<RouteBloc>()),
            ),
            BlocProvider<AuthBloc>(
              create: (context) => AuthBloc(context.read<AuthRepository>()),
            ),
            BlocProvider<View3dBloc>(
              create: (context) => View3dBloc(mapBloc: context.read<MapBloc>()),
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
          mainBloc.add(const NavigationEvent(RouteListPage.screenIndex));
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
      return WidgetFactory.createFailureScreen();
    } else if (state.state == MainStatus.loaded && state.user != null) {
      return MainPage();
    } else {
      return StartupPage();
    }
  }
}
