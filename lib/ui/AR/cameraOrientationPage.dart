import 'dart:async';
import 'dart:math' as math;

import 'package:be_on_top/state/ar/arbloc.dart';
import 'package:be_on_top/state/ar/arstate.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/view3dbloc.dart';
import 'package:be_on_top/ui/AR/arOutdoorOverlay.dart';
import 'package:be_on_top/ui/AR/arProjection.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

const _infoTitleStyle = TextStyle(
  color: Colors.white,
  fontSize: 16,
  fontWeight: FontWeight.w700,
);
const _infoBodyStyle = TextStyle(color: Colors.white70);

class CameraOrientationPage extends StatefulWidget {
  const CameraOrientationPage({super.key, this.visualPose});

  static const int screenIndex = 4;
  static const String route = '/camera-orientation';

  /// Optional input for a future image matcher. Publish null when tracking is
  /// unavailable or stale; the last image-based pose is not kept as a fallback.
  final ValueListenable<ArCameraPose?>? visualPose;

  @override
  State<CameraOrientationPage> createState() => _CameraOrientationPageState();
}

class _CameraOrientationPageState extends State<CameraOrientationPage> {
  Set<ArLayer> _layers = {...ArLayer.values};

  Future<void> _pickLayers(View3dActivity activity) async {
    final visibleLayers = [
      for (final layer in ArLayer.values)
        if ((layer != ArLayer.peaks || activity != View3dActivity.running) &&
            (showsClimbingDetails(activity) ||
                (layer != ArLayer.climbing && layer != ArLayer.viaFerrata)))
          layer,
    ];
    final draft = {..._layers};
    final selected = await showModalBottomSheet<Set<ArLayer>>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        return SafeArea(
          child: StatefulBuilder(
            builder: (context, update) => ListView(
              shrinkWrap: true,
              children: [
                for (final layer in visibleLayers)
                  SwitchListTile(
                    title: Text(layer.label),
                    value: draft.contains(layer),
                    onChanged: (enabled) => update(() {
                      if (enabled) {
                        draft.add(layer);
                      } else {
                        draft.remove(layer);
                      }
                    }),
                  ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, draft),
                    child: const Text('Übernehmen'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (mounted && selected != null) setState(() => _layers = selected);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<View3dBloc, View3dState>(
      builder: (context, state) => Scaffold(
        appBar: AppBar(
          title: const Text('Kamera / Orientierung'),
          backgroundColor: Colors.lightBlue,
          actions: [
            IconButton(
              tooltip: 'Einblendungen auswählen',
              onPressed: () => _pickLayers(state.activity),
              icon: const Icon(Icons.layers),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              _ActivityCompassBar(activity: state.activity),
              Expanded(
                child: _CameraScene(
                  state: state,
                  layers: _layers,
                  visualPose: widget.visualPose,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityCompassBar extends StatelessWidget {
  const _ActivityCompassBar({required this.activity});

  final View3dActivity activity;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(child: _ActivityPicker(activity: activity)),
          const SizedBox(width: 8),
          BlocSelector<ArBloc, ArState, double?>(
            selector: (state) {
              final attitude = state.attitude;
              if (attitude == null) return null;
              final forwardEast = -attitude.east.z;
              final forwardNorth = -attitude.north.z;
              if (forwardEast * forwardEast + forwardNorth * forwardNorth < 0.01) return null;
              return (math.atan2(forwardEast, forwardNorth) * 180 / math.pi + 360) % 360;
            },
            builder: (context, heading) => SizedBox(
              width: 124,
              child: _CompassIndicator(heading: heading),
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivityPicker extends StatelessWidget {
  const _ActivityPicker({required this.activity});

  final View3dActivity activity;

  static String _label(View3dActivity value) => switch (value) {
    View3dActivity.cycling => 'Radfahren',
    View3dActivity.mountainBiking => 'Mountainbike',
    View3dActivity.hiking => 'Wandern',
    View3dActivity.climbing => 'Klettern',
    View3dActivity.viaFerrata => 'Klettersteig',
    View3dActivity.running => 'Laufen',
  };

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<View3dActivity>(
      tooltip: 'Aktivität auswählen',
      initialValue: activity,
      onSelected: (selected) {
        if (selected == activity) return;
        context.read<View3dBloc>().add(View3dActivitySelected(selected));
      },
      itemBuilder: (context) => [
        for (final item in View3dActivity.values)
          PopupMenuItem(value: item, child: Text(_label(item))),
      ],
      child: Container(
        decoration: MapUiStyles.pillDecoration(color: MapUiStyles.activityPill),
        padding: MapUiStyles.pillPadding,
        child: Row(
          children: [
            const Icon(Icons.terrain, color: Colors.black, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                _label(activity),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: MapUiStyles.statusText,
              ),
            ),
            const Icon(Icons.arrow_drop_down, color: Colors.black),
          ],
        ),
      ),
    );
  }
}

class _CompassIndicator extends StatelessWidget {
  const _CompassIndicator({required this.heading});

  final double? heading;

  @override
  Widget build(BuildContext context) {
    final direction = heading;
    return Container(
      decoration: MapUiStyles.pillDecoration(color: MapUiStyles.panel),
      padding: MapUiStyles.pillPadding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Transform.rotate(
            angle: direction == null ? 0 : direction * math.pi / 180,
            child: Icon(
              Icons.navigation,
              color: direction == null ? MapUiStyles.mutedText : MapUiStyles.accent,
              size: 18,
            ),
          ),
          const SizedBox(width: 7),
          Text(
            direction == null
                ? '—'
                : '${direction.round() % 360}° ${_cardinalDirection(direction)}',
            style: MapUiStyles.metricLabel,
          ),
        ],
      ),
    );
  }
}

String _cardinalDirection(double degrees) {
  const directions = ['N', 'NO', 'O', 'SO', 'S', 'SW', 'W', 'NW'];
  return directions[(degrees / 45).round() % directions.length];
}

class _CameraScene extends StatefulWidget {
  const _CameraScene({
    required this.state,
    required this.layers,
    required this.visualPose,
  });

  final View3dState state;
  final Set<ArLayer> layers;
  final ValueListenable<ArCameraPose?>? visualPose;

  @override
  State<_CameraScene> createState() => _CameraSceneState();
}

class _CameraSceneState extends State<_CameraScene>
    with WidgetsBindingObserver {
  CameraController? _controller;
  String? _cameraError;
  int _initializationId = 0;
  bool _isInitializing = false;
  bool _shouldRunCamera = true;
  Future<void>? _closingCamera;
  late ArOutdoorData _outdoorData;
  double? _originElevation;
  (Object?, int)? _terrainDataVersion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _updateOutdoorData();
    _updateOriginElevation();
    unawaited(_initializeCamera());
  }

  @override
  void didUpdateWidget(covariant _CameraScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.state;
    final current = widget.state;
    if (previous.routes != current.routes || previous.peaks != current.peaks ||
        previous.viaFerratas != current.viaFerratas || previous.activity != current.activity) {
      _updateOutdoorData();
      _updateOriginElevation();
    } else if (previous.position != current.position) {
      _updateOriginElevation();
    }
  }

  void _updateOutdoorData() {
    final map = context.read<MapBloc>();
    _terrainDataVersion = map.terrainDataVersion;
    _outdoorData = ArOutdoorData(widget.state, map.terrainElevationAt);
  }

  void _updateOriginElevation() {
    final position = widget.state.position;
    if (position == null) {
      _originElevation = null;
      return;
    }
    final terrain = context.read<MapBloc>().terrainElevationAt(position.lat, position.lon);
    _originElevation = terrain == null
        ? (position.alt.isFinite ? position.alt : null)
        : terrain + 1.6;
  }

  @override
  void dispose() {
    _shouldRunCamera = false;
    WidgetsBinding.instance.removeObserver(this);
    _disposeCamera();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        _shouldRunCamera = false;
        setState(_disposeCamera);
      case AppLifecycleState.resumed:
        _shouldRunCamera = true;
        unawaited(_initializeCamera());
    }
  }

  Future<void> _initializeCamera() async {
    if (!mounted || _isInitializing || !_shouldRunCamera || _controller != null) return;
    _isInitializing = true;
    final initializationId = ++_initializationId;
    setState(() => _cameraError = null);

    bool isStale() => !mounted || initializationId != _initializationId;

    CameraController? controller;
    try {
      await _closingCamera;
      if (isStale()) return;
      final cameras = await availableCameras();
      if (isStale()) return;
      final backs = cameras.where((camera) => camera.lensDirection == CameraLensDirection.back);
      if (backs.isEmpty) {
        setState(() => _cameraError = 'Keine Rückkamera auf diesem Gerät gefunden.');
        return;
      }
      controller = CameraController(backs.first, ResolutionPreset.high, enableAudio: false);
      await controller.initialize();
      if (isStale()) return;
      await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (isStale()) return;
      final ready = controller;
      setState(() => _controller = ready);
    } on Exception catch (error) {
      if (isStale()) return;
      setState(() => _cameraError = 'Kamera konnte nicht gestartet werden: $error');
    } finally {
      if (controller != null && controller != _controller) await _closeController(controller);
      _isInitializing = false;
      if (mounted && _shouldRunCamera && _controller == null &&
          _cameraError == null && initializationId != _initializationId) {
        unawaited(_initializeCamera());
      }
    }
  }

  void _disposeCamera() {
    _initializationId++;
    final controller = _controller;
    _controller = null;
    if (controller != null) _closingCamera = _closeController(controller);
  }

  Future<void> _closeController(CameraController controller) async {
    try {
      await controller.dispose();
    } on CameraException catch (error) {
      debugPrint('Kamera konnte nicht freigegeben werden: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final state = widget.state;
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (controller == null)
            _CameraPlaceholder(error: _cameraError, onRetry: _initializeCamera)
          else
            _preview(controller),
          if (state.isLoading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(),
            ),
          if (state.errorMessage case final message?)
            Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: _ErrorBanner(message: message),
            )
          else if (state.isOffline)
            const Positioned(
              left: 12,
              right: 12,
              top: 12,
              child: _StatusPill(message: 'Offline · nur lokal verfügbare Daten'),
            ),
        ],
      ),
    );
  }

  Widget _preview(CameraController controller) {
    final rawSize = controller.value.previewSize!;
    final previewSize = Size(rawSize.shortestSide, rawSize.longestSide);
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.cover,
          child: SizedBox.fromSize(size: previewSize, child: CameraPreview(controller)),
        ),
        BlocSelector<ArBloc, ArState, ArAttitude?>(
          selector: (state) => state.attitude,
          builder: (context, attitude) {
            if (context.read<MapBloc>().terrainDataVersion != _terrainDataVersion) {
              _updateOutdoorData();
              _updateOriginElevation();
            }
            final position = widget.state.position;
            final sensorPose = position == null || attitude == null ? null : ArCameraPose(
              latitude: position.lat,
              longitude: position.lon,
              elevationMeters: _originElevation,
              attitude: attitude,
            );
            final visualPose = widget.visualPose;
            if (visualPose == null) return _overlay(previewSize, sensorPose);
            return ValueListenableBuilder<ArCameraPose?>(
              valueListenable: visualPose,
              builder: (context, refinedPose, child) =>
                  _overlay(previewSize, refinedPose ?? sensorPose),
            );
          },
        ),
      ],
    );
  }

  Widget _overlay(Size previewSize, ArCameraPose? pose) {
    if (pose == null) {
      return Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: _StatusPill(
            message: widget.state.position == null
                ? 'Warte auf GPS-Position …'
                : 'Warte auf Kompass- und Lagesensor …',
            onTap: widget.state.position == null
                ? () => context.read<View3dBloc>().add(const View3dRefreshRequested())
                : null,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.isEmpty) return const SizedBox.shrink();
        final frame = _outdoorData.project(
          ArProjector(size: size, pose: pose, portraitPreview: previewSize),
          widget.layers,
        );
        final focus = frame.focus;
        final showTarget = showsClimbingDetails(widget.state.activity) &&
            (widget.layers.contains(ArLayer.climbing) || widget.layers.contains(ArLayer.viaFerrata)) &&
            (widget.layers.contains(ArLayer.routes) || widget.layers.contains(ArLayer.sections));
        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(painter: ArOutdoorPainter(frame)),
              if (showTarget)
                Center(
                  child: Icon(
                    Icons.add,
                    color: focus == null ? Colors.white70 : Colors.amber,
                  ),
                ),
              if (showTarget)
                Positioned(
                  bottom: 12,
                  left: 12,
                  right: 12,
                  child: focus == null
                      ? const _StatusPill(message: 'Kartierte Route mit dem Fadenkreuz anvisieren')
                      : _ClimbingInformation(
                          focus: focus,
                          showDistance: widget.layers.contains(ArLayer.distances),
                        ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CameraPlaceholder extends StatelessWidget {
  const _CameraPlaceholder({required this.error, required this.onRetry});

  final String? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final message = error;
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: message == null
            ? const CircularProgressIndicator()
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.no_photography,
                    color: Colors.white70,
                    size: 40,
                  ),
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  TextButton(
                    onPressed: onRetry,
                    child: const Text('Erneut versuchen'),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ClimbingInformation extends StatelessWidget {
  const _ClimbingInformation({required this.focus, required this.showDistance});

  final ArClimbingFocus focus;
  final bool showDistance;

  @override
  Widget build(BuildContext context) {
    final grade = focus.routeDifficulty;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(focus.name, style: _infoTitleStyle, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (focus.section case final section?)
              Text(
                '$section · Schwierigkeit: ${focus.sectionDifficulty ?? 'nicht kartiert'}',
                style: _infoBodyStyle,
              ),
            Text('Route: ${grade ?? 'Schwierigkeit nicht kartiert'}', style: _infoBodyStyle),
            if (showDistance)
              Text('${formatArDistance(focus.distanceMeters)} Luftlinie', style: _infoBodyStyle),
            if (focus.pointOnly)
              const Text('Nur ein Routenpunkt kartiert', style: _infoBodyStyle),
            Text(
              focus.estimated ? 'Kartendaten · Höhenlage geschätzt' : 'Kartendaten · vor Ort prüfen',
              style: _infoBodyStyle,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.message, this.onTap});

  final String message;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      heightFactor: 1,
      child: Material(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.red.shade900.withValues(alpha: 0.9),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
            IconButton(
              tooltip: 'Daten erneut laden',
              onPressed: () => context.read<View3dBloc>().add(
                const View3dRefreshRequested(),
              ),
              icon: const Icon(Icons.refresh, color: Colors.white, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}
