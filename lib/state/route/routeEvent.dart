import 'dart:typed_data';

import 'package:be_on_top/domainlayer/routeResult.dart';
import 'package:be_on_top/state/baseevent.dart';

class RouteEvent extends BaseEvent {
  const RouteEvent();
}

class GetAllRouteResults extends RouteEvent {
  const GetAllRouteResults();

  @override
  List<Object?> get props => [];
}

class SaveTrack extends RouteEvent {
  const SaveTrack(this.result, {this.saveOnline = false, this.saveOffline});

  final RouteResult result;
  final bool saveOnline;
  final bool? saveOffline;

  @override
  List<Object?> get props => [result, saveOnline, saveOffline];
}

class DeleteTrack extends RouteEvent {
  const DeleteTrack(this.id, {this.localRoute});

  final String id;
  final RouteResult? localRoute;

  @override
  List<Object?> get props => [id, localRoute];
}

class ImportRoute extends RouteEvent {
  const ImportRoute();

  @override
  List<Object?> get props => [];
}

class ImportRouteFromClipboard extends RouteEvent {
  const ImportRouteFromClipboard();

  @override
  List<Object?> get props => [];
}

class ImportExternalRouteFile extends RouteEvent {
  const ImportExternalRouteFile(this.fileName, this.bytes);

  final String fileName;
  final Uint8List bytes;

  @override
  List<Object?> get props => [fileName, bytes];
}

class ExternalRouteFileOpenFailed extends RouteEvent {
  const ExternalRouteFileOpenFailed(this.message);

  final String message;

  @override
  List<Object?> get props => [message];
}

class MakeRoutePublic extends RouteEvent {
  const MakeRoutePublic(this.route);

  final RouteResult route;

  @override
  List<Object?> get props => [route];
}
