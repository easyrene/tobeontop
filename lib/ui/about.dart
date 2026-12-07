import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

class About extends StatelessWidget {
  const About({super.key});

  static int screenIndex = 8;
  static String route = '/about';

  Future<void> _openUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Map Attribution'),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Map Data & Styles',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),

          // OpenStreetMap
          _AttributionCard(
            title: 'OpenStreetMap',
            description:
            'Map data © OpenStreetMap contributors.\n'
                'Available under the Open Database License (ODbL).',
            buttonText: 'View Copyright',
            onPressed: () => _openUrl('https://www.openstreetmap.org/copyright'),
          ),

          const SizedBox(height: 12),

          // Style
          _AttributionCard(
            title: 'Map Style',
            description:
            'Style based on OSM Liberty.\n'
                'Adapted for hiking, outdoor and cycling use.',
            buttonText: 'OSM Liberty on GitHub',
            onPressed: () => _openUrl('https://github.com/maputnik/osm-liberty'),
          ),

          const SizedBox(height: 12),

          // Technical stack (optional but nice)
          _AttributionCard(
            title: 'Tile Server',
            description:
            'Tiles rendered and served with TileServer GL\n'
                'and Caddy.',
            buttonText: null,
            onPressed: null,
          ),

          const SizedBox(height: 32),

          const Text(
            'Summary',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'You are free to use these maps, including commercially.\n'
                'You must give proper credit to OpenStreetMap contributors '
                'and the style authors.',
            style: TextStyle(height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _AttributionCard extends StatelessWidget {
  final String title;
  final String description;
  final String? buttonText;
  final VoidCallback? onPressed;

  const _AttributionCard({
    required this.title,
    required this.description,
    this.buttonText,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: TextStyle(color: Colors.grey.shade800, height: 1.4),
            ),
            if (buttonText != null && onPressed != null) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onPressed,
                  child: Text(buttonText!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}