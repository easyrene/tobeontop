import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/businesslayer/speedCalculator.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/state/map/gpsElevationComparison.dart';
import 'package:be_on_top/state/activityProfile.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:be_on_top/ui/elevationProfilePage.dart';
import 'package:be_on_top/ui/gps/signalCard.dart';
import 'package:be_on_top/ui/gps/smallValueCard.dart';
import 'package:be_on_top/ui/map/commonMapControlFunctions.dart';
import 'package:be_on_top/ui/common/constants.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

// ---------------------------------------------------------------------------
// Page
// ---------------------------------------------------------------------------

class GPSStatusPage extends StatelessWidget {
  const GPSStatusPage({super.key});

  static int screenIndex = 1;
  static String route = '/gps';

  @override
  Widget build(BuildContext context) {
    return BlocListener<MapBloc, MapNavigationState>(
      listenWhen: (previous, current) =>
          previous.gpsAvailable != current.gpsAvailable ||
          previous.status != current.status,
      listener: _ensureGpsTracking,
      child: BlocBuilder<MapBloc, MapNavigationState>(
        builder: (context, state) {
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(
              textTheme: theme.textTheme.apply(fontSizeDelta: 3),
            ),
            child: Scaffold(
              appBar: _GpsAppBar(gpsAvailable: state.gpsAvailable),
              body: BlocListener<MapBloc, MapNavigationState>(
                listenWhen: (previous, current) =>
                    current.errorMessage != null &&
                    previous.errorMessage != current.errorMessage,
                listener: (context, state) => ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(state.errorMessage!))),
                child: _GpsStatusBody(state: state),
              ),
              floatingActionButton: const _RecordingButton(),
            ),
          );
        },
      ),
    );
  }

  void _ensureGpsTracking(BuildContext context, MapNavigationState state) {
    final bloc = context.read<MapBloc>();
    if (!state.gpsAvailable) {
      bloc.add(const CheckGPSAvailable());
    } else if (state.status != MapStatus.tracking) {
      bloc.add(const StartGPSUpdate());
    }
  }
}

class _GpsAppBar extends StatelessWidget implements PreferredSizeWidget {
  const _GpsAppBar({required this.gpsAvailable});

  final bool gpsAvailable;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<MapBloc>();
    return AppBar(
      actions: [
        _FixStatus(locked: gpsAvailable),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: 'Zurücksetzen',
          onPressed: () => bloc.add(ResetState()),
        ),
        if (kDebugMode)
          PopupMenuButton<String>(
            icon: const Icon(Icons.deblur_sharp),
            tooltip: 'GPX-Testlauf',
            onSelected: (source) async {
              if (source != 'file') {
                bloc.add(Debug(asset: source));
                return;
              }
              try {
                final file = await FilePicker.pickFile(
                  type: FileType.custom,
                  allowedExtensions: const ['gpx'],
                );
                if (!context.mounted || file == null) return;
                final size = await file.length();
                if (!context.mounted) return;
                if (size == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Größe der GPX-Datei konnte nicht gelesen werden.',
                      ),
                    ),
                  );
                  return;
                }
                if (size > 16 * 1024 * 1024) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('GPX-Datei darf maximal 16 MiB groß sein.'),
                    ),
                  );
                  return;
                }
                final bytes = await file.readAsBytes();
                if (context.mounted) bloc.add(Debug(gpx: bytes));
              } on Exception catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(error.toString())));
                }
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'track1.gpx', child: Text('track1.gpx')),
              PopupMenuItem(value: 'track2.gpx', child: Text('track2.gpx')),
              PopupMenuItem(value: 'file', child: Text('GPX-Datei auswählen')),
            ],
          ),
      ],
    );
  }
}

