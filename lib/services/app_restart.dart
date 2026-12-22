import 'package:flutter/services.dart';

import '../utils/log_caught.dart';

/// Starts the app afresh, so everything read from storage at launch is read
/// again. Replaced in tests.
class AppRestart {
  const AppRestart();

  static const MethodChannel _channel = MethodChannel(
    'transportia/app_restart',
  );

  /// Restarts the app; on Android this does not return. False where the
  /// platform cannot, and the rider has to close and reopen it.
  Future<bool> restart() async {
    try {
      return await _channel.invokeMethod<bool>('restart') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (e, stackTrace) {
      logCaught(e, stackTrace, name: 'AppRestart', context: 'restart');
      return false;
    }
  }
}
