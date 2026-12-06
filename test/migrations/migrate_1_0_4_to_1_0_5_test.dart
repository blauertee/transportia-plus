import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/migrations/storage_migrations.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/utils/app_version.dart';

import '../support/plan_fixtures.dart';

/// Key names as released builds wrote them, not through `PrefsKeys`.
const _stamp = 'storage_version';
const _savedTrips = 'saved_trips';

/// One saved trip as 1.0.4 wrote it: no group, no letter.
Map<String, dynamic> _tripAsIn104(String tripId, DateTime departure) {
  final itinerary = planItineraryJson(tripId: tripId, departure: departure);
  final id =
      '52.5250,13.3690>52.3667,13.5033@'
      '${departure.toUtc().toIso8601String()}#$tripId';
  return {
    'id': id,
    'fromName': 'S+U Berlin Hauptbahnhof',
    'fromLat': 52.525,
    'fromLon': 13.369,
    'toName': 'Flughafen BER',
    'toLat': 52.3667,
    'toLon': 13.5033,
    'timeSelection': {
      'dateTime': departure.toIso8601String(),
      'isArriveBy': false,
    },
    'departureTime': departure.toIso8601String(),
    'arrivalTime': departure.add(const Duration(minutes: 23)).toIso8601String(),
    'savedAt': departure.toIso8601String(),
    'isDirect': false,
    'itinerary': itinerary,
  };
}

void _seed(Map<String, Object> values) {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData(values);
}

Future<List<Map<String, dynamic>>> _rawTrips() async {
  final raw = await SharedPreferencesAsync().getString(_savedTrips);
  return [
    for (final entry in jsonDecode(raw!) as List) entry as Map<String, dynamic>,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final departure = DateTime.utc(2030, 3, 4, 8, 15);

  setUp(() => AppVersion.setForTesting('1.0.5-dev.41'));
  tearDown(() => AppVersion.setForTesting(null));

  group('upgrading a 1.0.4 nightly install', () {
    test('every saved trip becomes a trip of its own', () async {
      final a = _tripAsIn104('trip-a', departure);
      final b = _tripAsIn104('trip-b', departure.add(const Duration(hours: 2)));
      _seed({
        _stamp: '1.0.4-dev.36',
        _savedTrips: jsonEncode([a, b]),
      });

      await StorageMigrations.run();

      final raw = await _rawTrips();
      expect(raw.map((t) => t['group']), [a['id'], b['id']]);
      expect(raw.any((t) => t.containsKey('letter')), isFalse);

      final groups = TripGroup.fromTrips(raw.map(SavedTrip.fromJson));
      expect(groups, hasLength(2));
      expect(groups.every((g) => !g.hasPlans), isTrue);
    });

    test('the stamp says the running build', () async {
      _seed({_stamp: '1.0.4-dev.36'});

      await StorageMigrations.run();

      expect(await SharedPreferencesAsync().getString(_stamp), '1.0.5-dev.41');
    });

    test('a stable 1.0.4 stamp migrates the same way', () async {
      _seed({
        _stamp: '1.0.4',
        _savedTrips: jsonEncode([_tripAsIn104('trip-a', departure)]),
      });

      await StorageMigrations.run();

      expect((await _rawTrips()).single['group'], isNotNull);
    });

    test('running twice changes nothing more', () async {
      _seed({
        _stamp: '1.0.4-dev.36',
        _savedTrips: jsonEncode([_tripAsIn104('trip-a', departure)]),
      });

      await StorageMigrations.run();
      final once = await SharedPreferencesAsync().getString(_savedTrips);
      await SharedPreferencesAsync().setString(_stamp, '1.0.4-dev.36');
      await StorageMigrations.run();

      expect(await SharedPreferencesAsync().getString(_savedTrips), once);
    });

    test('a trip that already has a group keeps it', () async {
      final a = {..._tripAsIn104('trip-a', departure), 'group': 'kept'};
      _seed({
        _stamp: '1.0.4-dev.36',
        _savedTrips: jsonEncode([a]),
      });

      await StorageMigrations.run();

      expect((await _rawTrips()).single['group'], 'kept');
    });

    test('unreadable saved trips are left exactly as they were', () async {
      _seed({_stamp: '1.0.4-dev.36', _savedTrips: 'not json'});

      await StorageMigrations.run();

      expect(await SharedPreferencesAsync().getString(_savedTrips), 'not json');
    });
  });

  group('the chain', () {
    test('a 1.0.3 install runs both steps', () async {
      _seed({
        'welcome_seen_v1': true,
        _savedTrips: jsonEncode([_tripAsIn104('trip-a', departure)]),
      });

      await StorageMigrations.run();

      final prefs = SharedPreferencesAsync();
      expect(await prefs.getBool('welcome_seen'), isTrue);
      expect((await _rawTrips()).single['group'], isNotNull);
    });

    test('a fresh install runs no step and is stamped', () async {
      _seed({});

      await StorageMigrations.run();

      final prefs = SharedPreferencesAsync();
      expect(await prefs.getString(_stamp), '1.0.5-dev.41');
      expect(await prefs.containsKey(_savedTrips), isFalse);
    });

    test('another nightly of the same version runs no step', () async {
      final a = _tripAsIn104('trip-a', departure);
      _seed({
        _stamp: '1.0.5-dev.40',
        _savedTrips: jsonEncode([a]),
      });

      await StorageMigrations.run();

      // Storage 1.0.5 wrote already has groups; nothing is added.
      expect((await _rawTrips()).single.containsKey('group'), isFalse);
      expect(await SharedPreferencesAsync().getString(_stamp), '1.0.5-dev.41');
    });

    test(
      'a newer build\'s storage is left alone and keeps its stamp',
      () async {
        _seed({_stamp: '1.0.6-dev.50'});

        await StorageMigrations.run();

        expect(
          await SharedPreferencesAsync().getString(_stamp),
          '1.0.6-dev.50',
        );
      },
    );

    test('a step past the running version is not run', () async {
      AppVersion.setForTesting('1.0.4-dev.36');
      _seed({
        _stamp: '1.0.4-dev.30',
        _savedTrips: jsonEncode([_tripAsIn104('trip-a', departure)]),
      });

      await StorageMigrations.run();

      expect((await _rawTrips()).single.containsKey('group'), isFalse);
    });
  });

  group('reading versions', () {
    test('nightly names read as their version', () {
      expect(StorageMigrations.parseVersion('1.0.5-dev.41'), [1, 0, 5]);
      expect(StorageMigrations.parseVersion('1.0.5+6'), [1, 0, 5]);
      expect(StorageMigrations.parseVersion('dev'), isNull);
    });

    test('numbers compare as numbers, missing parts as 0', () {
      int cmp(String a, String b) => StorageMigrations.compareVersions(
        StorageMigrations.parseVersion(a)!,
        StorageMigrations.parseVersion(b)!,
      );
      expect(cmp('1.0.10', '1.0.4'), greaterThan(0));
      expect(cmp('1.0', '1.0.0'), 0);
      expect(cmp('1.0.4-dev.36', '1.0.5'), lessThan(0));
    });
  });
}
