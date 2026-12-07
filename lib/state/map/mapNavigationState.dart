import 'package:be_on_top/businesslayer/gps/GPSFusionService.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapsforge_flutter/mapsforge.dart' show MapModel;

import 'mapNavigationEvent.dart';

enum MapStatus {
  initial,
  loading,
  ready,
  error,
  checkGPS,
  gpsOn,
  gpsOff,
  tracking,
  idle,
}

enum RenderMode { online, offline }

enum MapEngine { mapsForge, flutterMap }

enum DownloadStatus { running, finished, idle, failed }

enum ActivityModel { hiking, cycling, mountainBiking, climbing, running }

class MapNavigationState extends Equatable {
  final MapStatus status;
  final MapEngine engine;
  final RenderMode renderMode;
  final bool deviceIsOnline;
  final MapModel? mapModel;
  final RoutePoint? currentRoutePoint;
  final FusionUpdate? currentPosition;
  final FusionUpdate? previousPosition;
  final RoutePoint? destination;
  final RouteResult? routeResult;
  final bool isRouteLoaded;
  final bool isNavigating;
  final bool isRecording;
  final String? errorMessage;
  final bool gpsAvailable;
  final double highestPoint;
  final double lowestPoint;
  final bool isMoving;
  final int movementDuration;
  final int totalDuration;
  final bool energySaving;
  final ActivityModel activityModel;
  final DownloadStatus dlStatus;
  final double downloadProgress;
  final List<LatLng> trackingPoints;
  final List<RoutePoint> recordedRoutePoints;
  final RouteStats routeStats;
  final bool demDownloadEnabled;
  final bool demAllowMobileData;

  const MapNavigationState({
    this.downloadProgress = 0,
    this.status = MapStatus.initial,
    this.engine = MapEngine.flutterMap,
    this.renderMode = RenderMode.online,
    this.dlStatus = DownloadStatus.idle,
    this.deviceIsOnline = true,
    this.mapModel,
    this.currentRoutePoint,
    this.currentPosition,
    this.previousPosition,
    this.destination,
    this.routeResult,
    this.isRouteLoaded = false,
    this.isNavigating = false,
    this.isRecording = false,
    this.errorMessage,
    this.gpsAvailable = false,
    this.highestPoint = 0,
    this.lowestPoint = 0,
    this.isMoving = false,
    this.movementDuration = 0,
    this.totalDuration = 0,
    this.energySaving = false,
    this.activityModel = ActivityModel.hiking,
    this.trackingPoints = const [],
    this.recordedRoutePoints = const [],
    this.routeStats = const RouteStats(),
    this.demAllowMobileData = false,
    this.demDownloadEnabled = false,
  });

  MapNavigationState copyWith({
    MapStatus? status,
    RenderMode? renderMode,
    MapEngine? engine,
    DownloadStatus? dlStatus,
    double? downloadProgress,
    bool? deviceIsOnline,
    MapModel? mapModel,
    RoutePoint? currentRoutePoint,
    FusionUpdate? currentPosition,
    bool clearCurrentPosition = false,
    FusionUpdate? previousPosition,
    RoutePoint? destination,
    RouteResult? route,
    bool? isRouteLoaded,
    bool? isNavigating,
    bool? isRecording,
    String? errorMessage,
    bool clearError = false,
    bool clearDestination = false,
    bool clearRoute = false,
    bool? gpsAvailable,
    bool? isMoving,
    int? movementDuration,
    int? totalDuration,
    bool? energySaving,
    ActivityModel? activityModel,
    List<LatLng>? trackingPoints,
    List<RoutePoint>? recordedRoutePoints,
    RouteStats? routeStats,
    bool? demAllowMobileData,
    bool? demDownloadEnabled,
  }) {
    return MapNavigationState(
      status: status ?? this.status,
      renderMode: renderMode ?? this.renderMode,
      engine: engine ?? this.engine,
      dlStatus: dlStatus ?? this.dlStatus,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      deviceIsOnline: deviceIsOnline ?? this.deviceIsOnline,
      mapModel: mapModel ?? this.mapModel,
      currentPosition: clearCurrentPosition
          ? null
          : (currentPosition ?? this.currentPosition),
      previousPosition: previousPosition ?? this.previousPosition,
      currentRoutePoint: currentRoutePoint ?? this.currentRoutePoint,
      destination: clearDestination ? null : (destination ?? this.destination),
      routeResult: clearRoute ? null : (route ?? this.routeResult),
      isRouteLoaded: clearRoute ? false : (isRouteLoaded ?? this.isRouteLoaded),
      isNavigating: isNavigating ?? this.isNavigating,
      isRecording: isRecording ?? this.isRecording,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      gpsAvailable: gpsAvailable ?? this.gpsAvailable,
      isMoving: isMoving ?? this.isMoving,
      movementDuration: movementDuration ?? this.movementDuration,
      totalDuration: totalDuration ?? this.totalDuration,
      energySaving: energySaving ?? this.energySaving,
      activityModel: activityModel ?? this.activityModel,
      trackingPoints: trackingPoints ?? this.trackingPoints,
      recordedRoutePoints: recordedRoutePoints ?? this.recordedRoutePoints,
      routeStats: routeStats ?? this.routeStats,
      demAllowMobileData: demAllowMobileData ?? this.demAllowMobileData,
      demDownloadEnabled: demDownloadEnabled ?? this.demDownloadEnabled,
    );
  }

  @override
  List<Object?> get props => [
    status,
    renderMode,
    deviceIsOnline,
    mapModel,
    currentPosition,
    currentRoutePoint,
    destination,
    routeResult,
    isRouteLoaded,
    isNavigating,
    isRecording,
    errorMessage,
    gpsAvailable,
    errorMessage,
    movementDuration,
    totalDuration,
    trackingPoints,
    recordedRoutePoints,
    routeStats,
    activityModel,
  ];
}
