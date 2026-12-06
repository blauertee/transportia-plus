import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/prefs_keys.dart';
import '../utils/app_log.dart';

/// Keeps the log level the rider chose in the advanced settings, and puts it
/// in [AppLog.level].
class LogLevelService extends ChangeNotifier {
  LogLevelService._();

  static final LogLevelService instance = LogLevelService._();

  LogLevel get level => AppLog.level;

  /// Whether the level is the one this build starts with.
  bool get isDefault => level == AppLog.defaultLevel;

  /// From `main()`, early, so start-up is logged at the chosen level.
  Future<void> load({SharedPreferencesAsync? prefs}) async {
    try {
      final stored = await (prefs ?? SharedPreferencesAsync()).getString(
        PrefsKeys.logLevel,
      );
      AppLog.level = LogLevel.fromName(stored) ?? AppLog.defaultLevel;
    } catch (e, stackTrace) {
      AppLog.warning(
        'LogLevelService',
        'Could not read the log level, using the default',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// Applies at once. Choosing the build's default forgets the choice, so a
  /// debug build installed later starts at its own default again.
  Future<void> setLevel(LogLevel level, {SharedPreferencesAsync? prefs}) async {
    if (level == AppLog.level) return;
    AppLog.level = level;
    notifyListeners();
    AppLog.info('LogLevelService', 'Log level set to ${level.name}');
    final store = prefs ?? SharedPreferencesAsync();
    if (level == AppLog.defaultLevel) {
      await store.remove(PrefsKeys.logLevel);
    } else {
      await store.setString(PrefsKeys.logLevel, level.name);
    }
  }
}
