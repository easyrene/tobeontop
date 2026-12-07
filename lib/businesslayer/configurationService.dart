import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/domainlayer/configuration.dart';

class ConfigurationService {
  Configuration? config;

  ConfigurationService._internal();
  static final ConfigurationService _instance =
      ConfigurationService._internal();
  factory ConfigurationService() => _instance;

  Future<Configuration?> loadConfiguration() async {
    config = await BusinessRepository.get().loadConfig();
    return config;
  }

  Future<void> updateConfiguration() async {
    BusinessRepository.get().saveConfig(config!);
  }

  Configuration get() {
    if (config==null) {
      loadConfiguration();
    }
    return config!;
  }
}
