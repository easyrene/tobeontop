import 'package:be_on_top/ui/AR/cameraOrientationPage.dart';
import 'package:be_on_top/ui/about.dart';
import 'package:be_on_top/ui/navigationMapPage.dart';
import 'package:be_on_top/ui/peakPage.dart';
import 'package:be_on_top/ui/photoCapturePage.dart';
import 'package:be_on_top/ui/routeList/routeListPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

class Destination {
  const Destination(this.label, this.icon, this.selectedIcon);
  final String label;
  final Widget icon;
  final Widget selectedIcon;
}

final List<Destination> destinations = <Destination>[
  Destination(
    Intl.message('MAP/Navigation', name: 'mapNavigation'),
    Icon(Icons.map),
    Icon(Icons.map),
  ),
  Destination(
    Intl.message('Statistik', name: 'statistic'),
    Icon(Icons.gps_fixed),
    Icon(Icons.gps_fixed),
  ),
  Destination(
    Intl.message('Höhenprofil', name: 'elevationProfile'),
    Icon(Icons.show_chart),
    Icon(Icons.show_chart),
  ),
  Destination(
    Intl.message('Versus', name: 'versus'),
    Icon(Icons.abc_outlined),
    Icon(Icons.photo_camera),
  ),
  Destination(
    Intl.message('Umgebung erkunden', name: 'exploreSurroundings'),
    Icon(Icons.landscape),
    Icon(Icons.landscape),
  ),
  Destination(
    Intl.message('Routen', name: 'routes'),
    Icon(Icons.route),
    Icon(Icons.route),
  ),
  Destination(
    'Gipfelbuch',
    Icon(Icons.menu_book_outlined),
    Icon(Icons.menu_book),
  ),
  Destination(
    Intl.message('Einstellungen', name: 'preferences'),
    Icon(Icons.settings),
    Icon(Icons.settings),
  ),
  Destination(
    Intl.message('About', name: 'about'),
    Icon(Icons.add_task),
    Icon(Icons.add_task),
  ),
];

class Routes {
  static Iterable<Widget> createRoutes() sync* {
    for (var index = 0; index < destinations.length; index++) {
      final destination = destinations[index];
      yield NavigationDrawerDestination(
        label: Text(destination.label),
        icon: destination.icon,
        selectedIcon: destination.selectedIcon,
      );
      if (index == 2) {
        yield const Divider();
      }
    }
  }

  static Map<String, Widget Function(dynamic context)> createWidgetRoutes() {
    return {
      // When navigating to the "/" route, build the FirstScreen widget.
      //'/': (context) => const MainPage(title: 'Fitness, I LIKE'),
      //'/exerciseED': (context) => ExerciseED(exercise: Exercise()),
      NavigationMapPage.route: (context) => NavigationMapPage(),
      RouteListPage.route: (context) => RouteListPage(),
      PeakPage.route: (context) => const PeakPage(),
      CameraOrientationPage.route: (context) => const CameraOrientationPage(),
      PhotoCapturePage.route: (context) => const PhotoCapturePage(),
      About.route: (context) => const About(),
      //'/exerciseED':(context) =>ExerciseED(exercise: Exercise()),
      //'/Camera':(Context) => ExerciseED(),
      // When navigating to the "/second" route, build the SecondScreen widget.
    };
  }
}
