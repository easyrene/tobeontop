import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:material_ui/material_ui.dart';

class SatelliteInfoControl extends StatelessWidget {
  const SatelliteInfoControl({
    this.visibleSatellites = 15,
    this.totalSatellites = 22,
    super.key,
  });

  final int visibleSatellites;
  final int totalSatellites;

  static const _signalLevels = [28.0, 24.0, 30.0, 21.0, 17.0, 13.0, 10.0, 8.0];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Satellites',
          style: TextStyle(color: Colors.lightBlue, fontSize: 17),
        ),
        const SizedBox(height: 2),
        Text.rich(
          TextSpan(
            style: const TextStyle(color: Colors.white, fontSize: 15),
            children: [
              TextSpan(
                text: '$visibleSatellites',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextSpan(text: ' of $totalSatellites'),
            ],
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 32,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var index = 0; index < _signalLevels.length; index++)
                Container(
                  width: 7,
                  height: _signalLevels[index],
                  margin: const EdgeInsets.only(right: 3),
                  decoration: BoxDecoration(
                    color: index < 5
                        ? MapUiStyles.speedDial
                        : Colors.lightBlue.shade200,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
