import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:be_on_top/businesslayer/basic/basicFunctions.dart';
import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/businesslayer/configurationService.dart';
import 'package:be_on_top/businesslayer/gps/gpsProvider.dart';
import 'package:be_on_top/businesslayer/routingProvider.dart';
import 'package:be_on_top/businesslayer/track/trackHandler.dart';
import 'package:be_on_top/datalayer/demProvider.dart';
import 'package:be_on_top/datalayer/demDownloadProvider.dart';
import 'package:be_on_top/datalayer/tileProvider.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/fustionUpdate.dart';
import 'package:be_on_top/domainlayer/routePoint.dart';
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/domainlayer/routeStats.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeEvent.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, ValueListenable, ValueNotifier;
import 'package:flutter/services.dart'
    show PlatformException, rootBundle, SystemNavigator;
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
import 'appendOnlyList.dart';
import 'trackingEngine.dart';
import 'gpsElevationComparison.dart';
import 'package:logging/logging.dart';

const String kOfflineMapAsset = 'assets/maps/openhiking-austria.map';

/// Dateiname der entpackten Karte im App-Ordner. Bei einer neuen Karte im
/// Asset die Versionsnummer erhöhen, dann wird sie neu kopiert.
const String kOfflineMapFileName = 'openhiking-austria-v1.map';
final log = Logger('MapLogger');

