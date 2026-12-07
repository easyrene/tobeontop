import 'dart:typed_data';

import 'package:permission_handler/permission_handler.dart';

class BasicFunctions {

  static Future<void> requestIgnoreBatteryOptimizations() async {
    final status = await Permission.ignoreBatteryOptimizations.status;
    if (!status.isGranted) {
      await Permission.ignoreBatteryOptimizations.request();
    }
  }

  static List<int> encodePictures(Iterable<Uint8List> pictures) {
    final encoded = <int>[];
    for (final picture in pictures) {
      final length = picture.length;
      encoded
        ..add((length >> 24) & 0xff)
        ..add((length >> 16) & 0xff)
        ..add((length >> 8) & 0xff)
        ..add(length & 0xff)
        ..addAll(picture);
    }
    return encoded;
  }

  static List<Uint8List> decodePictures(List<int> pictureData) {
    final pictures = <Uint8List>[];
    var offset = 0;
    while (offset < pictureData.length) {
      if (pictureData.length - offset < 4) {
        throw const FormatException('Wegpunkt-Fotodaten sind unvollständig.');
      }
      final length =
      (pictureData[offset] << 24) |
      (pictureData[offset + 1] << 16) |
      (pictureData[offset + 2] << 8) |
      pictureData[offset + 3];
      offset += 4;
      if (length < 0 || length > pictureData.length - offset) {
        throw const FormatException('Wegpunkt-Fotodaten sind unvollständig.');
      }
      pictures.add(
        Uint8List.fromList(pictureData.sublist(offset, offset + length)),
      );
      offset += length;
    }
    return pictures;
  }

}