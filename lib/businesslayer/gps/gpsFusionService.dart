import 'dart:async';
import 'dart:typed_data';
import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:flutter/services.dart';

class GPSFusionService {
  static const _methodChannel = MethodChannel('com.simplebit.be_on_top/methods');
  static const _eventChannel = EventChannel('com.simplebit.be_on_top/events');

  Future<void> startTracking([String? activityModel]) => _methodChannel.invokeMethod('startTracking', {'activityModel': activityModel});
  Future<void> startTrackingEnergySaving([String? activityModel]) => _methodChannel.invokeMethod('startTrackingEnergySaving', {'activityModel': activityModel});
  Future<void> stopTracking() => _methodChannel.invokeMethod('stopTracking');
  Future<void> stopTrackingEnergySaving() => _methodChannel.invokeMethod('stopTrackingEnergySaving');

  Future<int?> startMockGpx(String activityModel, {String? asset, Uint8List? gpx}) =>
      _methodChannel.invokeMethod<int>('startMockGpx', {
        'activityModel': activityModel,
        'asset': asset,
        'gpx': gpx,
      });

  Future<List<FusionUpdate>> getPendingUpdates() async {
    final updates = await _methodChannel.invokeListMethod<dynamic>(
      'getPendingFusionUpdates',
    );
    final parsed = (updates ?? const <dynamic>[])
        .map((update) => FusionUpdate.fromMap(update as Map<dynamic, dynamic>))
        .toList(growable: false);
    parsed.sort((a, b) => a.id.compareTo(b.id));
    return parsed;
  }

  Future<void> acknowledgeAllPendingUpdates() {
    return _methodChannel.invokeMethod<void>('ackAllPendingFusionUpdates');
  }

  Future<void> acknowledgePendingUpdates(int upToId) {
    return _methodChannel.invokeMethod<void>(
      'ackPendingFusionUpdates',
      <String, dynamic>{'upToId': upToId},
    );
  }

  Stream<FusionUpdate> get updates => _eventChannel
      .receiveBroadcastStream()
      .map((event) => FusionUpdate.fromMap(event));
}