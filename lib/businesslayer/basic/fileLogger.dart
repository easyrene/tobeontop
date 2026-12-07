import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:intl/intl.dart'; // optional, for timestamp formatting

class FileLogger {
  static File? _logFile;
  static final _dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss.SSS');

  /// Call once at app startup (or lazily on first log call).
  static Future<void> init({String fileName = 'app_log.txt'}) async {
    final dir = await getApplicationDocumentsDirectory();
    _logFile = File('${dir.path}/$fileName');

    if (!await _logFile!.exists()) {
      await _logFile!.create(recursive: true);
    }
  }

  static Future<void> log(String message, {String level = 'INFO'}) async {
    if (_logFile == null) {
      await init();
    }

    final timestamp = _dateFormat.format(DateTime.now());
    final line = '[$timestamp] [$level] $message\n';

    try {
      await _logFile!.writeAsString(line, mode: FileMode.append, flush: true);
    } catch (e) {
      // Avoid throwing from a logger — just print as fallback.
      // ignore: avoid_print
      print('FileLogger failed to write: $e');
    }
  }

  static Future<String> readLog() async {
    if (_logFile == null) await init();
    if (!await _logFile!.exists()) return '';
    return _logFile!.readAsString();
  }

  static Future<void> clear() async {
    if (_logFile == null) await init();
    if (await _logFile!.exists()) {
      await _logFile!.writeAsString('');
    }
  }

  static Future<String> get logFilePath async {
    if (_logFile == null) await init();
    return _logFile!.path;
  }
}