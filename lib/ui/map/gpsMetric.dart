import 'package:be_on_top/ui/common/mapUiStyles.dart';
import 'package:material_ui/material_ui.dart';

class GpsMetric extends StatelessWidget {
  const GpsMetric({
    required this.label,
    required this.value,
    this.highlighted = 0,
  });

  final String label;
  final String value;
  final int highlighted;

  @override
  Widget build(BuildContext context) {
    TextStyle style;
    if (highlighted == 0) {
      style = MapUiStyles.metricLabel;
    }
    else if (highlighted == 1) {
      style = MapUiStyles.highlightedMetricLabel;
    }
    else {
      style = MapUiStyles.mediumMetricLabel;
    }
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: style,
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