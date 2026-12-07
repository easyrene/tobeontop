enum Route { login, refresh, register, delete }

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
    }
  }
}
