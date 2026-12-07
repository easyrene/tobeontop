enum Route {
  login,
  refresh,
  register,
  delete,
  outdoorData,
  overpassPeaks,
  peakEntries,
  myPeakEntries,
  currentPeakEntries,
  tracks,
}

class HttpRoutes {
  static String port = '5062';
  static String protocol = "http://";
  static String server = "10.0.2.2:";

  static String getRoute(Route route) {
    switch (route) {
      case Route.login:
        return '$protocol$server$port/api/login';
      case Route.refresh:
        return '$protocol$server$port/api/login/refresh';
      case Route.register:
        return '$protocol$server$port/api/user/register';
      case Route.delete:
        return '$protocol$server$port/api/user/delete';
      case Route.outdoorData:
        return '$protocol$server$port/api/overpass/outdoor';
      case Route.overpassPeaks:
        return '$protocol$server$port/api/overpass/peaks';
      case Route.peakEntries:
        return '$protocol$server$port/api/peaks/entries';
      case Route.myPeakEntries:
        return '$protocol$server$port/api/peaks/entries/mine';
      case Route.currentPeakEntries:
        return '$protocol$server$port/api/peaks/entries/current';
      case Route.tracks:
        return '$protocol$server$port/api/track';
    }
  }
}
