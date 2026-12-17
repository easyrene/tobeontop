import 'dart:typed_data';

import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:be_on_top/domainlayer/waypoint.dart';
import 'package:equatable/equatable.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapsforge_flutter/mapsforge.dart' show MapModel;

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
  final bool gpsConsuming;
  final double highestPoint;
  final double lowestPoint;
  final bool isMoving;
  final int movementDuration;
  final int totalDuration;
  final bool energySaving;
  final ActivityModel activityModel;
  final ActivityModel? recordingActivityModel;//todo 2 verschiedene modells soll nur eins sein
  final ActivityModel? loadedRouteActivityModel;
  final DownloadStatus dlStatus;
  final double downloadProgress;
  final bool downloadPulseOn;
  final List<LatLng> trackingPoints;
  final List<RoutePoint> recordedRoutePoints;
  final List<RoutePoint> remainingLoadedRoutePoints;
  final bool isSavedRecordingDisplayed;
  final RouteStats routeStats;
  final bool demDownloadEnabled;
  final bool demAllowMobileData;
  final bool showRouteWaypoints;
  final bool mapReady;
  final Waypoint? selectedWaypoint;
  final List<Uint8List> selectedWaypointPhotos;
  final int selectedWaypointPhotoIndex;
  final String? waypointPhotoError;

  List<RoutePoint> get loadedRoutePoints {
    final fullRoute = routeResult?.routePoints;
    return fullRoute != null && fullRoute.isNotEmpty
        ? fullRoute
        : remainingLoadedRoutePoints;
  }

  bool get showRecordedElevation =>
      isRecording ||
      (recordedRoutePoints.isNotEmpty &&
          (!isRouteLoaded || recordingActivityModel != null));

  const MapNavigationState({
    this.downloadProgress = 0,
    this.downloadPulseOn = false,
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
    this.gpsConsuming = false,
    this.highestPoint = 0,
    this.lowestPoint = 0,
    this.isMoving = false,
    this.movementDuration = 0,
    this.totalDuration = 0,
    this.energySaving = false,
    this.activityModel = ActivityModel.hiking,
    this.recordingActivityModel,
    this.loadedRouteActivityModel,
    this.trackingPoints = const [],
    this.recordedRoutePoints = const [],
    this.remainingLoadedRoutePoints = const [],
    this.isSavedRecordingDisplayed = false,
    this.routeStats = const RouteStats(),
    this.demAllowMobileData = false,
    this.demDownloadEnabled = false,
    this.showRouteWaypoints = true,
    this.mapReady = false,
    this.selectedWaypoint,
    this.selectedWaypointPhotos = const [],
    this.selectedWaypointPhotoIndex = 0,
    this.waypointPhotoError,
  });

  MapNavigationState copyWith({
    MapStatus? status,
    RenderMode? renderMode,
    MapEngine? engine,
    DownloadStatus? dlStatus,
    double? downloadProgress,
    bool? downloadPulseOn,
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
    bool? gpsConsuming,
    bool? isMoving,
    int? movementDuration,
    int? totalDuration,
    bool? energySaving,
    ActivityModel? activityModel,
    ActivityModel? recordingActivityModel,
    ActivityModel? loadedRouteActivityModel,
    List<LatLng>? trackingPoints,
    List<RoutePoint>? recordedRoutePoints,
    List<RoutePoint>? remainingLoadedRoutePoints,
    bool? isSavedRecordingDisplayed,
    RouteStats? routeStats,
    bool? demAllowMobileData,
    bool? demDownloadEnabled,
    bool? showRouteWaypoints,
    bool? mapReady,
    Waypoint? selectedWaypoint,
    bool clearSelectedWaypoint = false,
    List<Uint8List>? selectedWaypointPhotos,
    int? selectedWaypointPhotoIndex,
    String? waypointPhotoError,
    bool clearWaypointPhotoError = false,
  }) {
    return MapNavigationState(
      status: status ?? this.status,
      renderMode: renderMode ?? this.renderMode,
      engine: engine ?? this.engine,
      dlStatus: dlStatus ?? this.dlStatus,
      downloadProgress: downloadProgress ?? this.downloadProgress,
      downloadPulseOn: downloadPulseOn ?? this.downloadPulseOn,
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
      gpsConsuming: gpsConsuming ?? this.gpsConsuming,
      isMoving: isMoving ?? this.isMoving,
      movementDuration: movementDuration ?? this.movementDuration,
      totalDuration: totalDuration ?? this.totalDuration,
      energySaving: energySaving ?? this.energySaving,
      activityModel: activityModel ?? this.activityModel,
      recordingActivityModel: recordingActivityModel ?? this.recordingActivityModel,
      loadedRouteActivityModel: clearRoute ? null : loadedRouteActivityModel ?? this.loadedRouteActivityModel,
      trackingPoints: trackingPoints ?? this.trackingPoints,
      recordedRoutePoints: recordedRoutePoints ?? this.recordedRoutePoints,
      remainingLoadedRoutePoints: clearRoute
          ? const []
          : (remainingLoadedRoutePoints ?? this.remainingLoadedRoutePoints),
      isSavedRecordingDisplayed:
          isSavedRecordingDisplayed ?? this.isSavedRecordingDisplayed,
      routeStats: routeStats ?? this.routeStats,
      demAllowMobileData: demAllowMobileData ?? this.demAllowMobileData,
      demDownloadEnabled: demDownloadEnabled ?? this.demDownloadEnabled,
      showRouteWaypoints: showRouteWaypoints ?? this.showRouteWaypoints,
      mapReady: mapReady ?? this.mapReady,
      selectedWaypoint: clearSelectedWaypoint
          ? null
          : (selectedWaypoint ?? this.selectedWaypoint),
      selectedWaypointPhotos: clearSelectedWaypoint
          ? const []
          : (selectedWaypointPhotos ?? this.selectedWaypointPhotos),
      selectedWaypointPhotoIndex: clearSelectedWaypoint
          ? 0
          : (selectedWaypointPhotoIndex ?? this.selectedWaypointPhotoIndex),
      waypointPhotoError: clearSelectedWaypoint || clearWaypointPhotoError
          ? null
          : (waypointPhotoError ?? this.waypointPhotoError),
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
    gpsConsuming,
    dlStatus,
    downloadProgress,
    downloadPulseOn,
    movementDuration,
    totalDuration,
    trackingPoints,
    recordedRoutePoints,
    remainingLoadedRoutePoints,
    isSavedRecordingDisplayed,
    routeStats,
    activityModel,
    recordingActivityModel,
    loadedRouteActivityModel,
    showRouteWaypoints,
    selectedWaypoint,
    selectedWaypointPhotos,
    selectedWaypointPhotoIndex,
    waypointPhotoError,
  ];
}
