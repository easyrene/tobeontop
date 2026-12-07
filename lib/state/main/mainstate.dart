import 'package:be_on_top/domainlayer/configuration.dart';
import 'package:be_on_top/domainlayer/user.dart';
import 'package:be_on_top/state/basestate.dart';

enum MainStatus {
  init,
  loaded,
  login,
  success,
  failure,
  navigate,
  reload,
  configUpdate,
}

class MainState extends BaseState {
  const MainState({this.state = MainStatus.init,
    this.index=0,this.config, this.update = 0, this.availableSensors
  });

  const MainState.stat(this.state) :
        index = 0, config = null, update = 0, availableSensors=null;

  const MainState.all(this.state, this.index, this.config, this.update, this.availableSensors);

  MainState copyWith({
    Configuration? config,
    int? index,
    MainStatus? state,
    int? update,
    Map<String, bool>? availableSensors,
    User? user,
  }) {
    return MainState(
      config: config ?? this.config,
      index: index ?? this.index,
      state: state ?? this.state,
      update: update ?? this.update + 1,
      availableSensors: availableSensors ?? this.availableSensors
    );
  }

  final MainStatus state;
  final int index;
  final Configuration? config;
  final int update;
  final Map<String, bool>? availableSensors;

  @override
  List<Object?> get props => [state, index, config, update];
}