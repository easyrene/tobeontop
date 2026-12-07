import 'package:be_on_top/state/baseevent.dart';

class PageNavigationEvent extends BaseEvent {
  const PageNavigationEvent(this.index);
  final int index;

  @override
  List<Object?> get props => [index];
}