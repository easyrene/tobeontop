import 'package:be_on_top/state/baseevent.dart';
import 'package:be_on_top/datalayer/mapUrls.dart';

class SwitchDemDownload extends BaseEvent {
  const SwitchDemDownload(this.enabled);
  final bool enabled;
}

class SwitchDemMobileData extends BaseEvent {
  const SwitchDemMobileData(this.allow);
  final int allow;
}

class SwitchMapSource extends BaseEvent {
  const SwitchMapSource(this.source);
  final MapSource source;
}

class UpdateCustomMapUrl extends BaseEvent {
  const UpdateCustomMapUrl(this.url);
  final String url;
}

class SwitchRouteWaypoints extends BaseEvent {
  const SwitchRouteWaypoints(this.enabled);
  final bool enabled;
}

class UpdateMapFileSettings extends BaseEvent {
  const UpdateMapFileSettings({required this.enabled, this.path});
  final bool enabled;
  final String? path;

  @override
  List<Object?> get props => [enabled, path];
}
