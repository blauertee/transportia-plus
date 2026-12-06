import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/services/log_level_service.dart';
import 'package:transportia/utils/app_log.dart';

/// The stored key, as a literal: released key names do not move.
const String _logLevel = 'log_level';

void main() {
  final service = LogLevelService.instance;
  final original = AppLog.level;
  tearDown(() => AppLog.level = original);

  void seed(Map<String, Object> data) =>
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData(data);

  test('loads the stored level', () async {
    seed({_logLevel: 'info'});

    await service.load();

    expect(AppLog.level, LogLevel.info);
  });

  test('falls back to the default for nothing or something unknown', () async {
    for (final data in [
      <String, Object>{},
      {_logLevel: 'verbose'},
    ]) {
      AppLog.level = LogLevel.error;
      seed(data);

      await service.load();

      expect(AppLog.level, AppLog.defaultLevel);
    }
  });

  test('stores a chosen level, and forgets it for the default', () async {
    seed({});
    final prefs = SharedPreferencesAsync();
    final other = LogLevel.values.firstWhere((l) => l != AppLog.defaultLevel);

    await service.setLevel(other);
    expect(AppLog.level, other);
    expect(await prefs.getString(_logLevel), other.name);

    await service.setLevel(AppLog.defaultLevel);
    expect(AppLog.level, AppLog.defaultLevel);
    expect(await prefs.containsKey(_logLevel), isFalse);
  });
}
