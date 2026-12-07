import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:be_on_top/businesslayer/gps/GPSFusionService.dart';
import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/businesslayer/calculator.dart';
import 'package:be_on_top/businesslayer/configurationService.dart';
import 'package:be_on_top/businesslayer/gps/gpsProvider.dart';
import 'package:be_on_top/businesslayer/recordEditor.dart';
import 'package:be_on_top/businesslayer/routingProvider.dart';
import 'package:be_on_top/businesslayer/sensorService.dart';
import 'package:be_on_top/datalayer/demProvider.dart';
import 'package:be_on_top/datalayer/demDownloadProvider.dart';
import 'package:be_on_top/datalayer/tileProvider.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/route.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeEvent.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle, SystemNavigator;
import 'package:latlong2/latlong.dart';
import 'package:mapsforge_flutter/mapsforge.dart' show MapModel, MapModelHelper;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mapsforge_flutter_core/model.dart';
import 'package:mapsforge_flutter_mapfile/mapfile.dart';
import 'package:mapsforge_flutter_renderer/online_renderer.dart';
import '../activityProfile.dart';
import 'mapNavigationEvent.dart';
import 'mapNavigationState.dart';
import 'package:logging/logging.dart';

const String kOfflineMapAsset = 'assets/maps/openhiking-austria.map';
final log = Logger('MapLogger');

