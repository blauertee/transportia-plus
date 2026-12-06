import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/migrations/storage_migrations.dart';
import 'package:transportia/utils/app_version.dart';

/// Storage as 1.0.4 left it, under the names that build used.
Map<String, Object> _usedIn104() => {
  'storage_version': '1.0.4',
  'welcome_seen': true,
  'favorite_places': '[{"name":"Alexanderplatz"}]',
  'log_motis_requests': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => AppVersion.setForTesting('1.0.5'));
  tearDown(() => AppVersion.setForTesting(null));

  test('a 1.0.4 install keeps everything, and gets no log level', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData(_usedIn104());
    final prefs = SharedPreferencesAsync();

    await StorageMigrations.run();
    await StorageMigrations.run();

    expect(await prefs.getString('storage_version'), '1.0.5');
    expect(await prefs.getBool('welcome_seen'), isTrue);
    expect(
      await prefs.getString('favorite_places'),
      '[{"name":"Alexanderplatz"}]',
    );
    expect(await prefs.getBool('log_motis_requests'), isTrue);
    expect(await prefs.containsKey('log_level'), isFalse);
  });

  test('a 1.0.3 install comes up to 1.0.5 in one run', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'welcome_seen_v1': true,
          'favorite_places': '[]',
        });
    final prefs = SharedPreferencesAsync();

    await StorageMigrations.run();

    expect(await prefs.getString('storage_version'), '1.0.5');
    expect(await prefs.getBool('welcome_seen'), isTrue);
    expect(await prefs.containsKey('welcome_seen_v1'), isFalse);
  });
}
