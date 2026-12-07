

import 'package:material_ui/material_ui.dart';

class SmallValueCard extends StatelessWidget {
  const SmallValueCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.black54),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 15)),
            Text(
              value,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}