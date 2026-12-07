import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;


class RestDataProvider {

  late int returnCode;
  String? error;

/*  Future<int> getRouteInfo(double lat, double lon) async {
    Map<String, String> params = {};
    final response =  await http.post(Uri.parse(HttpRoutes().getRouteForPlant(RouteType.checkLogistic, selected)),
    headers: {HttpHeaders.contentTypeHeader: 'application/json; charset=UTF-8', HttpHeaders.authorizationHeader: "Bearer eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJpc3MiOiJodHRwOi8vbHY5YmRlbjo4MDAwLyIsInVwbiI6IlUyMjY0MDgiLCJncm91cHMiOlsic2NhbiJdLCJpYXQiOjE3NjYwNTA4OTQsImV4cCI6MTc2NjA3OTY5NCwianRpIjoiNDllNTg5ZTItMDVkNi00MTliLTg2MzYtNGJkNDZmYjdiYWM2In0.ezMovdWqP8iEw9gq77i63pFA48xEiL62A3IxZKCXOMgMdhnC81vbE7mAaGbNMx4W84d6xU_O7eBRCmSUtSYErlCfHffjyecyqQyiz1enZ_OBiaNE7rYwQqoEgUddrdg-HPth1TESqlmMzLsxgEokR87QtXlY5od25Ccgp5n9Vw5W_hvpc2U6SaMfJa8S4GPSrr6cZQ1vlqxVyI7-yuVJVSD8oZYgYVnyeVO8K5aOe-8JRf0mdo0auIvGl74vBZ1pPvmHJrkAJpxOG88XSMU9U7x7Vzim3uxaZa1yyPFA0JuIE2FmxjhLiCDHUeaRpB1p2oAGsGQKW53nHIMUzSQ7n6KzflGibjj2qPOJCXszima41wxmSAlU_ZrrWLhkyZQ1vjmbzxMaEfPgwF1oueoCIo5wOUcz_Mcguuu5YJDUn8xCIUlX4ohRlQvSUlBnt_SbFX0HnC_1NGmixIaOcxuW5sfZcefysliE4rcSrbHA768Egkg5TwbFYV26UW1eY2gz"},
    encoding: Encoding.getByName("utf-8"),
    body: json.encode(params),);
    return response.statusCode;
  }

  Future<int> getHeightInfo(double lat, double lon) async {
    Map<String, String> params = {};
    final response =  await http.post(Uri.parse(HttpRoutes().getRouteForPlant(RouteType.checkLogistic, selected)),
      headers: {HttpHeaders.contentTypeHeader: 'application/json; charset=UTF-8', HttpHeaders.authorizationHeader: "Bearer eyJ0eXAiOiJKV1QiLCJhbGciOiJSUzI1NiJ9.eyJpc3MiOiJodHRwOi8vbHY5YmRlbjo4MDAwLyIsInVwbiI6IlUyMjY0MDgiLCJncm91cHMiOlsic2NhbiJdLCJpYXQiOjE3NjYwNTA4OTQsImV4cCI6MTc2NjA3OTY5NCwianRpIjoiNDllNTg5ZTItMDVkNi00MTliLTg2MzYtNGJkNDZmYjdiYWM2In0.ezMovdWqP8iEw9gq77i63pFA48xEiL62A3IxZKCXOMgMdhnC81vbE7mAaGbNMx4W84d6xU_O7eBRCmSUtSYErlCfHffjyecyqQyiz1enZ_OBiaNE7rYwQqoEgUddrdg-HPth1TESqlmMzLsxgEokR87QtXlY5od25Ccgp5n9Vw5W_hvpc2U6SaMfJa8S4GPSrr6cZQ1vlqxVyI7-yuVJVSD8oZYgYVnyeVO8K5aOe-8JRf0mdo0auIvGl74vBZ1pPvmHJrkAJpxOG88XSMU9U7x7Vzim3uxaZa1yyPFA0JuIE2FmxjhLiCDHUeaRpB1p2oAGsGQKW53nHIMUzSQ7n6KzflGibjj2qPOJCXszima41wxmSAlU_ZrrWLhkyZQ1vjmbzxMaEfPgwF1oueoCIo5wOUcz_Mcguuu5YJDUn8xCIUlX4ohRlQvSUlBnt_SbFX0HnC_1NGmixIaOcxuW5sfZcefysliE4rcSrbHA768Egkg5TwbFYV26UW1eY2gz"},
      encoding: Encoding.getByName("utf-8"),
      body: json.encode(params),);
    return response.statusCode;
  }


  Future<List<Plant>> fetchPlantsFromServer() async {
    final response =  await http.get(Uri.parse(HttpRoutes().getRoute(RouteType.config))).timeout(const Duration(seconds: 15));
    returnCode = response.statusCode;
    if (response.statusCode == 200) {
      List<Plant> plants;
      List<dynamic> parsedListJson = jsonDecode(utf8.decode(response.bodyBytes));
      plants = List<Plant>.from(parsedListJson.map<Plant>((dynamic i) => Plant.fromJson(i)));
      for(Plant p in plants){
        p.setReferences();
      }
      error="";
      return plants;
    } else {
      error = response.reasonPhrase;
      return [];
    }
  }


  Future<User?> loginWithBasicAuth(String username, String password, Plant selected) async{
    //final map = <String, String>{};
    String up = "Basic ${encodeStringBase64("$username:$password")}";
    if (response.statusCode == 200) {
       return decodeUser(response);
    }
    else {
      return null;
    }
  }

  User? decodeUser(http.Response response) {
    User? user;
    try {//todo: werte prüfen!
      String? header = response.headers["authorization"];
      Map<String, dynamic> parsedListJson = jsonDecode(response.body);
      user = User.fromJson(parsedListJson);
      user.jwtToken = header!;
    } on Exception
    {
      //add logging
    }
    return user;
  }

  Future<User?> loginWithCard(String cardNumber, Plant selected) async{
    String up = "Basic ${encodeStringBase64(cardNumber)}";
    final http = InterceptedHttp.build(interceptors: [
      LoggingInterceptor(),
    ]);
    final response =  await http.post(Uri.parse(HttpRoutes().getRouteForPlant(RouteType.cardAuth, selected)), headers: {HttpHeaders.authorizationHeader: up},).timeout(const Duration(seconds: 15));
    if (response.statusCode == 200) {
      return decodeUser(response);
    }
    else {
      returnCode == response.statusCode;
      error = response.body;
      return null;
    }
  }*/

  String encodeStringBase64(String toEncode) {
    List<int> bytes = utf8.encode(toEncode);
    return base64.encode(bytes);
  }

}