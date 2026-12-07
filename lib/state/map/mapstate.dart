import 'package:be_on_top/state/basestate.dart';

enum MapStatus {
  init,
  finishedInit,
  load,
  refresh,
}

class MapState extends BaseState {
  const MapState({this.state = MapStatus.init,

  });

  MapState copyWith({required status,})  {
    return MapState(
        state: status ?? this.state,
    );
  }

  final MapStatus state;

  @override
  List<Object?> get props => [state];
}