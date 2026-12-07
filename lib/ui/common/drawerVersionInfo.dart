import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

class DrawerVersionInfo extends StatelessWidget {
  const DrawerVersionInfo({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PackageInfo>(
      future: _packageInfo,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Version info unavailable: ${snapshot.error}'),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final packageInfo = snapshot.data!;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('App version: ${packageInfo.version}'),
              Text('Code version: ${packageInfo.buildNumber}'),
            ],
          ),
        );
      },
    );
  }
}
