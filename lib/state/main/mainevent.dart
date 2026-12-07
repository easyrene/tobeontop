import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/state/baseevent.dart';

class AppStarting extends BaseEvent {
}

class OpenBatterySaving extends BaseEvent {
}

class UpdateConfiguration extends BaseEvent {
  const UpdateConfiguration(this.config);
  final Configuration config;
}

class SwitchEnergySaving extends BaseEvent {
  const SwitchEnergySaving(this.energySaving);
  final bool energySaving;
}