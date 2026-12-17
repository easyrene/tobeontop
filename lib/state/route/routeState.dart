import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/basestate.dart';

enum RouteStatus {
  init,
  updateList,
  listLoaded,
  routeSaved,
  importFailed,
  externalRouteImported,
  externalRouteImportFailed,
  routeSaveFailed,
  routeDeleteFailed,
  routePublicChecking,
  routePublicFailed,
}

class RouteState extends BaseState {
  const RouteState({
    this.state = RouteStatus.init,
    this.updateCnt = 0,
    required this.resultList,
    this.errorMessage,
  });

  RouteState copyWith(
    RouteStatus? status,
    int updateCnt,
    List<RouteResult>? resultList, {
    String? errorMessage,
    bool clearErrorMessage = false,
  }) {
    return RouteState(
      state: status ?? state,
      updateCnt: updateCnt,
      resultList: resultList ?? this.resultList,
      errorMessage: clearErrorMessage
          ? null
          : errorMessage ?? this.errorMessage,
    );
  }

  final List<RouteResult> resultList;
  final RouteStatus state;
  final int updateCnt;
  final String? errorMessage;

  @override
  List<Object?> get props => [resultList, state, updateCnt, errorMessage];
}
