import 'package:flutter/services.dart';

class SensorService {
  static const _methodChannel = MethodChannel('com.simplebit.be_on_top/methods');

  static Future<Map<String, bool>> getAvailableSensors() async {
    var sensors = await _methodChannel.invokeMethod('getSensorAvailability');
    var tmp = sensors as Map<dynamic, dynamic>;
    return Map<String, bool>.from(tmp);
  }
}