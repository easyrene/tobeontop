
import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/basestate.dart';
import 'package:be_on_top/state/route/routeState.dart';

enum VersusStatus {
  init
}

class VersusState extends BaseState {
  const VersusState({
    this.state = VersusStatus.init,
    this.updateCnt = 0,
    required this.resultList,
    this.errorMessage,
  });

  VersusState copyWith(
      VersusStatus? status,
      int updateCnt,
      List<RouteResult>? resultList, {
        String? errorMessage,
        bool clearErrorMessage = false,
      }) {
    return VersusState(
      state: status ?? state,
      updateCnt: updateCnt,
      resultList: resultList ?? this.resultList,
      errorMessage: clearErrorMessage
          ? null
          : errorMessage ?? this.errorMessage,
    );
  }

  final List<RouteResult> resultList;
  final VersusStatus state;
  final int updateCnt;
  final String? errorMessage;

  @override
  List<Object?> get props => [resultList, state, updateCnt, errorMessage];
}