class _GpsStatusBody extends StatelessWidget {
  const _GpsStatusBody({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        SignalCard(state: state),
        const SizedBox(height: 10),
        // TODO: Platzhalter durch echte Werte ersetzen.
        const Row(
          children: [
            Expanded(
              child: SmallValueCard(label: 'HDOP', value: '0.9'),
            ),
            SizedBox(width: 8),
            Expanded(
              child: SmallValueCard(label: 'Update rate', value: '1 Hz'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _PositionSection(state: state),
        const SizedBox(height: 18),
        _RouteStats(state: state),
        if (kDebugMode) const GpsElevationComparisonPanel(),
        const SizedBox(height: 14),
        _FusionFilterSection(state: state),
        const SizedBox(height: 12),
        const _GpxPlaybackPlaceholder(),
        const SizedBox(height: 8),
        const _SensorsSection(),
      ],
    );
  }
}

class GpsElevationComparisonPanel extends StatelessWidget {
  const GpsElevationComparisonPanel({super.key});

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<MapBloc, MapNavigationState>(
    buildWhen: (previous, current) =>
        previous.currentPosition?.alt != current.currentPosition?.alt ||
        previous.currentPosition?.originalGpsAltitudeMeters !=
            current.currentPosition?.originalGpsAltitudeMeters ||
        previous.currentPosition?.isMock != current.currentPosition?.isMock ||
        previous.isRecording != current.isRecording ||
        previous.isRouteLoaded != current.isRouteLoaded ||
        previous.recordingActivityModel != current.recordingActivityModel ||
        previous.loadedRouteActivityModel != current.loadedRouteActivityModel ||
        !identical(previous.recordedRoutePoints, current.recordedRoutePoints),
    builder: (context, state) =>
        ValueListenableBuilder<GpsElevationDiagnostics>(
          valueListenable: context.read<MapBloc>().gpsElevationDiagnostics,
          builder: (context, diagnostics, child) =>
              _buildComparison(context, diagnostics, state),
        ),
  );

  Widget _buildComparison(
    BuildContext context,
    GpsElevationDiagnostics diagnostics,
    MapNavigationState state,
  ) {
    final current = diagnostics.current;
    final replay = diagnostics.lastReplay;
    final position = state.currentPosition;
    final trackHeights = elevationHeightsFor(
      state.recordedRoutePoints,
      profile: elevationProfileForState(state),
    );
    final trackAltitude = latestFiniteElevation(trackHeights);
    final fusedAltitude = position?.alt;
    final gpsAltitude = position?.originalGpsAltitudeMeters;
    final difference =
        fusedAltitude != null && fusedAltitude.isFinite && trackAltitude != null
        ? fusedAltitude - trackAltitude
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('GPS-Höhenvergleich (experimentell, nur Debug)'),
        if (position?.isMock == true)
          Text(
            'Replay-Höhe · Fusion ${_formatAltitude(fusedAltitude)} · '
            'GPS ${_formatAltitude(gpsAltitude)} · '
            'Track ${_formatAltitude(trackAltitude)} · '
            'Δ ${_formatAltitude(difference)}',
          ),
        if (current == null)
          const Text('Für den Vergleich eine Aufzeichnung starten.'),
        if (current != null) _comparison(current),
        if (replay != null) _comparison(replay, archived: true),
      ],
    );
  }

  String _formatAltitude(double? altitude) =>
      altitude != null && altitude.isFinite
      ? '${altitude.toStringAsFixed(1)} m'
      : '–';

  Widget _comparison(
    GpsElevationComparisonSnapshot data, {
    bool archived = false,
  }) {
    final model = ActivityModel.values.firstWhere(
      (model) => ActivityProfile.of(model) == data.profile,
    );
    final limits = data.profile.gpsShadowWindow!;
    final maxDistance = limits.maxDistanceMeters;
    final distance = maxDistance == null
        ? 'nur Zeit'
        : data.distanceLimited
        ? '${maxDistance.toStringAsFixed(0)} m'
        : 'nur Zeit (Rohdaten fehlen)';
    final status = switch (data.status) {
      GpsElevationStatus.waiting => 'Wartet auf GPS-Höhen',
      GpsElevationStatus.noGpsElevation =>
        'Kein Vergleich: DEM aktiv oder GPS-Höhe fehlt',
      GpsElevationStatus.noMeasurementTime =>
        'Kein Vergleich: GPS-Messzeit fehlt',
      GpsElevationStatus.provisional =>
        'Vorläufig: weniger als 3 belegte Messsekunden',
      GpsElevationStatus.ready => 'Fenster bereit',
    };
    String display(GpsElevationResult result) {
      final altitude = result.altitude?.toStringAsFixed(1) ?? '–';
      return '$altitude m · +${result.ascent.toStringAsFixed(1)} / −${result.descent.toStringAsFixed(1)} m';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${archived
              ? 'Letztes Replay'
              : data.isMock
              ? 'GPX-Replay'
              : 'Live-GPS'} · ${model.name}',
        ),
        Text(
          'Fest (${data.profile.altMedianWindow} Fixes): ${display(data.fixed)}',
        ),
        Text(
          'Adaptiv (${limits.maxAgeSeconds} s / $distance): ${display(data.adaptive)}',
        ),
        Text('$status · ${data.buckets} Messsekunden'),
        Text(
          'Vorläufig: ${data.provisionalFixes}/${data.timedFixes} Fixes · '
          '${(data.provisionalMs / 1000).toStringAsFixed(1)} s',
        ),
        if (data.timeOnlyFixes > 0)
          Text('GPS-Fixes im Zeit-Fallback, gesamt: ${data.timeOnlyFixes}'),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sections
// ---------------------------------------------------------------------------

class _PositionSection extends StatelessWidget {
  const _PositionSection({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    final position = state.currentPosition;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Position'),
        const SizedBox(height: 4),
        _InfoRow(
          label: 'Latitude',
          value: position == null
              ? noValue
              : _formatCoordinate(position.lat, positive: 'N', negative: 'S'),
        ),
        _InfoRow(
          label: 'Longitude',
          value: position == null
              ? noValue
              : _formatCoordinate(position.lon, positive: 'E', negative: 'W'),
        ),
        _InfoRow(
          label: 'Altitude (EKF)',
          value: position == null
              ? noValue
              : position.alt.isFinite
              ? '${position.alt.toStringAsFixed(0)} m'
              : '–',
        ),
        _InfoRow(
          label: 'Heading',
          value: position == null
              ? noValue
              : '${position.heading.toStringAsFixed(0)}° '
                    '${_cardinalDirection(position.heading)}',
          showDivider: false,
        ),
      ],
    );
  }
}

class _FusionFilterSection extends StatelessWidget {
  const _FusionFilterSection({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Fusion filter'),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            const _StatusChip(
              label: 'EKF running',
              background: MapUiStyles.speedDial,
              foreground: Colors.white,
            ),
            _StatusChip(
              label: state.energySaving ? 'Energy saver' : 'Normal mode',
              background: MapUiStyles.activityPill,
            ),
            _StatusChip(
              label: state.isMoving ? 'Moving' : 'Still',
              background: MapUiStyles.activityPill,
            ),
          ],
        ),
      ],
    );
  }
}

