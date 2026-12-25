import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../providers/theme_provider.dart';
import '../utils/color_utils.dart';
import '../utils/log_caught.dart';

/// The start screen Android shows while the app loads.
///
/// Android draws it by itself (`StartScreen.kt`, and what
/// `tool/build_app_icons.py` builds for it), so it keeps moving however busy
/// the app is.
class StartScreenService {
  const StartScreenService._();

  static const MethodChannel _channel = MethodChannel(
    'transportia/start_screen',
  );

  static final ValueNotifier<bool> _isGone = ValueNotifier(true);

  /// Whether the rider sees the app. Whatever keeps it busy and can wait, has
  /// to wait for this: the start screen only goes while the app is idle.
  static ValueListenable<bool> get isGone => _isGone;

  /// The app starts, under a start screen. The next ones will look like
  /// [theme]: as it is once loaded, and as the rider changes it after that.
  ///
  /// There is a style for every accent on the Appearance screen; any other
  /// gets the default one.
  static void begin(ThemeProvider theme) {
    _isGone.value = false;
    String? sent;
    void send() {
      if (!_isGone.value || !theme.isInitialized) return;
      final look = lookOf(theme);
      if (look == sent) return;
      sent = look;
      unawaited(_tell('setLook', look));
    }

    theme.addListener(send);
    _isGone.addListener(send);
  }

  /// Takes the start screen away: the app's first screen is drawn.
  static Future<void> appIsUp() async {
    await _tell('appIsUp');
    _isGone.value = true;
  }

  /// The name of the style for [theme], after `StartScreen_`: the accent as
  /// picked and light, dark or system.
  @visibleForTesting
  static String lookOf(ThemeProvider theme) {
    final accent = colorToHex(theme.pickedAccentColor).substring(1);
    return '${accent.toUpperCase()}_${theme.appThemeMode.name}';
  }

  static Future<void> _tell(String method, [String? look]) async {
    try {
      await _channel.invokeMethod<void>(method, look);
    } on MissingPluginException {
      // Elsewhere the start screen goes with the first frame.
    } on PlatformException catch (e, stackTrace) {
      logCaught(e, stackTrace, name: 'StartScreen', context: method);
    }
  }
}
