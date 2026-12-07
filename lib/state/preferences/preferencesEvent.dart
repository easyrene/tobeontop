import 'package:be_on_top/state/baseevent.dart';

import '../map/mapNavigationEvent.dart';

class SwitchDemDownload extends BaseEvent {
  const SwitchDemDownload(this.enabled);
  final bool enabled;
}

class SwitchDemMobileData extends BaseEvent {
  const SwitchDemMobileData(this.allow);
  final int allow;
}