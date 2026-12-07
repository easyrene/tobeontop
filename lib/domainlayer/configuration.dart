import 'package:objectbox/objectbox.dart';

enum DemDownloadType {
  wlanOnly,
  always,
  ask
}


@Entity()
class Configuration {
  @Id()
  int id = 0;
  bool saveBattery = false;
  bool offline = false;
  int mapType = 0;
  bool demDownload = false;
  int demType = 0;
  @Transient()
  bool demAnswer = false;
}