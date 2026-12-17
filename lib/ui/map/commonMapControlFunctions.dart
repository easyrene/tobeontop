import 'package:be_on_top/datalayer/mapUrls.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/map/mapBloc.dart';
import 'package:be_on_top/state/map/mapNavigationEvent.dart';
import 'package:be_on_top/state/map/mapNavigationState.dart';
import 'package:be_on_top/state/auth/authBloc.dart';
import 'package:be_on_top/state/route/routeBloc.dart';
import 'package:be_on_top/state/route/routeState.dart';
import 'package:be_on_top/ui/common/widgetfactory.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

enum DialogResult { save, discard, abort }

class CommonMapConrolFunctions {
  static Future<void> chooseActivityModel(
    BuildContext context,
    ActivityModel selected,
  ) async {
    final choice = await showActivityModelPicker(context, selected);
    if (choice != null && context.mounted) {
      context.read<MapBloc>().add(SelectActivityModel(choice));
    }
  }

  static Future<ActivityModel?> showActivityModelPicker(
    BuildContext context,
    ActivityModel selected,
  ) => _chooseActivityModel(context, selected);

  static Future<void> saveMap(
    BuildContext context,
    int minZoom,
    int maxZoom,
    double lat,
    double lon,
  ) async {
    final config = context.read<MainBloc>().state.config;
    final urlTemplate = config == null
        ? MapUrls.beOnTopMap
        : MapUrls.urlFor(
            MapSource.values[config.mapType
                .clamp(0, MapSource.values.length - 1)
                .toInt()],
            customUrl: config.customMapUrl,
          );
    context.read<MapBloc>().add(
      DownloadMapParts(minZoom, maxZoom, lat, lon, urlTemplate: urlTemplate),
    );
  }

  static Future<void> chooseActivityAndStartRecording(
    BuildContext context,
    ActivityModel selected,
    bool dem,
  ) async {
    final choice = await _chooseActivityModel(context, selected);
    if (choice != null && context.mounted) {
      context.read<MapBloc>().add(
        SwitchRecording(activityModel: choice, demDownload: dem),
      );
    }
  }

  static Future<ActivityModel?> _chooseActivityModel(
    BuildContext context,
    ActivityModel selected,
  ) {
    return showModalBottomSheet<ActivityModel>(
      context: context,
      builder: (menuContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                Intl.message('Choose activity', name: 'chooseActivity'),
              ),
            ),
            ...ActivityModel.values.map((model) {
              return ListTile(
                leading: Icon(
                  model == selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(activityModelLabel(model)),
                onTap: () => Navigator.pop(menuContext, model),
              );
            }),
          ],
        ),
      ),
    );
  }

  static String activityModelLabel(ActivityModel model) {
    switch (model) {
      case ActivityModel.hiking:
        return Intl.message('Hiking', name: 'hiking');
      case ActivityModel.cycling:
        return Intl.message('Cycling', name: 'cycling');
      case ActivityModel.mountainBiking:
        return Intl.message('Mountain biking', name: 'mountainBiking');
      case ActivityModel.climbing:
        return Intl.message('Climbing', name: 'climbing');
      case ActivityModel.running:
        return Intl.message('Running', name: 'running');
    }
  }

  static Future<void> stopRecording(BuildContext context) async {
    final action = await showDialog<DialogResult>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tracking beenden'),
        content: const Text(
          'Möchtest du den Track speichern oder ohne Speichern beenden?',
        ),
        actions: [
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, DialogResult.abort),
                child: const Text('Abbrechen'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, DialogResult.discard),
                child: const Text('Ohne Speichern beenden'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, DialogResult.save),
                child: const Text('Speichern'),
              ),
            ],
          ),
        ],
      ),
    );

    if (!context.mounted || action == null) return;
    if (action == DialogResult.discard) {
      context.read<MapBloc>().add(const DiscardRecordedTrack());
      return;
    }
    if (action == DialogResult.abort) {
      return;
    }

    final isAuthenticated = context.read<AuthBloc>().state.isAuthenticated;
    var routeName = '';
    var saveOnline = isAuthenticated ? true : false;
    var saveOffline = true;
    final saveRequest = await showDialog<(String, bool, bool)>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Speichern'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                autofocus: true,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (value) => setDialogState(() {
                  routeName = value;
                }),
                onSubmitted: (value) {
                  if (value.trim().isNotEmpty && (saveOnline || saveOffline)) {
                    Navigator.pop(dialogContext, (
                      value,
                      saveOnline,
                      saveOffline,
                    ));
                  }
                },
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Offline'),
                value: saveOffline,
                onChanged: (value) => setDialogState(() {
                  saveOffline = value ?? false;
                }),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  isAuthenticated
                      ? 'Online'
                      : 'Online (Anmeldung erforderlich)',
                ),
                value: saveOnline,
                enabled: isAuthenticated,
                onChanged: isAuthenticated
                    ? (value) => setDialogState(() {
                        saveOnline = value ?? false;
                      })
                    : null,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Abbrechen'),
            ),
            FilledButton(
              onPressed:
                  routeName.trim().isNotEmpty && (saveOnline || saveOffline)
                  ? () => Navigator.pop(dialogContext, (
                      routeName,
                      saveOnline,
                      saveOffline,
                    ))
                  : null,
              child: const Text('Speichern'),
            ),
          ],
        ),
      ),
    );

    if (context.mounted &&
        saveRequest != null &&
        saveRequest.$1.trim().isNotEmpty &&
        (saveRequest.$2 || saveRequest.$3)) {
      await saveRecordedTrack(
        context,
        saveRequest.$1.trim(),
        saveOnline: saveRequest.$2,
        saveOffline: saveRequest.$3,
      );
    }
  }

  static Future<void> saveRecordedTrack(
    BuildContext context,
    String name, {
    required bool saveOnline,
    required bool saveOffline,
  }) async {
    final routeBloc = context.read<RouteBloc>();
    final previousUpdateCount = routeBloc.state.updateCnt;
    final saveCompleted = routeBloc.stream.firstWhere(
      (state) =>
          state.updateCnt > previousUpdateCount &&
          (state.state == RouteStatus.routeSaved ||
              state.state == RouteStatus.routeSaveFailed),
    );
    final navigator = Navigator.of(context, rootNavigator: true);
    final loadingDialog = showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: Dialog(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: WidgetFactory.createLoadingWidget(),
          ),
        ),
      ),
    );

    context.read<MapBloc>().add(
      SaveRecordedTrack(name, saveOnline: saveOnline, saveOffline: saveOffline),
    );
    late final RouteState result;
    try {
      result = await saveCompleted;
    } finally {
      if (navigator.mounted) navigator.pop();
      await loadingDialog;
    }

    if (result.state == RouteStatus.routeSaveFailed &&
        result.errorMessage != null &&
        context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.errorMessage!)));
    }
  }
}
