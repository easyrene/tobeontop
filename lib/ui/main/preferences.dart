import 'dart:async';

import 'package:be_on_top/businesslayer/basic/basicConverter.dart';
import 'package:be_on_top/datalayer/mapUrls.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/state/main/mainbloc.dart';
import 'package:be_on_top/state/main/mainevent.dart';
import 'package:be_on_top/state/preferences/preferencesEvent.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

class Preferences extends StatelessWidget {
  static int screenIndex = 7;
  static String route = '/preferences';

  const Preferences({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView(
        children: const [
          _EnergySavingTile(),
          _DemDownloadTile(),
          _DemTypeSelector(),
          _MapSourceSection(),
          _WaypointsTile(),
          _BatteryButton(),
          _MapFileTile(),
        ],
      ),
    );
  }
}

class _EnergySavingTile extends StatelessWidget {
  const _EnergySavingTile();

  @override
  Widget build(BuildContext context) {
    final value =
    context.select((MainBloc b) => b.state.config!.saveBattery);
    return SwitchListTile(
      title: const Text('Energy saving mode'),
      subtitle: const Text('Reduces GPS polling frequency to save battery'),
      value: value,
      onChanged: (v) => context.read<MainBloc>().add(SwitchEnergySaving(v)),
    );
  }
}

class _DemDownloadTile extends StatelessWidget {
  const _DemDownloadTile();

  @override
  Widget build(BuildContext context) {
    final value = context.select((MainBloc b) => b.state.config!.demDownload);
    return SwitchListTile(
      title: const Text('Höhendaten herunterladen'),
      subtitle: const Text(
        'Lädt Höhenkacheln (ca. 10–25 MB pro Kachel) '
            'für genauere Höhenmeter',
      ),
      value: value,
      onChanged: (v) => context.read<MainBloc>().add(SwitchDemDownload(v)),
    );
  }
}

class _DemTypeSelector extends StatelessWidget {
  const _DemTypeSelector();

  @override
  Widget build(BuildContext context) {
    final enabled = context.select((MainBloc b) => b.state.config!.demDownload);
    final demType = context.select((MainBloc b) => b.state.config!.demType);

    return Padding(
      padding: const EdgeInsets.only(left: 30),
      child: RadioGroup<DemDownloadType>(
        groupValue: BasicConverter.convertIntToDemType(demType),
        onChanged: (v) {
          if (enabled && v != null) {
            context
                .read<MainBloc>()
                .add(SwitchDemMobileData(BasicConverter.convertToInt(v)));
          }
        },
        child: Column(
          children: [
            RadioListTile<DemDownloadType>(
              title: const Text('Nur im WLAN'),
              value: DemDownloadType.wlanOnly,
              enabled: enabled,
            ),
            RadioListTile<DemDownloadType>(
              title: const Text('Immer (auch mobile Daten)'),
              value: DemDownloadType.always,
              enabled: enabled,
            ),
            RadioListTile<DemDownloadType>(
              title: const Text('beim Tracking immer nachfragen'),
              value: DemDownloadType.ask,
              enabled: enabled,
            ),
          ],
        ),
      ),
    );
  }
}

class _MapSourceSection extends StatelessWidget {
  const _MapSourceSection();

  @override
  Widget build(BuildContext context) {
    final source = context.select(
          (MainBloc b) => MapSource.values[
      b.state.config!.mapType.clamp(0, MapSource.values.length - 1).toInt()],
    );

    return Column(
      children: [
        const ListTile(
          title: Text('Kartenadresse'),
          subtitle: Text('Wähle die Quelle der Kartenkacheln'),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 30),
          child: RadioGroup<MapSource>(
            groupValue: source,
            onChanged: (s) {
              if (s != null) context.read<MainBloc>().add(SwitchMapSource(s));
            },
            child: const Column(
              children: [
                RadioListTile<MapSource>(
                  title: Text('BeOnTop map'),
                  value: MapSource.beOnTop,
                ),
                RadioListTile<MapSource>(
                  title: Text('OpenStreetMap'),
                  value: MapSource.openStreetMap,
                ),
                RadioListTile<MapSource>(
                  title: Text('Benutzerdefiniert'),
                  value: MapSource.custom,
                ),
              ],
            ),
          ),
        ),
        if (source == MapSource.custom) const _CustomMapUrlField(),
      ],
    );
  }
}

/// Eigener Controller + Debounce: kein Event pro Tastendruck.
class _CustomMapUrlField extends StatefulWidget {
  const _CustomMapUrlField();

  @override
  State<_CustomMapUrlField> createState() => _CustomMapUrlFieldState();
}

class _CustomMapUrlFieldState extends State<_CustomMapUrlField> {
  late final TextEditingController _controller;
  late final MainBloc _bloc;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _bloc = context.read<MainBloc>();
    _controller =
        TextEditingController(text: _bloc.state.config!.customMapUrl);
  }

  void _onChanged(String url) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), _commit);
  }

  void _commit() => _bloc.add(UpdateCustomMapUrl(_controller.text));

  @override
  void dispose() {
    if (_debounce?.isActive ?? false) {
      _debounce!.cancel();
      _commit(); // ausstehende Änderung nicht verlieren
    }
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextField(
        controller: _controller,
        keyboardType: TextInputType.url,
        decoration: const InputDecoration(
          labelText: 'Karten-URL',
          hintText: 'https://example.com/{z}/{x}/{y}.png',
          helperText: 'Verwende {z}, {x} und {y} als Platzhalter.',
        ),
        onChanged: _onChanged,
        onSubmitted: (_) {
          _debounce?.cancel();
          _commit();
        },
      ),
    );
  }
}

class _WaypointsTile extends StatelessWidget {
  const _WaypointsTile();

  @override
  Widget build(BuildContext context) {
    final value =
    context.select((MainBloc b) => b.state.config!.showRouteWaypoints);
    return SwitchListTile(
      title: const Text('Routen-Wegpunkte anzeigen'),
      subtitle: const Text('Zeigt aufgenommene Wegpunkte auf der Route an'),
      value: value,
      onChanged: (v) => context.read<MainBloc>().add(SwitchRouteWaypoints(v)),
    );
  }
}

class _BatteryButton extends StatelessWidget {
  const _BatteryButton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: ElevatedButton(
        onPressed: () => context.read<MainBloc>().add(OpenBatterySaving()),
        child: const Text('Open Batterymanagement'),
      ),
    );
  }
}

class _MapFileTile extends StatelessWidget {
  const _MapFileTile();

  Future<void> _onChanged(BuildContext context, bool enabled) async {
    final bloc = context.read<MainBloc>();
    if (!enabled) {
      bloc.add(const UpdateMapFileSettings(enabled: false));
      return;
    }
    final file = await FilePicker.pickFile(
      dialogTitle: 'Map-Datei auswählen',
      type: FileType.custom,
      allowedExtensions: const ['map'],
    );
    final path = file?.path;
    if (path == null) return;
    bloc.add(UpdateMapFileSettings(enabled: true, path: path));
  }

  @override
  Widget build(BuildContext context) {
    final use = context.select((MainBloc b) => b.state.config!.useMapFile);
    final path = context.select((MainBloc b) => b.state.config!.mapFilePath);
    return SwitchListTile(
      title: const Text('Map-Dateien verwenden'),
      subtitle: Text(
        path.isEmpty ? 'Datei:' : 'Datei: ${path.split(RegExp(r'[/\\]')).last}',
      ),
      value: use,
      onChanged: (v) => _onChanged(context, v),
    );
  }
}