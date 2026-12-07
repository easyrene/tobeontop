import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:material_ui/material_ui.dart';

class GpsMetric extends StatelessWidget {
  const GpsMetric({
    required this.label,
    required this.value,
    this.highlighted = false,
  });

  final String label;
  final String value;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: highlighted
                ? MapUiStyles.highlightedMetricLabel
                : MapUiStyles.metricLabel,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            textAlign: TextAlign.center,
            style: MapUiStyles.metricValue,
          ),
        ],
      ),
    );
  }
}