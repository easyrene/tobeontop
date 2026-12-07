import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:be_on_top/ui/common/satelliteInfoControl.dart';
import 'package:material_ui/material_ui.dart';

class SignalCard extends StatelessWidget {
  const SignalCard({required this.state});

  final MapNavigationState state;

  @override
  Widget build(BuildContext context) {
    final accuracy = state.currentPosition?.horizontalAccuracyMeters;
    final progress = accuracy == null
        ? 0.0
        : ((30 - accuracy) / 30).clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: const BoxDecoration(color: MapUiStyles.panel),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              height: 76,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 6,
                    backgroundColor: Colors.blueGrey.shade800,
                    valueColor: const AlwaysStoppedAnimation(
                      MapUiStyles.speedDial,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        accuracy == null
                            ? '--'
                            : '±${accuracy.toStringAsFixed(0)} m',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Text(
                        'accuracy',
                        style: TextStyle(color: Colors.lightBlue, fontSize: 13),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 18),
            const Expanded(child: SatelliteInfoControl()),
          ],
        ),
      ),
    );
  }
}