class MapBloc extends Bloc<MapEvent, MapNavigationState>
    with WidgetsBindingObserver {
  MapBloc({
    RoutingService? routingService,
    GPSProvider? gpsProvider,
    RouteBloc? routeBloc,
    DemProvider? demProvider,
    DemDownloadProvider? demDownloader,
  }) : _routingService = routingService ?? RoutingService(),
        _gpsProvider = gpsProvider ?? GPSProvider(),
        _routeBloc = routeBloc ?? RouteBloc(),
        _recordEditor = RouteCache(),
        _tileProvider = TileProvider(),
        _dem = demProvider,
        _demDownloader = demDownloader,
        super(const MapNavigationState()) {
    WidgetsBinding.instance.addObserver(this);
    on<MapStarted>(_onMapStarted);
    on<MapModeToggled>(_onMapModeToggled);
    on<ConnectivityChanged>(_onConnectivityChanged);
    on<DevicePositionUpdated>(_onDevicePositionUpdated);
    on<DestinationSelected>(_onDestinationSelected);
    on<NavigationStarted>(_onNavigationStarted);
    on<NavigationStopped>(_onNavigationStopped);
    on<CheckGPSAvailable>(_onCheckGPS);
    on<StartGPSUpdate>(_onStartGPSUpdate);
    on<StopGPSUpdate>(_onStopGPSUpdate);
    on<ResetState>(_resetTracking);
    on<PositionUpdate>(_onPositionUpdate);
    on<SwitchRecording>(_onSwitchRecording);
    on<SaveRecordedTrack>(_onSaveRecordedTrack);
    on<DiscardRecordedTrack>(_onDiscardRecordedTrack);
    on<LoadRouteResult>(_onLoadRouteResult);
    on<MovingUpdate>(_onMovingUpdate);
    on<SelectActivityModel>(_onSelectActivityModel);
    on<AddMissing>(_onAddMissing);
    on<Debug>(_onDebug);
    on<DownloadMapParts>(_onDownloadMapParts);
    _connectivitySub = Connectivity().onConnectivityChanged.listen(
          (results) => add(ConnectivityChanged(_isOnline(results))),
    );
  }

  /// Hysterese beim Laden gespeicherter Tracks (die Höhen darin sind schon geglättet).
  static const double _loadAltHysteresisMeters = 2.0;

  final RouteBloc _routeBloc;
  final RoutingService _routingService;
  final GPSProvider _gpsProvider;
  final RouteCache _recordEditor;
  final TileProvider _tileProvider;
  final double minMovementThreshold = 1.0;
  final Stopwatch _watch = Stopwatch();
  bool updatesPending = false;
  bool? allowDem;
  bool _locationPermissionGranted = false;
  Future<void>? _permissionRequest;
  Future<bool>? _gpsCheck;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  DemProvider? _dem;
  DemDownloadProvider? _demDownloader;

  FusionUpdate? _lastDistancePosition;
  int _speedSampleCount = 0;
  double _speedTotalMps = 0;
  int? _trackingStartTimeMs;
  int? _lastPositionTimeMs;
  int _movementDurationMs = 0;
  int _lastProcessedId = 0;
  double? _altRef;
  final List<double> _altWindow = [];
  bool? _altFromDem;

  /// Ankerpunkt für die Distanzsumme (Original-GPS-Position des letzten gezählten Punkts).
  double? _anchorLat;
  double? _anchorLon;

  static bool _isOnline(List<ConnectivityResult> results) =>
      results.any((r) => r != ConnectivityResult.none);

  // ---------------------------------------------------------------------------
  // Karte / Konnektivität
  // ---------------------------------------------------------------------------

  Future<void> _onMapStarted(
      MapStarted event,
      Emitter<MapNavigationState> emit,
      ) async {
    emit(state.copyWith(status: MapStatus.loading, clearError: true));

    final deviceIsOnline = _isOnline(await Connectivity().checkConnectivity());
    final useOffline = event.preferOffline || !deviceIsOnline;

    try {
      final model = await _buildModel(useOffline);
      emit(
        state.copyWith(
          status: MapStatus.ready,
          renderMode: useOffline ? RenderMode.offline : RenderMode.online,
          deviceIsOnline: deviceIsOnline,
          mapModel: model,
        ),
      );

      await _initDem();
      await _ensureLocationPermission();
    } catch (e) {
      emit(
        state.copyWith(
          status: MapStatus.error,
          errorMessage: 'Could not load map: $e',
        ),
      );
    }
  }

  Future<void> _onMapModeToggled(
      MapModeToggled event,
      Emitter<MapNavigationState> emit,
      ) async {
    emit(state.copyWith(status: MapStatus.loading, clearError: true));
    try {
      final model = await _buildModel(event.useOffline);
      emit(
        state.copyWith(
          status: MapStatus.ready,
          renderMode: event.useOffline ? RenderMode.offline : RenderMode.online,
          mapModel: model,
        ),
      );
    } catch (e) {
      emit(
        state.copyWith(
          status: MapStatus.error,
          errorMessage: 'Could not switch map mode: $e',
        ),
      );
    }
  }

  void _onConnectivityChanged(
      ConnectivityChanged event,
      Emitter<MapNavigationState> emit,
      ) {
    emit(state.copyWith(deviceIsOnline: event.isOnline));
    if (!event.isOnline && state.renderMode == RenderMode.online) {
      add(const MapModeToggled(true));
    }
  }

  void _onDownloadMapParts(
      DownloadMapParts event,
      Emitter<MapNavigationState> emit,
      ) {
    _tileProvider.downloadRegion(
      lat: event.lat,
      lon: event.long,
      minZoom: event.minZoom,
      maxZoom: event.maxZoom,
    );
  }

  /// Fragt die Standortberechtigung höchstens einmal gleichzeitig und nach
  /// erfolgreicher Freigabe gar nicht mehr an (ersetzt den alten `_positionSub`-Guard).
  Future<void> _ensureLocationPermission() {
    if (_locationPermissionGranted) return Future.value();
    return _permissionRequest ??= _requestLocationPermission().whenComplete(
          () => _permissionRequest = null,
    );
  }

  Future<void> _requestLocationPermission() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      _locationPermissionGranted =
          permission == LocationPermission.whileInUse ||
              permission == LocationPermission.always;
    } on PermissionRequestInProgressException {
      // Eine andere Stelle fragt gerade an; beim nächsten MapStarted erneut prüfen.
    }
  }

  Future<MapModel> _buildModel(bool useOffline) =>
      useOffline ? _buildOfflineModel() : _buildOnlineModel();

  Future<MapModel> _buildOfflineModel() async {
    final byteData = await rootBundle.load(kOfflineMapAsset);
    final datastore = await Mapfile.createFromContent(
      content: byteData.buffer.asUint8List(),
    );
    return MapModelHelper.createOfflineMapModel(
      datastore: datastore,
      zoomlevelRange: const ZoomlevelRange(0, 21),
    );
  }

  Future<MapModel> _buildOnlineModel() async {
    // NOTE: online tile fetching lives in mapsforge_flutter_renderer's
    // online renderer. The exact helper name can vary slightly between
    // package versions — check `apps/online_renderer_example` in the
    // mapsforge_flutter repo for the call that matches the version you
    // pinned in pubspec.yaml if this doesn't compile as-is.
    return MapModelHelper.createOnlineMapModel(
      renderer: OsmOnlineRenderer(),
      zoomlevelRange: const ZoomlevelRange(0, 20),
    );
  }

  // ---------------------------------------------------------------------------
  // Navigation / Ziel
  // ---------------------------------------------------------------------------

  void _onDevicePositionUpdated(
      DevicePositionUpdated event,
      Emitter<MapNavigationState> emit,
      ) {
    if (state.isNavigating && state.destination != null) {
      add(const NavigationStarted());
    }
  }

  void _onDestinationSelected(
      DestinationSelected event,
      Emitter<MapNavigationState> emit,
      ) {
    emit(state.copyWith(destination: event.destination, clearRoute: true));
  }

  void _onNavigationStarted(
      NavigationStarted event,
      Emitter<MapNavigationState> emit,
      ) {
    if (state.currentRoutePoint == null || state.destination == null) {
      emit(
        state.copyWith(
          errorMessage: 'Pick a destination and wait for a GPS fix first.',
        ),
      );
      return;
    }
    emit(state.copyWith(isNavigating: true, clearError: true));
  }

  void _onNavigationStopped(
      NavigationStopped event,
      Emitter<MapNavigationState> emit,
      ) {
    emit(state.copyWith(isNavigating: false, clearRoute: true));
  }

  // ---------------------------------------------------------------------------
  // GPS-Service starten / stoppen
  // ---------------------------------------------------------------------------

  Future<void> _onCheckGPS(
      CheckGPSAvailable event,
      Emitter<MapNavigationState> emit,
      ) async {
    // Mehrere CheckGPSAvailable-Events laufen parallel (Bloc-Standard). Damit nicht jedes einen
    // eigenen Berechtigungsdialog startet, teilen sich alle die gerade laufende Prüfung.
    final enabled = await (_gpsCheck ??= _gpsProvider
        .checkServiceEnabled()
        .whenComplete(() => _gpsCheck = null));
    emit(state.copyWith(gpsAvailable: enabled));
  }

  Future<void> _onStartGPSUpdate(
      StartGPSUpdate event,
      Emitter<MapNavigationState> emit,
      ) async {
    resetTrackingVariables();
    emit(state.copyWith(status: MapStatus.loading, clearError: true));

    await _initDem();
    await _permissionRequest; // läuft gerade ein Berechtigungsdialog, erst dessen Ende abwarten

    emit(state.copyWith(movementDuration: 0, totalDuration: 0));
    await _startGpsTracking(state.activityModel);
    _gpsProvider.getPositionUpdates(updatePosition, errorPosition);
    emit(state.copyWith(status: MapStatus.tracking));
  }

  Future<void> _onStopGPSUpdate(StopGPSUpdate event, Emitter<MapNavigationState> emit,) async {
    await _stopGpsTracking();
    if (event.exitApplication) {
      if (Platform.isAndroid) {
        SystemNavigator.pop(); // graceful exit on Android
      } else {
        exit(0); // iOS (App Store guidelines discourage this, but it works)
      }
    }
    emit(state.copyWith(status: MapStatus.idle));
  }

  Future<void> _onSelectActivityModel(SelectActivityModel event, Emitter<MapNavigationState> emit,) async {
    emit(state.copyWith(activityModel: event.activityModel));
    await _restartTrackingForActivity(event.activityModel);
  }

  Future<void> _restartTrackingForActivity(ActivityModel selected) async {
    if (state.status != MapStatus.tracking) return;
    await _stopGpsTracking();
    await _startGpsTracking(selected);
    await _gpsProvider.getPositionUpdates(updatePosition, errorPosition);
  }

  Future<void> _startGpsTracking(ActivityModel model) async {
    final name = ActivityProfile.activityModelName(model);
    if (state.energySaving) {
      await _gpsProvider.startTrackingEnergySaving(name);
    } else {
      await _gpsProvider.startTracking(name);
    }
  }

  Future<void> _stopGpsTracking() async {
    if (state.energySaving) {
      await _gpsProvider.stopTrackingEnergySaving();
    } else {
      await _gpsProvider.stopTracking();
    }
  }

  Future<void> _onDebug(Debug event, Emitter<MapNavigationState> emit) async {
    await _gpsProvider.stopTracking();
    resetTrackingInternals();
    await _gpsProvider.startMockEnergySaving();
  }

  // ---------------------------------------------------------------------------
  // Aufzeichnung
  // ---------------------------------------------------------------------------

  Future<void> _onSwitchRecording(
      SwitchRecording event,
      Emitter<MapNavigationState> emit,
      ) async {
    allowDem = event.demDownload;
    final selectedActivityModel = event.activityModel;
    if (selectedActivityModel != null &&
        selectedActivityModel != state.activityModel) {
      await _restartTrackingForActivity(selectedActivityModel);
    }

    if (state.isRecording) {
      final elapsed = _watch.elapsedMilliseconds;
      _watch.stop();
      emit(
        state.copyWith(
          isRecording: false,
          activityModel: selectedActivityModel,
          totalDuration: elapsed,
        ),
      );
      return;
    }

    final replacingLoadedRoute = state.isRouteLoaded;
    _watch
      ..reset()
      ..start();
    if (replacingLoadedRoute) {
      resetTrackingInternals();
    } else {
      _trackingStartTimeMs = null;
      _lastPositionTimeMs = null;
      _movementDurationMs = 0;
    }

    final position = replacingLoadedRoute ? null : state.currentPosition;
    final points = replacingLoadedRoute
        ? <LatLng>[]
        : List<LatLng>.from(state.trackingPoints);
    final routePoints = replacingLoadedRoute
        ? <RoutePoint>[]
        : List<RoutePoint>.from(state.recordedRoutePoints);
    if (position != null) {
      if (points.isEmpty) points.add(LatLng(position.lat, position.lon));
      if (routePoints.isEmpty) routePoints.add(_toRoutePoint(position));
    }

    emit(
      state.copyWith(
        isRecording: true,
        clearRoute: replacingLoadedRoute,
        clearCurrentPosition: replacingLoadedRoute,
        activityModel: selectedActivityModel,
        movementDuration: 0,
        totalDuration: 0,
        trackingPoints: points,
        recordedRoutePoints: routePoints,
        routeStats: replacingLoadedRoute ? const RouteStats() : state.routeStats,
      ),
    );
  }

  Future<void> _onSaveRecordedTrack(
      SaveRecordedTrack event,
      Emitter<MapNavigationState> emit,
      ) async {
    if (state.isRouteLoaded || state.recordedRoutePoints.isEmpty) return;
    final totalDuration = _watch.isRunning
        ? _watch.elapsedMilliseconds
        : state.totalDuration;
    _watch
      ..stop()
      ..reset();
    final route = RouteResult()
      ..name = event.name.trim()
      ..date = DateTime.now();
    route.routePoints.addAll(state.recordedRoutePoints);
    _routeBloc.add(SaveTrack(route));
    emit(
      state.copyWith(
        status: MapStatus.idle,
        isRecording: false,
        isRouteLoaded: false,
        totalDuration: totalDuration,
        route: route,
        trackingPoints: const [],
        recordedRoutePoints: const [],
      ),
    );
  }

  void _onDiscardRecordedTrack(
      DiscardRecordedTrack event,
      Emitter<MapNavigationState> emit,
      ) {
    _watch
      ..stop()
      ..reset();
    _routeBloc.discardTemporaryWaypoints();
    emit(
      state.copyWith(
        isRecording: false,
        movementDuration: 0,
        totalDuration: 0,
        trackingPoints: const [],
        recordedRoutePoints: const [],
        routeStats: const RouteStats(),
        clearRoute: true,
      ),
    );
  }

  void _onLoadRouteResult(
      LoadRouteResult event,
      Emitter<MapNavigationState> emit,
      ) {
    _speedSampleCount = 0;
    _speedTotalMps = 0;

    final points = event.routeResult.routePoints.toList();
    if (points.isEmpty) {
      emit(
        state.copyWith(
          route: event.routeResult,
          isRouteLoaded: true,
          trackingPoints: const [],
          recordedRoutePoints: const [],
          routeStats: const RouteStats(),
          clearCurrentPosition: true,
          clearError: true,
        ),
      );
      return;
    }

    final first = points.first;
    double distance = 0;
    double ascent = 0;
    double descent = 0;
    double speedTotal = 0;
    double altRef = first.altitude;
    double minAltitude = first.altitude;
    double maxAltitude = first.altitude;
    double minSpeed = first.speed;
    double maxSpeed = first.speed;
    RoutePoint? previous;
    for (final point in points) {
      minAltitude = math.min(minAltitude, point.altitude);
      maxAltitude = math.max(maxAltitude, point.altitude);
      minSpeed = math.min(minSpeed, point.speed);
      maxSpeed = math.max(maxSpeed, point.speed);
      speedTotal += point.speed;
      if (previous != null) {
        distance += Geolocator.distanceBetween(
          previous.latitude,
          previous.longitude,
          point.latitude,
          point.longitude,
        );
        // Auf-/Abstieg mit Hysterese statt jede kleine Differenz aufzusummieren
        final altitudeDifference = point.altitude - altRef;
        if (altitudeDifference.abs() >= _loadAltHysteresisMeters) {
          if (altitudeDifference > 0) {
            ascent += altitudeDifference;
          } else {
            descent -= altitudeDifference;
          }
          altRef = point.altitude;
        }
      }
      previous = point;
    }
    _speedSampleCount = points.length;
    _speedTotalMps = speedTotal;

    final track = points
        .map((point) => LatLng(point.latitude, point.longitude))
        .toList();
    final last = points.last;
    emit(
      state.copyWith(
        route: event.routeResult,
        isRouteLoaded: true,
        trackingPoints: track,
        recordedRoutePoints: points,
        currentPosition: FusionUpdate(
          id: 1,
          lat: last.latitude,
          lon: last.longitude,
          time: last.time.millisecondsSinceEpoch,
          speedMps: last.speed,
          alt: last.altitude,
          yawRadians: last.yawRad,
          horizontalAccuracyMeters: last.accuracy,
          heading: _radiansToDegrees(last.yawRad),
        ),
        routeStats: RouteStats(
          totalDistance: distance,
          totalAscent: ascent,
          totalDescent: descent,
          highestPoint: maxAltitude,
          lowestPoint: minAltitude,
          avgSpeed: speedTotal / points.length,
          minSpeed: minSpeed,
          maxSpeed: maxSpeed,
          trackingPoints: track,
        ),
        clearError: true,
      ),
    );
  }

  void _resetTracking(ResetState event, Emitter<MapNavigationState> emit) {
    resetTrackingVariables();
    emit(
      state.copyWith(
        routeStats: state.routeStats.copyWith(
          totalDistance: 0,
          totalAscent: 0,
          totalDescent: 0,
          maxSpeed: 0,
          avgSpeed: 0,
          minSpeed: 0,
          speed: 0,
          lowestPoint: 0,
          highestPoint: 0,
        ),
        movementDuration: 0,
        totalDuration: 0,
      ),
    );
  }

  void resetTrackingVariables() {
    _lastDistancePosition = null;
    _trackingStartTimeMs = null;
    _lastPositionTimeMs = null;
    _movementDurationMs = 0;
    _lastProcessedId = 0;
    _altRef = null;
    _anchorLat = null;
    _anchorLon = null;
    _altWindow.clear();
    _altFromDem = null;
  }

  void resetTrackingInternals() {
    resetTrackingVariables();
    _speedSampleCount = 0;
    _speedTotalMps = 0;
  }

  // ---------------------------------------------------------------------------
  // Positions-Updates
  // ---------------------------------------------------------------------------

  void errorPosition(String message) {
    add(
      PositionUpdate(
        FusionUpdate(
          id: 0,
          lat: 0,
          lon: 0,
          time: 0,
          speedMps: 0,
          alt: 0,
          yawRadians: 0,
          horizontalAccuracyMeters: 0,
          heading: 0,
        ),
      ),
    );
  }

  void updatePosition(FusionUpdate pos) {
    add(PositionUpdate(pos));
  }

  void updateMoving(bool moving) {
    add(MovingUpdate(moving));
  }

  void _onMovingUpdate(MovingUpdate event, Emitter<MapNavigationState> emit) {
    emit(state.copyWith(isMoving: event.moving));
  }

  void _onPositionUpdate(
      PositionUpdate event,
      Emitter<MapNavigationState> emit,
      ) {
    if (updatesPending) {
      _recordEditor.addToBuffer(event.position);
      return;
    }

    // Gepufferte Updates zuerst, das aktuelle Event zuletzt
    final p = _run([..._takeBuffered(), event.position]);

    emit(
      state.copyWith(
        currentPosition: p.position,
        routeStats: _buildStats(state.routeStats, p),
        movementDuration: p.movementDuration,
        totalDuration: p.totalDuration,
        trackingPoints: p.newTrack.isEmpty
            ? null
            : [...state.trackingPoints, ...p.newTrack],
        recordedRoutePoints: p.newPoints.isEmpty
            ? null
            : [...state.recordedRoutePoints, ...p.newPoints],
      ),
    );
  }

  void _onAddMissing(AddMissing event, Emitter<MapNavigationState> emit) {
    final FusionUpdate? latest;
    if (event.points.isEmpty) {
      latest = state.currentPosition;
    } else {
      final last = event.points.last;
      latest = FusionUpdate(
        id: last.iId == 0 ? state.currentPosition?.id ?? 0 : last.iId,
        lat: last.latitude,
        lon: last.longitude,
        time: last.time.millisecondsSinceEpoch,
        speedMps: last.speed,
        yawRadians: last.yawRad,
        horizontalAccuracyMeters: last.accuracy,
        alt: last.altitude,
        heading: _radiansToDegrees(last.yawRad),
        isGpsUpdate: true,
      );
    }
    emit(
      state.copyWith(
        currentPosition: latest,
        trackingPoints: event.recPoints,
        recordedRoutePoints: event.points,
        routeStats: event.routeStats,
      ),
    );
    updatesPending = false;
  }

  /// Für den Resume-Pfad: berechnet die versäumten Updates ohne emit.
  (List<RoutePoint>, List<LatLng>, RouteStats) calculateRouteStats(
      List<FusionUpdate> updates,
      ) {
    final sorted = List<FusionUpdate>.from(updates)
      ..sort((a, b) => a.id.compareTo(b.id));
    final p = _run(sorted);

    final track = [...state.trackingPoints, ...p.newTrack];
    final points = [...state.recordedRoutePoints, ...p.newPoints];
    final stats = _buildStats(state.routeStats, p);

    _recordEditor.recordedPoints = track;
    _recordEditor.routeStats = stats;
    return (points, track, stats);
  }

  List<FusionUpdate> _takeBuffered() {
    final buffered = List<FusionUpdate>.from(_recordEditor.buffer)
      ..sort((a, b) => a.id.compareTo(b.id));
    _recordEditor.clearBuffer();
    return buffered;
  }

  _Progress _run(Iterable<FusionUpdate> updates) {
    final p = _Progress(
      state.routeStats,
      state.currentPosition,
      state.movementDuration,
      state.totalDuration,
    );
    final isRecording = state.isRecording;
    for (final u in updates) {
      _step(p, u, isRecording: isRecording);
    }
    return p;
  }

  RouteStats _buildStats(RouteStats base, _Progress p) => base.copyWith(
    speed: p.speed,
    minSpeed: p.minSpeed,
    maxSpeed: p.maxSpeed,
    avgSpeed: _speedSampleCount == 0
        ? base.avgSpeed
        : _speedTotalMps / _speedSampleCount,
    totalDistance: p.distance,
    totalAscent: p.ascent,
    totalDescent: p.descent,
    highestPoint: p.highest,
    lowestPoint: p.lowest,
  );

  // ---------------------------------------------------------------------------
  // Berechnungslogik (einzige Stelle: _step)
  // ---------------------------------------------------------------------------

  /// Verarbeitet genau ein Update.
  void _step(_Progress p, FusionUpdate u, {required bool isRecording}) {
    // Fehler-Event überspringen
    if (u.id == 0 && u.time == 0) return;

    final profile = ActivityProfile.of(state.activityModel);

    // Neue Session: nativer Zähler neu gestartet (ID 1, z. B. Mock oder Service-Neustart)
    // oder die Zeit läuft rückwärts (simulierte Zeit des Mocks war weiter als die echte Uhr)
    final last = _lastDistancePosition;
    if (u.id == 1 || (last != null && u.time < last.time)) {
      resetTrackingInternals();
      p.position = null;
    }

    // Bereits verarbeitete Updates überspringen
    if (u.id != 0 && u.id <= _lastProcessedId) return;
    if (u.id > _lastProcessedId) _lastProcessedId = u.id;

    final previous = _lastDistancePosition ?? p.position;
    final horizontal = previous == null
        ? 0.0
        : Calculator.horizontalDistance(
      u.lat,
      u.lon,
      previous.lat,
      previous.lon,
    );
    final plausibleDistance = _plausibleDistance(u, previous);
    final speedMps = _sanitizeSpeedMps(u, horizontal, plausibleDistance);

    p.position = u.copyWith(speedMps: speedMps);
    p.speed = u.speedMps;

    if (isRecording) {
      final durations = _updateDurations(
        u.time,
        movementDetected:
        state.isMoving ||
            speedMps > 0.0 ||
            horizontal > minMovementThreshold,
      );
      p.movementDuration = durations.$1;
      p.totalDuration = durations.$2;
    }

    if (!u.isGpsUpdate) return;

    if (_demDownloadAllowed) {
      _ensureDem(
        u.originalGpsLatitude ?? u.lat,
        u.originalGpsLongitude ?? u.lon,
      );
    }

    // Geschwindigkeit
    if (u.speedMps > p.maxSpeed) {
      p.maxSpeed = u.speedMps;
    } else if (u.speedMps < p.minSpeed && u.speedMps > 0) {
      p.minSpeed = u.speedMps;
    }
    _speedSampleCount++;
    _speedTotalMps += u.speedMps;

    _lastDistancePosition = u;

    // Erster Fix oder unplausibler Sprung: weder Höhe noch Distanz noch Punkt zählen
    if (previous == null || horizontal > plausibleDistance) return;

    // "In Bewegung" nach der Doppler-Geschwindigkeit des GPS, unabhängig vom Filterzustand
    final moving =
        (u.originalGpsSpeedMps ?? u.speedMps) > profile.movingSpeedMps;

    // Höhe: Extremwerte immer, Auf-/Abstieg nur während der Aufzeichnung
    final alt = _altitudeFor(u, profile);
    final hysteresis = _altFromDem == true
        ? profile.demHysteresisMeters
        : profile.altHysteresisMeters;
    if (alt != null) {
      if (alt > p.highest) p.highest = alt;
      if (alt < p.lowest || p.lowest == 0) p.lowest = alt;
    }

    if (!isRecording) return;

    // Auf-/Abstieg: Median-Glättung + Hysterese. Bei GPS-Höhe nur während der Bewegung. Im
    // Stillstand (z. B. beim Drehen des Handys) wird nichts gezählt, die Referenz bleibt aber
    // stehen: Würde man sie nachziehen, gingen langsame Anstiege (Schieben) verloren, schnelle
    // Abstiege nicht, und Auf- und Abstieg wären auf einer Runde ungleich. Die Modellhöhe
    // hängt nur von der Position ab, dort fällt das Gate weg.
    if (alt != null) {
      final ref = _altRef ??= alt;
      if (_altFromDem == true || moving) {
        final delta = alt - ref;
        if (delta.abs() > 100.0) {
          _altRef = alt; // Ausreißer: Referenz neu setzen, nichts zählen
        } else if (delta.abs() >= hysteresis) {
          if (delta > 0) {
            p.ascent += delta;
          } else {
            p.descent -= delta;
          }
          _altRef = alt;
        }
      }
    }

    // Distanz: Anker-Verfahren auf den Original-GPS-Positionen. Unabhängig von Filterzustand
    // und Geschwindigkeitsregeln; Stillstands-Jitter bleibt unter der Schwelle, und verpasste
    // Strecke wird beim nächsten Fix nachgeholt.
    final gLat = u.originalGpsLatitude ?? u.lat;
    final gLon = u.originalGpsLongitude ?? u.lon;
    final aLat = _anchorLat;
    final aLon = _anchorLon;
    if (aLat == null || aLon == null) {
      _anchorLat = gLat;
      _anchorLon = gLon;
    } else {
      final d = Calculator.horizontalDistance(gLat, gLon, aLat, aLon);
      final minMove = math.max(
        profile.minMoveMeters,
        u.horizontalAccuracyMeters * 0.6,
      );
      if (d >= minMove) {
        p.distance += d;
        _anchorLat = gLat;
        _anchorLon = gLon;
      }
    }

    p.newTrack.add(LatLng(u.lat, u.lon));
    p.newPoints.add(_toRoutePoint(u, altitude: _altFromDem == true ? alt : null));
  }

  /// Größte Strecke zwischen zwei Fixes, die noch als plausibel gilt.
  double _plausibleDistance(FusionUpdate u, FusionUpdate? previous) {
    final accuracyAllowance = u.horizontalAccuracyMeters * 2.0;
    final elapsedSeconds = previous == null
        ? 0.0
        : math.max(0.0, (u.time - previous.time) / 1000.0);
    final speedAllowance =
        (u.originalGpsSpeedMps ?? u.speedMps) * math.max(10.0, elapsedSeconds) +
            accuracyAllowance;
    return math.max(
      minMovementThreshold,
      math.max(accuracyAllowance, speedAllowance),
    );
  }

  double _sanitizeSpeedMps(
      FusionUpdate u,
      double horizontal,
      double plausibleDistance,
      ) {
    double rawSpeedMps = u.speedMps;
    if (rawSpeedMps == 0 && (u.originalGpsSpeedMps ?? 0) > 0) {
      rawSpeedMps = u.originalGpsSpeedMps!;
    }
    if (rawSpeedMps <= 0.25) return 0.0;
    if (horizontal <= plausibleDistance && rawSpeedMps < 1.0) return 0.0;
    return rawSpeedMps;
  }

  (int, int) _updateDurations(
      int timestampMs, {
        required bool movementDetected,
      }) {
    if (timestampMs <= 0) {
      return (state.movementDuration, state.totalDuration);
    }

    if (_trackingStartTimeMs == null ||
        (_lastPositionTimeMs != null && timestampMs < _lastPositionTimeMs!)) {
      _trackingStartTimeMs = timestampMs;
      _lastPositionTimeMs = timestampMs;
      _movementDurationMs = 0;
      return (0, 0);
    }

    final previousTimestamp = _lastPositionTimeMs;
    if (previousTimestamp != null) {
      final elapsedMs = timestampMs - previousTimestamp;
      if (elapsedMs > 0 && movementDetected) {
        _movementDurationMs += elapsedMs;
      }
    }
    _lastPositionTimeMs = timestampMs;
    return (_movementDurationMs, timestampMs - _trackingStartTimeMs!);
  }

  RoutePoint _toRoutePoint(FusionUpdate u, {double? altitude}) => RoutePoint(
    u.lat,
    u.lon,
    altitude ?? u.alt,
    u.yawRadians,
    u.speedMps,
    u.horizontalAccuracyMeters,
    DateTime.fromMillisecondsSinceEpoch(u.time),
    u.originalGpsLatitude ?? 0,
    u.originalGpsLongitude ?? 0,
    u.originalGpsAltitudeMeters ?? 0,
    u.originalGpsBearingRadians ?? 0,
    u.originalGpsSpeedMps ?? 0,
  )..iId = u.id;

  double _radiansToDegrees(double radians) {
    final degrees = (radians * 180.0 / math.pi) % 360.0;
    return degrees < 0 ? degrees + 360.0 : degrees;
  }

  // ---------------------------------------------------------------------------
  // Höhenmodell (DEM)
  // ---------------------------------------------------------------------------

  bool get _demDownloadAllowed {
    final type = BasicConverter.convertIntToDemType(
      ConfigurationService().config!.demType,
    );
    return type == DemDownloadType.always ||
        (type == DemDownloadType.ask && allowDem!);
  }

  /// Legt Höhenmodell und Downloader im gemeinsamen Ordner an (einmalig).
  Future<void> _initDem() async {
    if (_dem != null && _demDownloader != null) return;
    try {
      final dir = await DemDownloadProvider.defaultDirectory();
      final dem = _dem ??= DemProvider();
      dem.dir ??= dir.path;
      final downloader = _demDownloader ??= DemDownloadProvider(
        dir: dir,
        dem: dem,
      );
      debugPrint(
        'DEM: Ordner ${dir.path}, installierte Kacheln: '
            '${downloader.installedTiles().map((t) => t.name).toList()}',
      );
    } catch (e) {
      log.warning('Höhenmodell nicht verfügbar: $e');
    }
  }

  /// Lädt fehlende Kacheln um die Position nach (nur im WLAN, prüft selten erneut).
  void _ensureDem(double lat, double lon) {
    final d = _demDownloader;
    if (d == null) return;
    d
        .ensureAround(lat, lon, allowMobileData: true)
        .then((_) {
      if (d.lastError != null) {
        debugPrint('DEM-Download Fehler: ${d.lastError}');
      }
    })
        .catchError((Object e) => debugPrint('DEM-Download: $e'));
  }

  /// Median der letzten [windowSize] Werte.
  double _median(double value, int windowSize) {
    _altWindow.add(value);
    if (_altWindow.length > windowSize) {
      _altWindow.removeRange(0, _altWindow.length - windowSize);
    }
    final sorted = List<double>.from(_altWindow)..sort();
    return sorted[sorted.length ~/ 2];
  }

  /// Höhe für die Statistik: bevorzugt aus dem Höhenmodell an der Roh-GPS-Position, sonst die
  /// rohe GPS-Höhe. Bei einem Quellenwechsel werden Fenster und Referenz zurückgesetzt, weil
  /// die Höhenbezüge um bis zu ~50 m abweichen können.
  double? _altitudeFor(FusionUpdate u, ActivityProfile profile) {
    double? dem;
    try {
      dem = _dem?.elevation(
        u.originalGpsLatitude ?? u.lat,
        u.originalGpsLongitude ?? u.lon,
      );
    } catch (_) {
      dem = null;
    }
    final fromDem = dem != null;
    if (_altFromDem != fromDem) {
      debugPrint(
        'Höhenquelle: ${fromDem ? 'Höhenmodell' : 'GPS-Höhe'} (Update ${u.id})',
      );
      _altFromDem = fromDem;
      _altWindow.clear();
      _altRef = null;
    }
    if (dem != null) return _median(dem, profile.demMedianWindow);
    return _smoothedGpsAltitude(u, profile.altMedianWindow);
  }

  /// Fallback ohne Höhenmodell: Median der rohen GPS-Höhe (sonst fusionierte Höhe).
  double? _smoothedGpsAltitude(FusionUpdate u, int windowSize) {
    final raw = u.originalGpsAltitudeMeters;
    final alt = (raw != null && raw != 0) ? raw : u.alt;
    if (alt == 0) return null;
    return _median(alt, windowSize);
  }

  // ---------------------------------------------------------------------------
  // App-Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) async {
    if (lifecycle == AppLifecycleState.resumed) {
      await _handleResume();
    } else if ((lifecycle == AppLifecycleState.inactive ||
        lifecycle == AppLifecycleState.paused) &&
        state.isRecording) {
      // inactive / paused: Updates puffern, bis die App wieder im Vordergrund ist
      updatesPending = true;
    }
  }

  Future<void> _handleResume() async {
    if (!state.isRecording) {
      await _gpsProvider.acknowledgeAllPendingUpdates();
      return;
    }

    updatesPending = true;
    final pending = [...await _gpsProvider.getPendingUpdates()]
      ..sort((a, b) => a.id.compareTo(b.id));
    final lastId = pending.isEmpty ? 0 : pending.last.id;

    final missed = [...pending, ..._recordEditor.buffer]
      ..sort((a, b) => a.id.compareTo(b.id));
    _recordEditor.clearBuffer();

    if (missed.isNotEmpty) {
      final result = calculateRouteStats(missed);
      add(AddMissing(result.$1, result.$2, result.$3));
      await _gpsProvider.acknowledgePendingUpdates(lastId);
    }
    updatesPending = false;
  }

  @override
  Future<void> close() async {
    WidgetsBinding.instance.removeObserver(this);
    await _connectivitySub?.cancel();
    _routingService.dispose();
    _dem?.close();
    _demDownloader?.dispose();
    state.mapModel?.dispose();
    return super.close();
  }
}

class _Progress {
  _Progress(
      RouteStats s,
      this.position,
      this.movementDuration,
      this.totalDuration,
      ) : speed = s.speed,
        minSpeed = s.minSpeed,
        maxSpeed = s.maxSpeed,
        distance = s.totalDistance,
        ascent = s.totalAscent,
        descent = s.totalDescent,
        highest = s.highestPoint,
        lowest = s.lowestPoint;

  FusionUpdate? position;
  int movementDuration;
  int totalDuration;
  double speed, minSpeed, maxSpeed, distance, ascent, descent, highest, lowest;
  final newTrack = <LatLng>[];
  final newPoints = <RoutePoint>[];
}