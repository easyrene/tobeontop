import 'package:be_on_top/ui/AR/cameraOrientationPage.dart';
import 'package:be_on_top/ui/about.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/elevationProfilePage.dart';
import 'package:be_on_top/ui/gps/gpsStatusPage.dart';
import 'package:be_on_top/ui/main/preferences.dart';
import 'package:be_on_top/ui/map/flutterMapView.dart';
import 'package:be_on_top/ui/map/mappage.dart';
import 'package:be_on_top/ui/peakPage.dart';
import 'package:be_on_top/ui/photoCapturePage.dart';
import 'package:be_on_top/ui/routeList/routeListPage.dart';
import 'package:material_ui/material_ui.dart';

class Navigation {

  static Widget navigate(int index, BuildContext context) {
    if (index == PeakPage.screenIndex) {
      return const PeakPage();
    } else if (index == GPSStatusPage.screenIndex) {
      return GPSStatusPage();
    } else if (index == MapPage.screenIndex) {
      return FlutterMapView();
    } else if (index == Preferences.screenIndex) {
      return Preferences();
    } else if (index == RouteListPage.screenIndex) {
      return RouteListPage();
    } else if (index == CameraOrientationPage.screenIndex) {
      return const CameraOrientationPage();
    } else if (index == PhotoCapturePage.screenIndex) {
      return PeakPage();
    } else if (index == ElevationProfilePage.screenIndex) {
      return const ElevationProfilePage();
    } else if (index == About.screenIndex) {
      return About();
    } else {
      return WidgetFactory.createLoadingScreen('Lade...');
    }
  }

}