import 'package:material_ui/material_ui.dart';

import 'common/constants.dart';
import 'common/loadingScreen.dart';

class CommonUIFunctions {
  static void showWaitScreen(BuildContext context) {
    LoadingScreen.instance().show(
      context: context,
      color: kPrimaryColorBlau,
    );
  }

  static void hideWaitScreen() {
    LoadingScreen.instance().hide();
  }
}