typedef GpsElevationDiagnostics = ({
  GpsElevationComparisonSnapshot? current,
  GpsElevationComparisonSnapshot? lastReplay,
});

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
    on<RouteWaypointsVisibilityChanged>(_onRouteWaypointsVisibilityChanged);
    on<WaypointSelected>(_onWaypointSelected);
    on<WaypointInfoOverlayDismissed>(_onWaypointInfoOverlayDismissed);
    on<WaypointPhotoNavigationRequested>(_onWaypointPhotoNavigationRequested);
    on<SelectActivityModel>(_onSelectActivityModel);
    on<AddMissing>(_onAddMissing);
    on<Debug>(_onDebug);
    on<MapReady>(_onMapReady);
    on<DownloadMapParts>(_onDownloadMapParts);
    on<DownloadProgressUpdated>(_onDownloadProgressUpdated);
    on<DownloadFinished>(_onDownloadFinished);
    on<DownloadFailed>(_onDownloadFailed);
    _connectivitySub = Connectivity().onConnectivityChanged.listen(
      (results) => add(ConnectivityChanged(_isOnline(results))),
    );
  }

  void _onDownloadProgressUpdated(
    DownloadProgressUpdated event,
    Emitter<MapNavigationState> emit,
  ) {
    emit(
      state.copyWith(
        dlStatus: DownloadStatus.running,
        downloadPulseOn: !state.downloadPulseOn,
      ),
    );
  }

  void _onDownloadFinished(
    DownloadFinished event,
    Emitter<MapNavigationState> emit,
  ) {
    _downloadPulseTimer?.cancel();
    _downloadPulseTimer = null;
    emit(
      state.copyWith(
        dlStatus: DownloadStatus.finished,
        downloadProgress: 1,
        downloadPulseOn: false,
        renderMode: RenderMode.offline,
      ),
    );
  }

  void _onDownloadFailed(
    DownloadFailed event,
    Emitter<MapNavigationState> emit,
  ) {
    _downloadPulseTimer?.cancel();
    _downloadPulseTimer = null;
    emit(
      state.copyWith(
        dlStatus: DownloadStatus.failed,
        downloadPulseOn: false,
        errorMessage: event.message,
      ),
    );
  }

  final RouteBloc _routeBloc;
  final RoutingService _routingService;
  final GPSProvider _gpsProvider;
  final TileProvider _tileProvider;
  TileProvider get tileProvider => _tileProvider;
  final Stopwatch _watch = Stopwatch();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<dynamic>? _downloadSub;
  Timer? _downloadPulseTimer;
  DemProvider? _dem;
  DemDownloadProvider? _demDownloader;

  (Object?, int) get terrainDataVersion => (_dem, _dem?.revision ?? 0);
  double? terrainElevationAt(double latitude, double longitude) =>
      _dem?.elevation(latitude, longitude);

  /// Berechnungslogik (Distanz, Höhe, Geschwindigkeit, Dauer), ohne Bloc-Bezug.
  late final TrackingEngine _engine = TrackingEngine(
    elevationAt: (lat, lon) => _dem?.elevation(lat, lon),
    onGpsFix: _ensureDem,
    compareGpsElevation: kDebugMode,
    replayElevationAt: kDebugMode
        ? (lat, lon) => _dem?.elevationUncached(lat, lon)
        : null,
  );

  late final _gpsElevationDiagnostics = ValueNotifier<GpsElevationDiagnostics>((
    current: null,
    lastReplay: null,
  ));
  ValueListenable<GpsElevationDiagnostics> get gpsElevationDiagnostics =>
      _gpsElevationDiagnostics;

  void _publishGpsElevationDiagnostics() {
    if (!kDebugMode) return;
    // Ein Replay-Fix kann für die Diagnose gültig sein, ohne den offiziellen State zu ändern.
    _gpsElevationDiagnostics.value = (
      current: _engine.gpsElevationComparison,
      lastReplay: _engine.lastReplayElevationComparison,
    );
  }

  bool updatesPending = false;
  RouteStats? _unclosedRecordingStats;
  bool? allowDem;
  bool _locationPermissionGranted = false;
  Future<void>? _permissionRequest;
  Future<bool>? _gpsCheck;

  /// Ein `StartGPSUpdate` läuft gerade. Weitere werden ignoriert, damit
  /// Tracking-Variablen nicht mitten in der Verarbeitung zurückgesetzt und
  /// Positions-Callbacks nicht mehrfach registriert werden.
  bool _gpsStarting = false;

  /// Tracking und Positions-Callbacks sind beim [GPSProvider] aktiv.
  bool _gpsTrackingActive = false;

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
      final previousModel = state.mapModel;
      final model = await _buildModel(useOffline);
      emit(
        state.copyWith(
          status: MapStatus.ready,
          renderMode: useOffline ? RenderMode.offline : RenderMode.online,
          deviceIsOnline: deviceIsOnline,
          mapModel: model,
        ),
      );
      _disposeLater(previousModel);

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
      final previousModel = state.mapModel;
      final model = await _buildModel(event.useOffline);
      emit(
        state.copyWith(
          status: MapStatus.ready,
          renderMode: event.useOffline ? RenderMode.offline : RenderMode.online,
          mapModel: model,
        ),
      );
      _disposeLater(previousModel);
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
    if (event.isOnline && !state.deviceIsOnline) {
      _tileProvider.retryFailedTiles();
    }
    emit(state.copyWith(deviceIsOnline: event.isOnline));
    if (!event.isOnline && state.renderMode == RenderMode.online) {
      add(const MapModeToggled(true));
    }
  }

  void _onDownloadMapParts(
    DownloadMapParts event,
    Emitter<MapNavigationState> emit,
  ) {
    _downloadSub?.cancel();
    emit(
      state.copyWith(
        dlStatus: DownloadStatus.running,
        downloadProgress: 0,
        clearError: true,
      ),
    );

    _downloadSub = _tileProvider
        .downloadRegion(
          lat: event.lat,
          lon: event.long,
          minZoom: event.minZoom,
          maxZoom: event.maxZoom,
          urlTemplate: event.urlTemplate,
        )
        .listen(
          (_) => add(const DownloadProgressUpdated()),
          onDone: () => add(const DownloadFinished()),
          onError: (Object error, StackTrace stackTrace) =>
              add(DownloadFailed(error.toString())),
        );
    _downloadPulseTimer?.cancel();
    _downloadPulseTimer = Timer.periodic(
      const Duration(milliseconds: 450),
      (_) => add(const DownloadProgressUpdated()),
    );
  }

  /// Fragt die Standortberechtigung höchstens einmal gleichzeitig und nach
  /// erfolgreicher Freigabe gar nicht mehr an.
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

  /// Kopiert die Offline-Karte beim ersten Start aus den Assets in den
  /// App-Ordner (über `.part`-Datei, damit ein Abbruch keine halbe Karte
  /// hinterlässt). Danach wird nur noch die Datei geöffnet.
  Future<File> _ensureOfflineMapFile() async {
    final base = await DemDownloadProvider.defaultDirectory();
    final sep = Platform.pathSeparator;
    final dir = Directory('${base.path}${sep}maps');
    final target = File('${dir.path}$sep$kOfflineMapFileName');
    if (await target.exists() && await target.length() > 0) return target;

    await dir.create(recursive: true);
    final data = await rootBundle.load(kOfflineMapAsset);
    final partial = File('${target.path}.part');
    await partial.writeAsBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      flush: true,
    );
    return partial.rename(target.path);
  }

  /// Gibt ein ausgetauschtes Kartenmodell frei, mit Verzögerung, weil die UI im
  /// nächsten Frame noch das alte Modell zeichnen kann.
  void _disposeLater(MapModel? model) {
    if (model == null) return;
    unawaited(Future<void>.delayed(const Duration(seconds: 2), model.dispose));
  }

  Future<MapModel> _buildModel(bool useOffline) =>
      useOffline ? _buildOfflineModel() : _buildOnlineModel();

  Future<MapModel> _buildOfflineModel() async {
    // Aus einer Datei lesen statt die ganze Karte im Speicher zu halten:
    // mapsforge liest dann nur die gerade benötigten Blöcke.
    final file = await _ensureOfflineMapFile();
    final datastore = await Mapfile.createFromFile(filename: file.path);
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
  // GPS-Tracking
  // ---------------------------------------------------------------------------

  Future<void> _onCheckGPS(
    CheckGPSAvailable event,
    Emitter<MapNavigationState> emit,
  ) async {
    final enabled = await (_gpsCheck ??= _gpsProvider
        .checkServiceEnabled()
        .whenComplete(() => _gpsCheck = null));
    emit(state.copyWith(gpsAvailable: enabled));
  }

  Future<void> _onStartGPSUpdate(
    StartGPSUpdate event,
    Emitter<MapNavigationState> emit,
  ) async {
    if (_gpsStarting) return;
    _gpsStarting = true;
    try {
      resetTrackingVariables();
      emit(
        state.copyWith(
          status: MapStatus.loading,
          clearError: true,
          gpsConsuming: true,
        ),
      );
      await _initDem(); //eventuell verlagern
      await _permissionRequest; // läuft gerade ein Berechtigungsdialog, erst dessen Ende abwarten
      emit(state.copyWith(movementDuration: 0, totalDuration: 0));
      if (!_gpsTrackingActive) await _beginTracking(state.activityModel);
      emit(state.copyWith(status: MapStatus.tracking));
    } finally {
      _gpsStarting = false;
    }
  }

  Future<void> _onStopGPSUpdate(
    StopGPSUpdate event,
    Emitter<MapNavigationState> emit,
  ) async {
    await _endTracking();
    emit(state.copyWith(status: MapStatus.idle));

    if (event.exitApplication) {
      if (Platform.isAndroid) {
        SystemNavigator.pop(); // graceful exit on Android
      } else {
        exit(0); // iOS (App Store guidelines discourage this, but it works)
      }
    }
  }

  Future<void> _onSelectActivityModel(
    SelectActivityModel event,
    Emitter<MapNavigationState> emit,
  ) async {
    emit(state.copyWith(activityModel: event.activityModel));
    await _restartTrackingForActivity(event.activityModel);
  }

  Future<void> _restartTrackingForActivity(ActivityModel selected) async {
    if (state.status != MapStatus.tracking) return;
    await _endTracking();
    await _beginTracking(selected);
  }

  /// Startet das native Tracking und registriert die Positions-Callbacks.
  Future<void> _beginTracking(ActivityModel model) async {
    final name = ActivityProfile.activityModelName(model);
    if (state.energySaving) {
      await _gpsProvider.startTrackingEnergySaving(name);
    } else {
      await _gpsProvider.startTracking(name);
    }
    await _gpsProvider.getPositionUpdates(updatePosition, errorPosition);
    _gpsTrackingActive = true;
  }

  Future<void> _endTracking() async {
    if (state.energySaving) {
      await _gpsProvider.stopTrackingEnergySaving();
    } else {
      await _gpsProvider.stopTracking();
    }
    _gpsTrackingActive = false;
  }

  void _onMapReady(MapReady event, Emitter<MapNavigationState> emit) {
    emit(state.copyWith(mapReady: true));
  }

  Future<void> _onDebug(Debug event, Emitter<MapNavigationState> emit) async {
    emit(state.copyWith(clearError: true));
    final profile = ActivityProfile.activityModelName(state.activityModel);
    try {
      await _gpsProvider.getPositionUpdates(updatePosition, errorPosition);
      await _gpsProvider.startMockEnergySaving(
        profile,
        asset: event.asset,
        gpx: event.gpx,
      );
    } on PlatformException catch (error) {
      emit(state.copyWith(errorMessage: error.message ?? error.code));
    }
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
      _pauseRecording(emit, selectedActivityModel);
    } else {
      _startRecording(emit, selectedActivityModel);
    }
  }

  void _pauseRecording(
    Emitter<MapNavigationState> emit,
    ActivityModel? activityModel,
  ) {
    final elapsed = _watch.elapsedMilliseconds;
    _watch.stop();
    final stats = _finalizeRecordingElevation();
    _unclosedRecordingStats = stats.elevationLoopClosed
        ? state.routeStats
        : null;
    emit(
      state.copyWith(
        isRecording: false,
        activityModel: activityModel,
        totalDuration: elapsed,
        routeStats: stats,
      ),
    );
  }

  void _startRecording(
    Emitter<MapNavigationState> emit,
    ActivityModel? activityModel,
  ) {
    final startsNewTracking =
        state.isSavedRecordingDisplayed || state.recordedRoutePoints.isEmpty;
    final recordingModel = startsNewTracking
        ? activityModel ?? state.activityModel
        : state.recordingActivityModel ?? state.activityModel;
    _watch
      ..reset()
      ..start();
    if (startsNewTracking) {
      resetTrackingInternals();
    } else {
      _engine.resumeRecording();
    }

    final position = state.isRouteLoaded && startsNewTracking
        ? null
        : state.currentPosition;
    if (startsNewTracking) {
      //new Track manager
      TrackHandler().createNewRoute();
    }
    if (position != null && startsNewTracking) {
      TrackHandler().addTrackPointStart(position);
    }

    final points = startsNewTracking
        ? <LatLng>[]
        : List<LatLng>.from(state.trackingPoints);
    final routePoints = startsNewTracking
        ? <RoutePoint>[]
        : List<RoutePoint>.from(state.recordedRoutePoints);

    if (position != null) {
      if (points.isEmpty) points.add(LatLng(position.lat, position.lon));
      if (routePoints.isEmpty) {
        routePoints.add(
          _engine.recordingStartPoint(
            position,
            ActivityProfile.of(recordingModel),
          ),
        );
      }
    }

    final previousStats = _unclosedRecordingStats;
    _unclosedRecordingStats = null;
    emit(
      state.copyWith(
        isRecording: true,
        clearRoute: state.isSavedRecordingDisplayed && !state.isRouteLoaded,
        isSavedRecordingDisplayed: false,
        activityModel: activityModel,
        recordingActivityModel: recordingModel,
        movementDuration: 0,
        totalDuration: 0,
        trackingPoints: points,
        recordedRoutePoints: routePoints,
        routeStats: startsNewTracking
            ? const RouteStats()
            : previousStats == null
            ? state.routeStats
            : state.routeStats.copyWith(
                totalAscent: previousStats.totalAscent,
                totalDescent: previousStats.totalDescent,
                elevationLoopClosed: false,
              ),
      ),
    );
  }

  RouteStats _finalizeRecordingElevation() {
    final stats = state.routeStats;
    if (stats.elevationLoopClosed || state.recordedRoutePoints.isEmpty)
      return stats;
    final progress = RouteElevationProgress(
      state.recordedRoutePoints,
      profile: ActivityProfile.of(
        state.recordingActivityModel ?? state.activityModel,
      ),
    );
    if (!progress.loopClosed) return stats;
    return stats.copyWith(
      totalAscent: progress.ascent.last,
      totalDescent: progress.descent.last,
      elevationLoopClosed: true,
    );
  }

  Future<void> _onSaveRecordedTrack(
    SaveRecordedTrack event,
    Emitter<MapNavigationState> emit,
  ) async {
    if (state.recordedRoutePoints.isEmpty) return;
    final totalDuration = _watch.isRunning
        ? _watch.elapsedMilliseconds
        : state.totalDuration;
    final routeStats = _finalizeRecordingElevation();
    _watch
      ..stop()
      ..reset();
    final route = RouteResult()
      ..name = event.name.trim()
      ..date = DateTime.now()
      ..activityProfileKey = ActivityProfile.activityModelName(
        state.recordingActivityModel ?? state.activityModel,
      )
      ..durationMilliseconds = totalDuration;
    route.routeStats = routeStats;
    route.routePoints.addAll(state.recordedRoutePoints);
    _routeBloc.add(
      SaveTrack(
        route,
        saveOnline: event.saveOnline,
        saveOffline: event.saveOffline ?? !event.saveOnline,
      ),
    );
    emit(
      state.copyWith(
        status: MapStatus.idle,
        isRecording: false,
        isSavedRecordingDisplayed: true,
        totalDuration: totalDuration,
        routeStats: routeStats,
        route: state.isRouteLoaded ? null : route,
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
    TrackHandler().discardRoute();
    _unclosedRecordingStats = null;
    _routeBloc.discardTemporaryWaypoints();
    emit(
      state.copyWith(
        isRecording: false,
        movementDuration: 0,
        totalDuration: 0,
        trackingPoints: const [],
        recordedRoutePoints: const [],
        routeStats: const RouteStats(),
        isSavedRecordingDisplayed: false,
        clearRoute: !state.isRouteLoaded,
      ),
    );
  }

  void _onLoadRouteResult(
    LoadRouteResult event,
    Emitter<MapNavigationState> emit,
  ) {
    resetTrackingInternals();
    _unclosedRecordingStats = null;

    final points = event.routeResult.routePoints.toList();
    final loadedModel =
        ActivityProfile.modelForKey(event.routeResult.activityProfileKey) ??
        state.activityModel;
    if (points.isEmpty) {
      emit(
        state.copyWith(
          route: event.routeResult,
          loadedRouteActivityModel: loadedModel,
          isRouteLoaded: true,
          trackingPoints: const [],
          recordedRoutePoints: const [],
          remainingLoadedRoutePoints: const [],
          isSavedRecordingDisplayed: false,
          routeStats: const RouteStats(),
          clearCurrentPosition: true,
          clearError: true,
        ),
      );
      return;
    }

    final summary = TrackingEngine.summarize(
      points,
      profile: ActivityProfile.of(loadedModel),
    );
    _engine.seedSpeedSamples(summary.sampleCount, summary.speedTotal);

    final last = points.last;
    emit(
      state.copyWith(
        route: event.routeResult,
        loadedRouteActivityModel: loadedModel,
        isRouteLoaded: true,
        trackingPoints: const [],
        recordedRoutePoints: const [],
        remainingLoadedRoutePoints: points,
        isSavedRecordingDisplayed: false,
        currentPosition: FusionUpdate(
          id: 1,
          lat: last.latitude,
          lon: last.longitude,
          time: last.time.millisecondsSinceEpoch,
          speedMps: last.speed,
          alt: last.altitude,
          yawRadians: last.yawRad,
          horizontalAccuracyMeters: last.accuracy,
          heading: TrackingEngine.radiansToDegrees(last.yawRad),
        ),
        routeStats: summary.stats,
        clearError: true,
      ),
    );
  }

  void _resetTracking(ResetState event, Emitter<MapNavigationState> emit) {
    resetTrackingInternals();
    _unclosedRecordingStats = null;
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
          hasElevation: false,
          elevationLoopClosed: false,
        ),
        movementDuration: 0,
        totalDuration: 0,
      ),
    );
  }

  void resetTrackingVariables() {
    _engine.resetVariables();
    _publishGpsElevationDiagnostics();
  }

  void resetTrackingInternals() {
    _engine.resetAll();
    _publishGpsElevationDiagnostics();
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

  void updatePosition(FusionUpdate pos) => add(PositionUpdate(pos));

  void updateMoving(bool moving) => add(MovingUpdate(moving));

  void _onMovingUpdate(MovingUpdate event, Emitter<MapNavigationState> emit) {
    emit(state.copyWith(isMoving: event.moving));
  }

  void _onRouteWaypointsVisibilityChanged(
    RouteWaypointsVisibilityChanged event,
    Emitter<MapNavigationState> emit,
  ) {
    emit(
      state.copyWith(
        showRouteWaypoints: event.visible,
        clearSelectedWaypoint: !event.visible,
      ),
    );
  }

  void _onWaypointSelected(
    WaypointSelected event,
    Emitter<MapNavigationState> emit,
  ) {
    List<Uint8List> photos = const [];
    String? photoError;
    try {
      photos = BasicFunctions.decodePictures(event.waypoint.pictureData);
    } on FormatException catch (error, stackTrace) {
      photoError = 'Die Fotos konnten nicht geladen werden.';
      log.warning('Wegpunkt-Fotos sind ungültig.', error, stackTrace);
    }

    emit(
      state.copyWith(
        selectedWaypoint: event.waypoint,
        selectedWaypointPhotos: photos,
        selectedWaypointPhotoIndex: 0,
        waypointPhotoError: photoError,
        clearWaypointPhotoError: photoError == null,
      ),
    );
  }

  void _onWaypointInfoOverlayDismissed(
    WaypointInfoOverlayDismissed event,
    Emitter<MapNavigationState> emit,
  ) {
    emit(state.copyWith(clearSelectedWaypoint: true));
  }

  void _onWaypointPhotoNavigationRequested(
    WaypointPhotoNavigationRequested event,
    Emitter<MapNavigationState> emit,
  ) {
    final photoCount = state.selectedWaypointPhotos.length;
    if (photoCount < 2 || event.direction == 0) return;

    final direction = event.direction < 0 ? -1 : 1;
    final nextIndex =
        (state.selectedWaypointPhotoIndex + direction + photoCount) %
        photoCount;
    emit(state.copyWith(selectedWaypointPhotoIndex: nextIndex));
  }

  void _onPositionUpdate(
    PositionUpdate event,
    Emitter<MapNavigationState> emit,
  ) {
    if (updatesPending) {
      TrackHandler().addCachePoint(event.position);
      //_recordEditor.addToBuffer(event.position);
      return;
    }

    // Gepufferte Updates zuerst, das aktuelle Event zuletzt
    final updates = [..._takeBuffered(), event.position];
    final p = _process(updates);
    final remaining = TrackingEngine.consumeLoadedRoutePoints(
      state.remainingLoadedRoutePoints,
      updates,
      isRecording: state.isRecording,
    );
    if (state.isRecording) {
      TrackHandler().addTrackPoints(p.newTrack);
      TrackHandler().addTrackRoutePoints(p.newPoints);
    }

    emit(
      state.copyWith(
        currentPosition: p.position,
        routeStats: _buildStats(state.routeStats, p),
        movementDuration: p.movementDuration,
        totalDuration: p.totalDuration,
        trackingPoints: p.newTrack.isEmpty
            ? null
            : appendTo(state.trackingPoints, p.newTrack),
        recordedRoutePoints: p.newPoints.isEmpty
            ? null
            : appendTo(state.recordedRoutePoints, p.newPoints),
        remainingLoadedRoutePoints: remaining,
      ),
    );
  }

  void _onAddMissing(AddMissing event, Emitter<MapNavigationState> emit) {
    final FusionUpdate? latest;
    if (event.position != null) {
      latest = event.position;
    } else if (event.points.isEmpty) {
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
        heading: TrackingEngine.radiansToDegrees(last.yawRad),
        isGpsUpdate: true,
        originalGpsLatitude: last.origLatitude,
        originalGpsLongitude: last.origLongitude,
        originalGpsAltitudeMeters: last.origAltitude.isFinite
            ? last.origAltitude
            : null,
        useAltitudeAsRawFallback: false,
      );
    }
    emit(
      state.copyWith(
        currentPosition: latest,
        trackingPoints: event.recPoints,
        recordedRoutePoints: event.points,
        remainingLoadedRoutePoints: event.remainingLoadedRoutePoints,
        routeStats: event.routeStats,
      ),
    );
    updatesPending = false;
  }

  /// Für den Resume-Pfad: berechnet die versäumten Updates ohne emit.
  (List<RoutePoint>, List<LatLng>, RouteStats, List<RoutePoint>, FusionUpdate?)
  calculateRouteStats(
    List<FusionUpdate> updates, {
    TrackingProcessDiagnostics? diagnostics,
  }) {
    final sorted = List<FusionUpdate>.from(updates)
      ..sort((a, b) => a.id.compareTo(b.id));
    final p = _process(sorted, diagnostics: diagnostics);

    final track = appendTo(state.trackingPoints, p.newTrack);
    final points = appendTo(state.recordedRoutePoints, p.newPoints);
    final stats = _buildStats(state.routeStats, p);
    final remaining = TrackingEngine.consumeLoadedRoutePoints(
      state.remainingLoadedRoutePoints,
      sorted,
      isRecording: state.isRecording,
    );

    //_recordEditor.recordedPoints = track;
    TrackHandler().recordedPoints = track;
    TrackHandler().stats = stats;
    //_recordEditor.routeStats = stats;
    return (points, track, stats, remaining, p.position);
  }

  List<FusionUpdate> _takeBuffered() {
    if (TrackHandler().cacheIsEmpty()) return const <FusionUpdate>[];
    final buffered = TrackHandler().getSortedCache();
    TrackHandler().clearCache();
    return buffered;
  }

  TrackingProgress _process(
    Iterable<FusionUpdate> updates, {
    TrackingProcessDiagnostics? diagnostics,
  }) {
    final progress = _engine.process(
      updates,
      initial: TrackingProgress(
        state.routeStats,
        state.currentPosition,
        state.movementDuration,
        state.totalDuration,
      ),
      context: TrackingContext(
        profile: ActivityProfile.of(
          state.isRecording
              ? state.recordingActivityModel ?? state.activityModel
              : state.activityModel,
        ),
        isRecording: state.isRecording,
        isMoving: state.isMoving,
        demDownloadAllowed: _demPolicy.allowed,
      ),
      diagnostics: diagnostics,
    );
    _publishGpsElevationDiagnostics();
    return progress;
  }

  RouteStats _buildStats(RouteStats base, TrackingProgress p) => base.copyWith(
    speed: p.speed,
    minSpeed: p.minSpeed,
    maxSpeed: p.maxSpeed,
    avgSpeed: _engine.averageSpeed(fallback: base.avgSpeed),
    totalDistance: p.distance,
    totalAscent: p.ascent,
    totalDescent: p.descent,
    highestPoint: p.highest,
    lowestPoint: p.lowest,
    hasElevation: p.hasElevation,
  );

  // ---------------------------------------------------------------------------
  // Höhenmodell (DEM)
  // ---------------------------------------------------------------------------

  /// Regel für den Höhenmodell-Download, abgeleitet aus den Einstellungen:
  /// - Schalter "Höhendaten herunterladen" aus: nie.
  /// - Nur WLAN: ja, aber ohne mobile Daten.
  /// - Immer: ja, auch mit mobilen Daten.
  /// - Nachfragen: nur, wenn beim Start der Aufzeichnung zugestimmt wurde.
  ({bool allowed, bool mobileData}) get _demPolicy {
    final config = ConfigurationService().config;
    if (config == null || !config.demDownload) {
      return (allowed: false, mobileData: false);
    }

    final type = BasicConverter.convertIntToDemType(config.demType);
    if (type == DemDownloadType.wlanOnly) {
      return (allowed: true, mobileData: false);
    }
    if (type == DemDownloadType.ask) {
      return (allowed: allowDem ?? false, mobileData: true);
    }
    return (allowed: true, mobileData: true);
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

  /// Lädt fehlende Kacheln um die Position nach (prüft selten erneut). Ob
  /// mobile Daten erlaubt sind, bestimmt [_demPolicy].
  void _ensureDem(double lat, double lon) {
    final d = _demDownloader;
    if (d == null) return;
    d
        .ensureAround(lat, lon, allowMobileData: _demPolicy.mobileData)
        .then((_) {
          if (d.lastError != null) {
            debugPrint('DEM-Download Fehler: ${d.lastError}');
          }
        })
        .catchError((Object e) => debugPrint('DEM-Download: $e'));
  }

  // ---------------------------------------------------------------------------
  // App-Lifecycle
  // ---------------------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) {
      await _handleResume();
    } else if ((state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused) &&
        this.state.isRecording) {
      updatesPending = true;
    }
  }

  Future<void> _handleResume() async {
    if (!state.isRecording) {
      // Es wurde evtl. gepuffert, bevor die Aufzeichnung endete: Flag nie hängen lassen.
      updatesPending = false;
      await _gpsProvider.acknowledgeAllPendingUpdates();
      return;
    }
    try {
      final pending = [...await _gpsProvider.getPendingUpdates()];
      final cached = List<FusionUpdate>.of(TrackHandler().pointCache);
      final lastId = pending.isEmpty ? 0 : pending.last.id;

      final missed = [...pending, ...cached];
      TrackHandler().clearCache();

      if (missed.isNotEmpty) {
        final diagnostics = TrackingProcessDiagnostics();
        final result = calculateRouteStats(missed, diagnostics: diagnostics);
        final sorted = [...missed]..sort((a, b) => a.id.compareTo(b.id));
        final duplicateIds =
            sorted.length - sorted.map((update) => update.id).toSet().length;
        var eventTimeCollisions = 0;
        var measurementTimeCollisions = 0;
        var measurementTimeRegressions = 0;
        var incomparableMeasurementClocks = 0;
        var idGaps = 0;
        for (var i = 1; i < sorted.length; i++) {
          final previous = sorted[i - 1];
          final current = sorted[i];
          if (current.time == previous.time) eventTimeCollisions++;
          if (_resumeMeasurementClock(current) !=
              _resumeMeasurementClock(previous)) {
            incomparableMeasurementClocks++;
          } else {
            final currentMeasurementTime = _resumeMeasurementTimeNanos(current);
            final previousMeasurementTime = _resumeMeasurementTimeNanos(
              previous,
            );
            if (currentMeasurementTime < previousMeasurementTime) {
              measurementTimeRegressions++;
            } else if (currentMeasurementTime == previousMeasurementTime) {
              measurementTimeCollisions++;
            }
          }
          if (current.id > previous.id + 1) idGaps++;
        }
        final newRoutePointCount =
            result.$1.length - state.recordedRoutePoints.length;
        final acceptedGps = diagnostics.count('acceptedGpsFix');
        add(
          AddMissing(
            result.$1,
            result.$2,
            result.$3,
            result.$4,
            position: result.$5,
          ),
        );
        debugPrint(
          '[GPS resume] pending=${pending.length}(${_resumeIdRange(pending)}), '
          'dartCache=${cached.length}(${_resumeIdRange(cached)}), '
          'merged=${missed.length}(${_resumeIdRange(sorted)}), '
          'duplicateIds=$duplicateIds, idGapsIncludingNonGps=$idGaps, '
          'eventTimeCollisions=$eventTimeCollisions, '
          'measurementTimeCollisions=$measurementTimeCollisions, '
          'measurementTimeRegressions=$measurementTimeRegressions, '
          'incomparableMeasurementClocks=$incomparableMeasurementClocks, '
          'acceptedGps=$acceptedGps, '
          'notRecorded=${acceptedGps - newRoutePointCount}, '
          'recordedTrackPoints=${diagnostics.count('recordedTrackPoint')}, '
          'newRoutePoints=$newRoutePointCount, '
          'diagnostics={${diagnostics.summary}}',
        );
        for (final sample in diagnostics.sampleLines) {
          debugPrint(sample);
        }
        await _gpsProvider.acknowledgePendingUpdates(lastId);
      } else {
        debugPrint('[GPS resume] pending=0, dartCache=0; no missed updates.');
      }
    } finally {
      // Auch bei einer Exception wieder Positionen annehmen, sonst friert die
      // Anzeige dauerhaft ein.
      updatesPending = false;
    }
  }

  String _resumeIdRange(List<FusionUpdate> updates) => updates.isEmpty
      ? 'empty'
      : '${updates.map((update) => update.id).reduce(math.min)}..'
            '${updates.map((update) => update.id).reduce(math.max)}';

  int _resumeMeasurementTimeNanos(FusionUpdate update) =>
      update.gpsMeasurementElapsedNanos ??
      (update.gpsMeasurementElapsedMs != null
          ? update.gpsMeasurementElapsedMs! * 1000000
          : (update.gpsMeasurementTimeMs ?? update.time) * 1000000);

  String _resumeMeasurementClock(FusionUpdate update) {
    if (update.gpsMeasurementElapsedNanos != null) return 'elapsedNanos';
    if (update.gpsMeasurementElapsedMs != null) return 'elapsedMs';
    if (update.gpsMeasurementTimeMs != null) return 'wallTimeMs';
    return 'eventTimeMs';
  }

  @override
  Future<void> close() async {
    WidgetsBinding.instance.removeObserver(this);
    await _connectivitySub?.cancel();
    await _downloadSub?.cancel();
    _downloadPulseTimer?.cancel();
    _routingService.dispose();
    _dem?.close();
    _demDownloader?.dispose();
    await _tileProvider.dispose();
    state.mapModel?.dispose();
    await super.close();
    if (kDebugMode) _gpsElevationDiagnostics.dispose();
  }
}
