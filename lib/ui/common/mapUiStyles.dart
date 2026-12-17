import 'package:material_ui/material_ui.dart';

class MapUiStyles {
  static const Color accent = Color(0xFF00A8E8);
  static const Color speedBtn = Color(0xFF80D0F3);
  static const Color speedDial = Colors.blue;
  static const Color panel = Color(0xFF050505);
  static const Color mutedText = Color(0xFFB8C2C8);
  static const Color activityPill = Color(0xFFD8F3FF);
  static const Color mapControlBackground = Colors.white;
  static const Color mapControlDivider = Color(0xFFE5E5E5);
  static const Color gpsAccuracyFill = Color(0x332196F3);
  static const Color gpsAccuracyOutline = Color(0x802196F3);

  static const BorderRadius pillRadius = BorderRadius.all(Radius.circular(18));
  static const BorderRadius controlRadius = BorderRadius.all(
    Radius.circular(24),
  );
  static const EdgeInsets pillPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 8,
  );

  static const TextStyle statusText = TextStyle(
    color: Colors.black,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle metricLabel = TextStyle(
    color: Colors.white,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle highlightedMetricLabel = TextStyle(
    color: speedDial,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle mediumMetricLabel = TextStyle(
    color: speedBtn,
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle metricValue = TextStyle(
    color: Colors.white,
    fontSize: 21,
    fontWeight: FontWeight.w700,
  );

  static BoxDecoration pillDecoration({
    required Color color,
    Color borderColor = Colors.transparent,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: pillRadius,
      border: Border.all(color: borderColor),
    );
  }
}
