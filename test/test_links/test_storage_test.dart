import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/migrations/storage_migrations.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/test_links/test_link.dart';
import 'package:transportia/test_links/test_storage.dart';
import 'package:transportia/utils/app_version.dart';

StorageChange _decode(String json) => StorageChange.decode(utf8.encode(json));

Future<Map<String, Object?>> _stored() => SharedPreferencesAsync().getAll();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.forgetLoaded();
  });

  group('the file', () {
    test('keeps each value the type it is written as', () {
      final change = _decode(
        '{"set": {"text": "1", "whole": 1, "real": 1.0, "flag": true, '
        '"list": ["a", "b"], "empty": []}}',
      );
      expect(change.set['text'], isA<String>());
      expect(change.set['whole'], isA<int>());
      expect(change.set['real'], isA<double>());
      expect(change.set['flag'], isA<bool>());
      expect(change.set['list'], isA<List<String>>());
      expect(change.set['empty'], isA<List<String>>());
      expect(change.remove, isEmpty);
    });

    test('may be gzipped', () {
      final change = StorageChange.decode(
        gzip.encode(utf8.encode('{"remove": ["a"]}')),
      );
      expect(change.remove, {'a'});
      expect(change.set, isEmpty);
    });

    test('is refused with a value that cannot be stored', () {
      for (final value in ['null', '{"a": 1}', '[1]', '["a", 1]']) {
        expect(
          () => _decode('{"set": {"key": $value}}'),
          throwsA(isA<TestLinkException>()),
          reason: value,
        );
      }
    });

    test('is refused when it is something else', () {
      for (final json in [
        '',
        'nope',
        '[]',
        '{"values": {}}',
        '{"set": []}',
        '{"remove": "a"}',
      ]) {
        expect(
          () => _decode(json),
          throwsA(isA<TestLinkException>()),
          reason: json,
        );
      }
    });
  });

  test('patch changes the keys it names and no others', () async {
    await TestStorage.patch(
      _decode('{"set": {"stays": 1, "changes": 1, "goes": 1}}'),
    );
    await TestStorage.patch(
      _decode('{"set": {"changes": "text"}, "remove": ["goes", "never"]}'),
    );
    expect(await _stored(), {'stays': 1, 'changes': 'text'});
  });

  test('replace leaves only what it sets', () async {
    await TestStorage.patch(_decode('{"set": {"old": 1, "both": 1}}'));
    await TestStorage.replace(_decode('{"set": {"both": 2, "new": true}}'));
    expect(await _stored(), {'both': 2, 'new': true});

    await TestStorage.replace(_decode('{}'));
    expect(await _stored(), isEmpty);
  });

  test('a dump put back is what was there', () async {
    const values =
        '{"set": {"text": "ü \\"", "whole": 1, "real": 2.0, '
        '"flag": false, "list": ["a"]}}';
    await TestStorage.patch(_decode(values));
    final before = await _stored();
    final dump = await TestStorage.dump();

    await TestStorage.replace(_decode('{}'));
    await TestStorage.replace(_decode(dump));

    final after = await _stored();
    expect(after, before);
    expect(after['whole'], isA<int>());
    expect(after['real'], isA<double>());
  });

  group('the files in test/fixtures/storage', () {
    setUp(() {
      // The version in pubspec.yaml, so the files go through every
      // migration an install of theirs would.
      final version = RegExp(
        r'^version: ([0-9.]+)',
        multiLine: true,
      ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
      AppVersion.setForTesting(version);
    });
    tearDown(() => AppVersion.setForTesting(null));

    Future<void> load(String name) async {
      final file = File('test/fixtures/storage/$name');
      await TestStorage.replace(StorageChange.decode(file.readAsBytesSync()));
      await StorageMigrations.run();
    }

    test(
      'fresh.json is past the welcome screens, with nothing saved',
      () async {
        await load('fresh.json');
        expect((await _stored())['welcome_seen'], isTrue);
        expect(await SavedTripsService.getSavedTrips(), isEmpty);
      },
    );

    test('trip_with_plans.json is one trip of three plans', () async {
      await load('trip_with_plans.json');
      final trips = await SavedTripsService.getSavedTrips();
      final group = SavedTripsService.groupsOf(trips).single;
      expect([for (final plan in group.plans) plan.letter], ['A', 'B', 'C']);
      for (final plan in group.plans) {
        expect(plan.itinerary.legs, isNotEmpty);
        expect(plan.toName, 'Augustusplatz');
      }
    });
  });
}
