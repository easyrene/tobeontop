import 'package:objectbox/objectbox.dart';

enum DemDownloadType { wlanOnly, always, ask }

@Entity()
class Configuration {
  @Id()
  int id = 0;
  bool saveBattery = false;
  bool offline = false;
  bool showRouteWaypoints = true;
  int mapType = 0;
  String customMapUrl = '';
  bool useMapFile = false;
  String mapFilePath = '';
  bool demDownload = false;
  int demType = 0;
  @Transient()
  bool demAnswer = false;
}