class _SensorsSection extends StatelessWidget {
  const _SensorsSection();

  @override
  Widget build(BuildContext context) {
    // TODO: Platzhalter durch echte Sensorstatus ersetzen.
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionLabel('Sensors'),
        SizedBox(height: 4),
        _SensorRow(
          icon: Icons.screen_rotation_alt,
          label: 'Accelerometer',
          value: 'Demo',
        ),
        _SensorRow(
          icon: Icons.rotate_90_degrees_ccw,
          label: 'Gyroscope',
          value: 'Demo',
        ),
        _SensorRow(
          icon: Icons.speed,
          label: 'Barometer',
          value: 'Not available',
          available: false,
          showDivider: false,
        ),
      ],
    );
  }
}

class _RouteStats extends StatelessWidget {
  const _RouteStats({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    final stats = state.routeStats;
    final speedKmh = SpeedCalculator.toKmh(stats.speed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Route statistics'),
        _InfoRow(
          label: 'Distance',
          value: _formatDistance(stats.totalDistance),
        ),
        _InfoRow(
          label: 'bergauf',
          value: '${stats.totalAscent.toStringAsFixed(1)} m',
        ),
        _InfoRow(
          label: 'bergab',
          value: '${stats.totalDescent.toStringAsFixed(1)} m',
        ),
        _InfoRow(
          label: 'max. Höhe',
          value: stats.hasElevation
              ? '${stats.highestPoint.toStringAsFixed(1)} m'
              : noValue,
        ),
        _InfoRow(
          label: 'min. Höhe',
          value: stats.hasElevation
              ? '${stats.lowestPoint.toStringAsFixed(1)} m'
              : noValue,
        ),
        _InfoRow(
          label: 'Geschwindigkeit',
          value: '${speedKmh.toStringAsFixed(1)} km/h',
        ),
        _InfoRow(
          label: 'max. Geschwindigkeit',
          value:
              '${SpeedCalculator.toKmh(stats.maxSpeed).toStringAsFixed(1)} km/h',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Rows & small widgets
// ---------------------------------------------------------------------------

/// Gemeinsame Basis für Zeilen mit optionaler Trennlinie unten.
class _DividedRow extends StatelessWidget {
  const _DividedRow({
    required this.child,
    this.verticalPadding = 7,
    this.showDivider = true,
  });

  final Widget child;
  final double verticalPadding;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      decoration: showDivider
          ? const BoxDecoration(
              border: Border(bottom: BorderSide(color: dividerColor)),
            )
          : null,
      child: child,
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return _DividedRow(
      showDivider: showDivider,
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 17))),
          Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

class _SensorRow extends StatelessWidget {
  const _SensorRow({
    required this.icon,
    required this.label,
    required this.value,
    this.available = true,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool available;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return _DividedRow(
      verticalPadding: 8,
      showDivider: showDivider,
      child: Row(
        children: [
          Icon(icon, size: 18, color: MapUiStyles.mutedText),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          Text(
            value,
            style: TextStyle(
              color: available ? MapUiStyles.speedDial : Colors.black87,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: const TextStyle(
        color: MapUiStyles.speedDial,
        fontSize: 16,
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    required this.child,
    required this.padding,
    required this.radius,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: MapUiStyles.activityPill,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: child,
    );
  }
}

class _FixStatus extends StatelessWidget {
  const _FixStatus({required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context) {
    return _Pill(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      radius: 20,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.circle,
            size: 8,
            color: locked ? MapUiStyles.speedDial : Colors.grey,
          ),
          const SizedBox(width: 6),
          Text(locked ? 'Fix locked' : 'Searching'),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.background,
    this.foreground = Colors.black,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(label, style: TextStyle(color: foreground, fontSize: 15)),
    );
  }
}

class _GpxPlaybackPlaceholder extends StatefulWidget {
  const _GpxPlaybackPlaceholder();

  @override
  State<_GpxPlaybackPlaceholder> createState() =>
      _GpxPlaybackPlaceholderState();
}

class _GpxPlaybackPlaceholderState extends State<_GpxPlaybackPlaceholder> {
  bool _enabled = false;

  @override
  Widget build(BuildContext context) {
    return _Pill(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      radius: 16,
      child: Row(
        children: [
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'GPX playback',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
                Text('Run a test track', style: TextStyle(fontSize: 15)),
              ],
            ),
          ),
          Switch(
            value: _enabled,
            onChanged: (value) => setState(() => _enabled = value),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recording button
// ---------------------------------------------------------------------------

class _RecordingButton extends StatelessWidget {
  const _RecordingButton();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (previous, current) =>
          previous.isRecording != current.isRecording,
      builder: (context, state) {
        return FloatingActionButton(
          onPressed: () => _onPressed(context, state),
          child: Icon(
            Icons.fiber_manual_record,
            color: state.isRecording ? Colors.red : Colors.black,
            size: 32,
          ),
        );
      },
    );
  }

  Future<void> _onPressed(
    BuildContext context,
    MapNavigationState state,
  ) async {
    if (state.isRecording) {
      await CommonMapConrolFunctions.stopRecording(context);
      return;
    }

    final demDownload = await _askDemDownload(context);
    if (!context.mounted) return;

    CommonMapConrolFunctions.chooseActivityAndStartRecording(
      context,
      state.activityModel,
      demDownload,
    );
  }

  /// Fragt nur nach, wenn in der Konfiguration "ask" eingestellt ist.
  Future<bool> _askDemDownload(BuildContext context) async {
    final config = context.read<MainBloc>().state.config;
    if (config == null ||
        BasicConverter.convertIntToDemType(config.demType) !=
            DemDownloadType.ask) {
      return false;
    }
    return WidgetFactory.showYesNoDialog(
      context,
      title: 'Höhenprofil...',
      message:
          'Sollen die Höhendaten heruntergeladen werden um die Genauigkeit zu erhöhen?',
    );
  }
}

// ---------------------------------------------------------------------------
// Formatting helpers
// ---------------------------------------------------------------------------

String _formatCoordinate(
  double value, {
  required String positive,
  required String negative,
}) => '${value.abs().toStringAsFixed(4)}° ${value >= 0 ? positive : negative}';

String _formatDistance(double meters) => meters >= 1000
    ? '${(meters / 1000).toStringAsFixed(2)} km'
    : '${meters.toStringAsFixed(1)} m';

String _cardinalDirection(double degrees) {
  const directions = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final normalized = (degrees % 360 + 360) % 360;
  return directions[((normalized + 22.5) ~/ 45) % directions.length];
}
