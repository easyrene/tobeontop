import 'package:be_on_top/domainlayer/configuration.dart';

class BasicConverter {

  static int convertToInt(DemDownloadType type) {
    switch (type) {
      case DemDownloadType.wlanOnly:
        return 0;
      case DemDownloadType.always:
        return 1;
      case DemDownloadType.ask:
        return 2;
    }
  }

  static DemDownloadType? convertIntToDemType(int type) {
    switch (type) {
      case 0:
        return DemDownloadType.wlanOnly;
      case 1:
        return DemDownloadType.always;
      case 2:
        return DemDownloadType.ask;
    }
    return null;
  }

}