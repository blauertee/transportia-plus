import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The app's own logcat lines (`android/.../LogcatReader.kt` is the other
/// end), for copying logs out of a release build.
class LogcatService {
  const LogcatService._();

  static const MethodChannel _channel = MethodChannel('transportia/logcat');

  /// Only Android has logcat; elsewhere there is nothing to copy.
  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// What logcat still holds of the app's lines, oldest first.
  static Future<List<String>> read() async {
    final text = await _channel.invokeMethod<String>('read') ?? '';
    return [
      for (final line in text.split('\n'))
        if (line.trim().isNotEmpty && !line.startsWith('---------')) line,
    ];
  }
}
