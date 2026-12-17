import 'package:be_on_top/ui/common/drawerVersionInfo.dart';
import 'package:be_on_top/ui/navigation/routes.dart';
import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/auth/authState.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:material_ui/material_ui.dart';

class WidgetFactory {
  static SnackBar createSnackBar(String text) {
    return SnackBar(content: Text(text));
  }

  static Future<bool> showYesNoDialog(
    BuildContext context, {
    required String title,
    required String message,
    String yesText = 'Ja',
    String noText = 'Nein',
    bool barrierDismissible = true,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(noText),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(yesText),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  static AppBar createAppBar(Color color, String title, BuildContext context) {
    return AppBar(
      backgroundColor: color,
      title: Text(title),
      leading: Builder(
        builder: (context) {
          return IconButton(
            icon: const Icon(Icons.menu),
            onPressed: () {
              Scaffold.of(context).openDrawer();
            },
          );
        },
      ),
    );
  }

  static AppBar createAppBarBack(
    Color color,
    String title,
    BuildContext context,
  ) {
    return AppBar(
      backgroundColor: color,
      title: Text(title),
      leading: Builder(
        builder: (context) {
          return IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () {
              Navigator.of(context).pop();
            },
          );
        },
      ),
    );
  }

  static Widget createLoadingWidget() {
    return const SpinKitWanderingCubes(
                color: Colors.lightBlue,
                size: 70.0,
                duration: const Duration(milliseconds: 1200),
              );
  }

  static Widget createLoadingScreen(String text) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Container(
          padding: const EdgeInsets.fromLTRB(0, 200, 0, 100),
          child: Column(
            children: [
              Text(text),
              SpinKitWanderingCubes(
                color: Colors.lightBlue,
                size: 70.0,
                duration: const Duration(milliseconds: 1200),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget createFailureScreen(String text) {
    return Scaffold(
      body: SingleChildScrollView(
        child: Container(
          padding: const EdgeInsets.fromLTRB(0, 200, 0, 100),
          child: Column(
            children: [
              Text(text),
              Icon(Icons.error, color: Colors.red, size: 100.0),
            ],
          ),
        ),
      ),
    );
  }

  static Widget createDrawer(
    int index,
    BuildContext context,
    Function handleScreenChanged, {
    required VoidCallback handleLogout,
  }) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, authState) => Drawer(
        backgroundColor: Colors.white,
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              color: Colors.lightBlue,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 140,
                    height: 120,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(20)),
                      ),
                      child: Center(
                        child: Image.asset(
                          'assets/images/applogo3.png',
                          width: 120,
                          height: 120,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Be on top',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (authState.username != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10, top: 15),
                            child: Text(
                              authState.username!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 12,
                ),
                children: [
                  for (
                    var destinationIndex = 0;
                    destinationIndex < destinations.length;
                    destinationIndex++
                  ) ...[
                    ListTile(
                      leading: destinations[destinationIndex].icon,
                      title: Text(destinations[destinationIndex].label),
                      selected: destinationIndex == index,
                      selectedColor: Colors.black87,
                      selectedTileColor: Colors.lightBlue.shade200,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                      ),
                      onTap: () =>
                          handleScreenChanged(destinationIndex, context),
                    ),
                    if (destinationIndex == 3)
                      const Divider(indent: 16, endIndent: 16),
                    if (destinationIndex == 6)
                      const Divider(indent: 16, endIndent: 16),
                  ],
                  const Divider(indent: 16, endIndent: 16),
                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('Logout'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    onTap: handleLogout,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: Colors.lightBlue.shade200),
            const DrawerVersionInfo(),
          ],
        ),
      ),
    );
  }
}
