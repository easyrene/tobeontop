import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/baseevent.dart';

class VersusEvent extends BaseEvent {
  const VersusEvent();
}

class AddOpponentEvent extends VersusEvent {
  const AddOpponentEvent(this.route);

  final RouteResult route;

  @override
  List<Object?> get props => [route];
}

class RemoveOpponentEvent extends VersusEvent {
  const RemoveOpponentEvent(this.route);

  final RouteResult route;

  @override
  List<Object?> get props => [route];
}
