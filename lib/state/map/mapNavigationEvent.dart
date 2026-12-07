import 'package:be_on_top/businesslayer/gps/GPSFusionService.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:geolocator/geolocator.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:latlong2/latlong.dart';

import 'mapNavigationState.dart';

abstract class MapEvent extends Equatable {
  const MapEvent();

  @override
  List<Object?> get props => [];
}

class DownloadMapParts extends MapEvent {
  const DownloadMapParts(this.minZoom, this.maxZoom, this.lat, this.long);
  final int minZoom;
  final int maxZoom;
  final double lat, long;
}

class SelectActivityModel extends MapEvent {
  const SelectActivityModel(this.activityModel);

  final ActivityModel activityModel;

  @override
  List<Object?> get props => [activityModel];
}

class SwitchRecording extends MapEvent {
  const SwitchRecording({this.activityModel, this.demDownload});

  final ActivityModel? activityModel;
  final bool? demDownload;

  @override
  List<Object?> get props => [activityModel, demDownload];
}

class SaveRecordedTrack extends MapEvent {
  const SaveRecordedTrack(this.name);

  final String name;

  @override
  List<Object?> get props => [name];
}

class DiscardRecordedTrack extends MapEvent {
  const DiscardRecordedTrack();
}

class LoadRouteResult extends MapEvent {
  const LoadRouteResult(this.routeResult);

  final RouteResult routeResult;

  @override
  List<Object?> get props => [routeResult.id];
}

class CheckGPSAvailable extends MapEvent {
  const CheckGPSAvailable();
}

class StartGPSUpdate extends MapEvent {
  const StartGPSUpdate();
}

class StopGPSUpdate extends MapEvent {
  const StopGPSUpdate(this.exitApplication);
  final bool exitApplication;
}

class Debug extends MapEvent {}

class GPSPositionChanged extends MapEvent {
  const GPSPositionChanged(this.position);
  final Position position;
}

class CheckGPSResult extends MapEvent {
  const CheckGPSResult(this.available, this.message);
  final bool available;
  final String message;
}

class ResetState extends MapEvent {
  const ResetState();
}

class AddMissing extends MapEvent {
  const AddMissing(this.points, this.recPoints, this.routeStats);
  final List<RoutePoint> points;
  final List<LatLng> recPoints;
  final RouteStats routeStats;
}

class PositionUpdate extends MapEvent {
  const PositionUpdate(this.position);
  final FusionUpdate position;

  @override
  List<Object?> get props => [position.id];
}

class MovingUpdate extends MapEvent {
  const MovingUpdate(this.moving);
  final bool moving;
}

/// Kicks off loading of the mapsforge map model. Tries the offline
/// mapfile first if [preferOffline] is true and one is available on
/// device, otherwise sets up the online tile renderer.
class MapStarted extends MapEvent {
  final bool preferOffline;
  const MapStarted({this.preferOffline = false});

  @override
  List<Object?> get props => [preferOffline];
}

/// User toggled the online/offline switch manually.
class MapModeToggled extends MapEvent {
  final bool useOffline;
  const MapModeToggled(this.useOffline);

  @override
  List<Object?> get props => [useOffline];
}

/// Fired internally whenever connectivity_plus reports a change.
class ConnectivityChanged extends MapEvent {
  final bool isOnline;
  const ConnectivityChanged(this.isOnline);

  @override
  List<Object?> get props => [isOnline];
}

class RenderModeChanged extends MapEvent {
  final RenderMode mode;
  const RenderModeChanged(this.mode);
}

class EngineChanged extends MapEvent {
  final MapEngine engine;
  const EngineChanged(this.engine);
}

/// Fired whenever geolocator produces a new device position.
class DevicePositionUpdated extends MapEvent {
  final RoutePoint position;
  const DevicePositionUpdated(this.position);

  @override
  List<Object?> get props => [position];
}

/// User picked/confirmed a destination (e.g. long-press on the map).
class DestinationSelected extends MapEvent {
  final RoutePoint destination;
  const DestinationSelected(this.destination);

  @override
  List<Object?> get props => [destination];
}

/// User pressed "Start navigation" with a destination already selected.
class NavigationStarted extends MapEvent {
  const NavigationStarted();
}

class NavigationStopped extends MapEvent {
  const NavigationStopped();
}

class LocationUpdated extends MapEvent {}
