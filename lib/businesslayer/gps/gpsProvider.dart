import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:be_on_top/ui/gps/movementdetector.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import 'gpsFusionService.dart';
class GPSProvider {

  late final LocationSettings locationSettings;
  final gpsFusion = GPSFusionService();
  final movementDetector = MovementDetector();
  StreamSubscription<FusionUpdate>? _sub;
  StreamSubscription<bool>? _moveSub;
  Function(FusionUpdate update)? _updatePosition;
  String errorMessage = '';
  LocationPermission? permission;

  GPSProvider() {
    if (Platform.isAndroid) {
      locationSettings = AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 1,
        intervalDuration: const Duration(seconds: 5), // time-based, Android only
        //forceLocationManager: false,
      );
    } else if (Platform.isIOS || Platform.isMacOS) {
      locationSettings = AppleSettings(
        accuracy: LocationAccuracy.best,
        activityType: ActivityType.fitness,
        distanceFilter: 1,
        pauseLocationUpdatesAutomatically: true,
        // showBackgroundLocationIndicator: false,
      );
    } else {
      locationSettings = const LocationSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 1,
      );
    }
  }

  Future<void> startTrackingEnergySaving([String? activityModel]) async {
    await gpsFusion.startTrackingEnergySaving(activityModel);
  }

  Future<void> startMockEnergySaving(String activityModel, {String? asset, Uint8List? gpx}) async {
    await gpsFusion.startMockGpx(activityModel, asset: asset, gpx: gpx);
  }

  Future<void> startTracking([String? activityModel]) async {
        // Akku-sparend: GPS nur starten wenn wirklich bewegt
        await gpsFusion.startTracking(activityModel);
  }

  Future<void> stopTrackingEnergySaving() async {
    await _sub?.cancel();
    _sub = null;
    await gpsFusion.stopTracking();
    //await _moveSub!.cancel();
  }

  Future<void> stopTracking() async {
    await _sub?.cancel();
    _sub = null;
    await gpsFusion.stopTracking();
    //await _moveSub!.cancel();
  }

  String getErrorMessage()
  {
    return errorMessage;
  }

  Future<void> getPositionUpdates(Function(FusionUpdate update) updatePosition, Function(String message) onError) async {
    _updatePosition = updatePosition;
    await _sub?.cancel();
    _sub = gpsFusion.updates.listen((update) {
      _updatePosition?.call(update);
    }, onError: (Object error) {
      onError(error.toString());
    });
  }

  Future<List<FusionUpdate>> getPendingUpdates() async {
    return gpsFusion.getPendingUpdates();
  }

  Future<void> acknowledgeAllPendingUpdates() async {
    await gpsFusion.acknowledgeAllPendingUpdates();
  }

  Future<void> acknowledgePendingUpdates(int upToId) async {
    await gpsFusion.acknowledgePendingUpdates(upToId);
  }

  Future<Position?> getLastKnownPosition() async {
    return await Geolocator.getLastKnownPosition();
  }

  Future<bool> checkServiceEnabled() async {
    final foregroundStatus = await Permission.locationWhenInUse.request();
    if (!foregroundStatus.isGranted) {
      return false; // user denied foreground — no point asking for background
    }
    final backgroundStatus = await Permission.locationAlways.request();
    return backgroundStatus.isGranted;
  }

  Future<Position> getCurrentPosition() async {
    return await Geolocator.getCurrentPosition();
  }

}