import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/businesslayer/speedCalculator.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/state/mainbloc.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:be_on_top/ui/common/satelliteInfoControl.dart';
import 'package:be_on_top/ui/gps/signalCard.dart';
import 'package:be_on_top/ui/gps/smallValueCard.dart';
import 'package:be_on_top/ui/map/commonControlFunctions.dart';
import 'package:be_on_top/ui/widgetfactory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class GPSStatusPage extends StatelessWidget {
  const GPSStatusPage({super.key});

  static int screenIndex = 0;
  static String route = '/gps';

  @override
  Widget build(BuildContext context) {
    return BlocListener<MapBloc, MapNavigationState>(
      listener: (context, state) {
        if (!state.gpsAvailable) {
          context.read<MapBloc>().add(const CheckGPSAvailable());
        } else if (state.status != MapStatus.tracking) {
          context.read<MapBloc>().add(const StartGPSUpdate());
        }
      },
      child: BlocBuilder<MapBloc, MapNavigationState>(
        builder: (context, state) {
          final position = state.currentPosition;
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(
              textTheme: theme.textTheme.apply(fontSizeDelta: 3),
            ),
            child: Scaffold(
              appBar: AppBar(
                title: const Text('GPS info'),
                actions: [
                  _FixStatus(locked: state.gpsAvailable),
                  IconButton(
                    icon: const Icon(Icons.refresh),
                    tooltip: 'Zurücksetzen',
                    onPressed: () => context.read<MapBloc>().add(ResetState()),
                  ),
                  IconButton(
                    icon: const Icon(Icons.deblur_sharp),
                    tooltip: 'Debug',
                    onPressed: () => context.read<MapBloc>().add(Debug()),
                  ),
                ],
              ),
              body: ListView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  SignalCard(state: state),
                  const SizedBox(height: 10),
                  const Row(
                    children: [
                      Expanded(
                        child: SmallValueCard(label: 'HDOP', value: '0.9'),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: SmallValueCard(
                          label: 'Update rate',
                          value: '1 Hz',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const _SectionLabel('Position'),
                  const SizedBox(height: 4),
                  _PositionRow(
                    label: 'Latitude',
                    value: position == null
                        ? '--'
                        : '${position.lat.abs().toStringAsFixed(4)}° ${position.lat >= 0 ? 'N' : 'S'}',
                  ),
                  _PositionRow(
                    label: 'Longitude',
                    value: position == null
                        ? '--'
                        : '${position.lon.abs().toStringAsFixed(4)}° ${position.lon >= 0 ? 'E' : 'W'}',
                  ),
                  _PositionRow(
                    label: 'Altitude (DEM)',
                    value: position == null
                        ? '--'
                        : '${position.alt.toStringAsFixed(0)} m',
                  ),
                  _PositionRow(
                    label: 'Heading',
                    value: position == null
                        ? '--'
                        : '${position.heading.toStringAsFixed(0)}° ${_cardinalDirection(position.heading)}',
                    showDivider: false,
                  ),
                  const SizedBox(height: 14),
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
                        label: state.energySaving
                            ? 'Energy saver'
                            : 'Normal mode',
                        background: MapUiStyles.activityPill,
                      ),
                      _StatusChip(
                        label: state.isMoving ? 'Moving' : 'Still',
                        background: MapUiStyles.activityPill,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const _SectionLabel('Sensors'),
                  const SizedBox(height: 4),
                  const _SensorRow(
                    icon: Icons.screen_rotation_alt,
                    label: 'Accelerometer',
                    value: 'Demo',
                  ),
                  const _SensorRow(
                    icon: Icons.rotate_90_degrees_ccw,
                    label: 'Gyroscope',
                    value: 'Demo',
                  ),
                  const _SensorRow(
                    icon: Icons.speed,
                    label: 'Barometer',
                    value: 'Not available',
                    showDivider: false,
                  ),
                  const SizedBox(height: 12),
                  const _GpxPlaybackPlaceholder(),
                  const SizedBox(height: 8),
                  _RouteStats(state: state),
                ],
              ),
              floatingActionButton: const _RecordingButton(),
            ),
          );
        },
      ),
    );
  }
}

String _cardinalDirection(double degrees) {
  const directions = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final normalized = (degrees % 360 + 360) % 360;
  return directions[((normalized + 22.5) ~/ 45) % directions.length];
}

class _FixStatus extends StatelessWidget {
  const _FixStatus({required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: MapUiStyles.activityPill,
        borderRadius: BorderRadius.circular(20),
      ),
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

class _PositionRow extends StatelessWidget {
  const _PositionRow({
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: showDivider
          ? const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFF80D8FF))),
            )
          : null,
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

class _SensorRow extends StatelessWidget {
  const _SensorRow({
    required this.icon,
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: showDivider
          ? const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFF80D8FF))),
            )
          : null,
      child: Row(
        children: [
          Icon(icon, size: 18, color: MapUiStyles.mutedText),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          Text(
            value,
            style: TextStyle(
              color: value == 'Not available'
                  ? Colors.black87
                  : MapUiStyles.speedDial,
              fontSize: 15,
            ),
          ),
        ],
      ),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: MapUiStyles.activityPill,
        borderRadius: BorderRadius.circular(16),
      ),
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

class _RouteStats extends StatelessWidget {
  const _RouteStats({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionLabel('Route statistics'),
        _PositionRow(
          label: 'Distance',
          value: _formatDistance(state.routeStats.totalDistance),
        ),
        _PositionRow(
          label: 'Ascent',
          value: '${state.routeStats.totalAscent.toStringAsFixed(1)} m',
        ),
        _PositionRow(
          label: 'Descent',
          value: '${state.routeStats.totalDescent.toStringAsFixed(1)} m',
        ),
        _PositionRow(
          label: 'Speed',
          value:
              '${SpeedCalculator.toKmh(state.routeStats.speed).toStringAsFixed(1)} km/h',
          showDivider: false,
        ),
      ],
    );
  }
}

class _RecordingButton extends StatelessWidget {
  const _RecordingButton();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MapBloc, MapNavigationState>(
      buildWhen: (previous, current) =>
          previous.isRecording != current.isRecording,
      builder: (context, currentState) {
        return FloatingActionButton(
          onPressed: () async {
            if (currentState.isRecording) {
              await CommonConrolFunctions.stopRecording(context);
              return;
            }

            var demDownload = false;
            final config = context.read<MainBloc>().state.config;
            if (config != null &&
                BasicConverter.convertIntToDemType(config.demType) ==
                    DemDownloadType.ask) {
              final result = await WidgetFactory.showYesNoDialog(
                context,
                title: 'Höhenprofil...',
                message:
                    'Sollen die Höhendaten heruntergeladen werden um die Genauigkeit zu erhöhen?',
              );
              if (!context.mounted) return;
              demDownload = result;
            }
            CommonConrolFunctions.chooseActivityAndStartRecording(
              context,
              currentState.activityModel,
              demDownload,
            );
          },
          child: Icon(
            Icons.fiber_manual_record,
            color: currentState.isRecording ? Colors.red : Colors.black,
            size: 32,
          ),
        );
      },
    );
  }
}

String _formatDistance(double meters) {
  return meters >= 1000
      ? '${(meters / 1000).toStringAsFixed(2)} km'
      : '${meters.toStringAsFixed(1)} m';
}
