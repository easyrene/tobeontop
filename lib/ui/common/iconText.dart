

import 'package:material_ui/material_ui.dart';

class IconText extends StatelessWidget {
  const IconText({
    required this.icon,
    required this.iconColor,
    required this.iconSize,
    required this.gap,
    required this.text,
    required this.style,
  });

  final IconData icon;
  final Color iconColor;
  final double iconSize;
  final double gap;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: iconColor, size: iconSize),
        SizedBox(width: gap),
        Text(text, style: style),
      ],
    );
  }
}