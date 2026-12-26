import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/backup.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/backup_service.dart';
import 'package:transportia/utils/app_version.dart';

import '../support/plan_fixtures.dart';

final _now = DateTime.utc(2026, 12, 21, 9);

/// A phone's storage as 1.0.6 writes it. Literal key names: they are what
/// a released build stored.
Map<String, Object> _phone() => {
  'storage_version': '1.0.6',
  'app_theme': 'light',
  'place_bias': 2,
  'favorite_places': '[{"id":"phone_place"}]',
  'quick_access_layout': '[]',
  'calendar_sync_wanted': true,
  'calendar_sync_calendar': '{"id":7}',
  'calendar_sync_events': '{"trip":{"eventId":1}}',
  'rental_catalogue': '{"cached":true}',
  'last_gps_lat': 52.52,
  'last_gps_lng': 13.41,
};

Future<void> _seed(Map<String, Object> values) async {
  final prefs = SharedPreferencesAsync();
  for (final MapEntry(:key, :value) in values.entries) {
    await switch (value) {
      String() => prefs.setString(key, value),
      bool() => prefs.setBool(key, value),
      int() => prefs.setInt(key, value),
      double() => prefs.setDouble(key, value),
      _ => throw ArgumentError(value),
    };
  }
}

Future<Map<String, Object?>> _stored() => SharedPreferencesAsync().getAll();

Backup _backup(String version, Map<String, Object> values) =>
    Backup(storageVersion: version, madeAt: _now, values: values);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    AppVersion.setForTesting('1.0.6');
  });
  tearDown(() => AppVersion.setForTesting(null));

  group('a snapshot', () {
    test('holds what is the rider\'s, and the version that wrote it', () async {
      await _seed(_phone());

      final backup = await BackupService.snapshot(now: _now);

      expect(backup.storageVersion, '1.0.6');
      expect(backup.madeAt, _now);
      expect(backup.values, {
        'app_theme': 'light',
        'place_bias': 2,
        'favorite_places': '[{"id":"phone_place"}]',
        'quick_access_layout': '[]',
      });
    });

    test('of a fresh install is empty, at this version', () async {
      final backup = await BackupService.snapshot(now: _now);
      expect(backup.values, isEmpty);
      expect(backup.storageVersion, '1.0.6');
    });

    test('keeps a string list a string list', () async {
      await SharedPreferencesAsync().setStringList('modes', ['bus', 'tram']);
      final backup = await BackupService.snapshot(now: _now);
      expect(backup.values['modes'], isA<List<String>>());
    });
  });

  group('a restore', () {
    test(
      'replaces what is the rider\'s and keeps what is the phone\'s',
      () async {
        await _seed(_phone());

        await BackupService.restore(
          _backup('1.0.6', {
            'app_theme': 'dark',
            'favorite_places': '[{"id":"a"},{"id":"b"}]',
            'saved_trips': '[]',
          }),
        );

        final stored = await _stored();
        expect(stored['app_theme'], 'dark');
        expect(stored['favorite_places'], '[{"id":"a"},{"id":"b"}]');
        expect(stored['saved_trips'], '[]');
        // Not in the backup, so not the rider's any more.
        expect(stored.containsKey('place_bias'), isFalse);
        expect(stored.containsKey('quick_access_layout'), isFalse);
        // This phone's.
        expect(stored['rental_catalogue'], '{"cached":true}');
        expect(stored['last_gps_lat'], 52.52);
        expect(stored['calendar_sync_calendar'], '{"id":7}');
        expect(stored['storage_version'], '1.0.6');
      },
    );

    test(
      'switches calendar sync off, forgetting the events it wrote',
      () async {
        await _seed(_phone());

        await BackupService.restore(_backup('1.0.6', {'app_theme': 'dark'}));

        final stored = await _stored();
        expect(stored['calendar_sync_wanted'], isFalse);
        expect(stored.containsKey('calendar_sync_events'), isFalse);
      },
    );

    test('never takes a phone\'s keys from a backup', () async {
      await _seed(_phone());

      await BackupService.restore(
        _backup('1.0.6', {
          'last_gps_lat': 1.0,
          'calendar_sync_calendar': '{"id":99}',
          'storage_version': '0.0.1',
        }),
      );

      final stored = await _stored();
      expect(stored['last_gps_lat'], 52.52);
      expect(stored['calendar_sync_calendar'], '{"id":7}');
      expect(stored['storage_version'], '1.0.6');
    });

    test('brings an older backup up to date through the migrations', () async {
      await _seed(_phone());

      // 1.0.4 kept saved trips without a group; 1.0.5 gives each its own.
      await BackupService.restore(
        _backup('1.0.4', {'saved_trips': '[{"id":"t1"}]'}),
      );

      final stored = await _stored();
      final trips = jsonDecode(stored['saved_trips']! as String) as List;
      expect(trips.single['group'], 't1');
      expect(stored['storage_version'], '1.0.6');
    });

    test('of 1.0.6 gives its plans the ids they are known by', () async {
      AppVersion.setForTesting('1.0.7');
      final trip = SavedTrip.fromItinerary(
        itinerary: Itinerary.fromJson(
          planItineraryJson(departure: DateTime.utc(2030, 6, 1, 9)),
        ),
      );
      final stored = {...trip.toJson(), 'id': 'elsewhere', 'group': 'g'};

      await BackupService.restore(
        _backup('1.0.6', {
          'saved_trips': jsonEncode([stored]),
        }),
      );

      final raw = (await _stored())['saved_trips']! as String;
      expect(jsonDecode(raw), [
        {
          ...jsonDecode(jsonEncode(stored)) as Map<String, dynamic>,
          'parts': [trip.id],
        },
      ]);
      expect((await _stored())['storage_version'], '1.0.7');
    });

    test('refuses a backup from a newer version, changing nothing', () async {
      await _seed(_phone());
      final before = await _stored();
      final newer = _backup('1.0.9', {'app_theme': 'dark'});

      expect(BackupService.isFromNewerVersion(newer), isTrue);
      await expectLater(
        BackupService.restore(newer),
        throwsA(isA<BackupFromNewerVersion>()),
      );
      expect(await _stored(), before);
    });

    test('counts a nightly of this version as this version', () {
      AppVersion.setForTesting('1.0.6-dev.60');
      expect(BackupService.isFromNewerVersion(_backup('1.0.6', {})), isFalse);
      expect(
        BackupService.isFromNewerVersion(_backup('1.0.6-dev.70', {})),
        isFalse,
      );
      expect(BackupService.isFromNewerVersion(_backup('1.0.7', {})), isTrue);
    });

    test('refuses a version it cannot read', () {
      expect(BackupService.isFromNewerVersion(_backup('soon', {})), isTrue);
    });

    test('from another phone\'s file gives that phone\'s data', () async {
      await _seed({
        'storage_version': '1.0.6',
        'app_theme': 'dark',
        'favorite_places': '[{"id":"other"}]',
        'last_gps_lat': 48.1,
      });
      final file = (await BackupService.snapshot(now: _now)).encode();

      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      await _seed(_phone());
      await BackupService.restore(Backup.decode(file));

      final stored = await _stored();
      expect(stored['app_theme'], 'dark');
      expect(stored['favorite_places'], '[{"id":"other"}]');
      expect(stored['last_gps_lat'], 52.52);
    });
  });
}
