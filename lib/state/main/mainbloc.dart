import 'package:be_on_top/businesslayer/basic/basicFunctions.dart';
import 'package:be_on_top/businesslayer/businessRepository.dart';
import 'package:be_on_top/businesslayer/configurationService.dart';
import 'package:be_on_top/businesslayer/sensorService.dart';
import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/state/baseevent.dart';
import 'package:be_on_top/state/main/pageNavigationEvent.dart';
import 'package:be_on_top/state/preferences/preferencesEvent.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'mainevent.dart';
import 'mainstate.dart';

class MainBloc extends Bloc<BaseEvent, MainState> {
  MainBloc({required BusinessRepository businessRepository})
    : super(const MainState()) {
    on<PageNavigationEvent>(_onNavigation);
    on<AppStarting>(_onAppStarting);
    on<OpenBatterySaving>(_onBatterySavingChange);
    on<UpdateConfiguration>(_updateConfiguration);
    on<SwitchDemDownload>(_onSwitchDemDownload);
    on<SwitchDemMobileData>(_onSwitchDemMobileData);
    on<SwitchMapSource>(_onSwitchMapSource);
    on<UpdateCustomMapUrl>(_onUpdateCustomMapUrl);
    on<SwitchRouteWaypoints>(_onSwitchRouteWaypoints);
    on<UpdateMapFileSettings>(_onUpdateMapFileSettings);
  }

  Future<void> _onNavigation(PageNavigationEvent event, Emitter<MainState> emit,) async {
    emit(MainState.all(MainStatus.navigate, event.index, state.config, 0, state.availableSensors,),
    );
  }

  Future<void> _onAppStarting(
    AppStarting event,
    Emitter<MainState> emit,
  ) async {
    ConfigurationService configService = ConfigurationService();
    Configuration? config = await configService.loadConfiguration();
    Map<String, bool> sensors = await getAvailableSensors();
    emit(MainState.all(MainStatus.loaded, 0, config!, 0, sensors));
  }

  Future<Map<String, bool>> getAvailableSensors() async {
    return SensorService.getAvailableSensors();
  }

  Future<void> _updateConfiguration(UpdateConfiguration event, Emitter<MainState> emit,) async {
    await ConfigurationService().updateConfiguration();
  }

  Future<void> _onBatterySavingChange(
    OpenBatterySaving event,
    Emitter<MainState> emit,
  ) async {
    await BasicFunctions.requestIgnoreBatteryOptimizations();
  }

  Future<void> _onSwitchDemDownload(SwitchDemDownload event, Emitter<MainState> emit,) async {
    ConfigurationService().get().demDownload = event.enabled;
    await ConfigurationService().updateConfiguration();
    emit(state.copyWith(config: ConfigurationService().get()));
  }

  Future<void> _onSwitchMapSource(SwitchMapSource event, Emitter<MainState> emit,) async {
    ConfigurationService().get().mapType = event.source.index;
    await ConfigurationService().updateConfiguration();
    emit(state.copyWith(config: ConfigurationService().get()));
  }

  Future<void> _onUpdateCustomMapUrl(UpdateCustomMapUrl event, Emitter<MainState> emit,) async {
    ConfigurationService().get().customMapUrl = event.url;
    await ConfigurationService().updateConfiguration();
    emit(state.copyWith(config: ConfigurationService().get()));
  }

  Future<void> _onSwitchRouteWaypoints(SwitchRouteWaypoints event, Emitter<MainState> emit,) async {
    ConfigurationService().get().showRouteWaypoints = event.enabled;
    await ConfigurationService().updateConfiguration();
    emit(state.copyWith(config: ConfigurationService().get()));
  }

  Future<void> _onUpdateMapFileSettings(UpdateMapFileSettings event, Emitter<MainState> emit,) async {
    //final config = _copyConfiguration(state.config!);
    ConfigurationService().get().useMapFile = event.enabled;
    //config.useMapFile = event.enabled;
    if (event.path != null) {
      ConfigurationService().get().mapFilePath = event.path!;
    }
    await ConfigurationService().updateConfiguration();
    emit(state.copyWith(config: ConfigurationService().get()));
  }

  Future<void> _onSwitchDemMobileData(SwitchDemMobileData event, Emitter<MainState> emit,) async {
    ConfigurationService().get().demType = event.allow;
    await ConfigurationService().updateConfiguration();
    emit(state.copyWith(config: ConfigurationService().get()));
  }

}
