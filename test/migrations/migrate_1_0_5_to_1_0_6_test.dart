import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/migrations/migrate_1_0_5_to_1_0_6.dart';
import 'package:transportia/migrations/storage_migrations.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/app_version.dart';

import '../support/plan_fixtures.dart';

/// Key names as released builds wrote them, not through `PrefsKeys`.
const _stamp = 'storage_version';
const _savedTrips = 'saved_trips';
const _recentTrips = 'recent_trips';

/// One trip as 1.0.5 wrote it, with the first and last stop the journey
/// touches as its stops, however it was searched. [withEdgeWalks] is a
/// search between two points, without them one between two stops.
Map<String, dynamic> _tripAsIn105(
  String tripId,
  DateTime departure, {
  required bool withEdgeWalks,
}) {
  final itinerary = planItineraryJson(
    tripId: tripId,
    departure: departure,
    withEdgeWalks: withEdgeWalks,
  );
  return {
    'id': '52.5200,13.4050>52.3620,13.5100@$tripId',
    'group': '52.5200,13.4050>52.3620,13.5100@$tripId',
    'fromName': 'Alexanderplatz',
    'fromLat': 52.52,
    'fromLon': 13.405,
    'fromStopId': 'stop-from',
    'toName': 'Flughafen BER',
    'toLat': 52.362,
    'toLon': 13.51,
    'toStopId': 'stop-to',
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

Future<List<Map<String, dynamic>>> _raw(String key) async {
  final raw = await SharedPreferencesAsync().getString(key);
  return [
    for (final entry in jsonDecode(raw!) as List) entry as Map<String, dynamic>,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final departure = DateTime.utc(2030, 3, 4, 8, 15);

  setUp(() => AppVersion.setForTesting('1.0.6-dev.50'));
  tearDown(() => AppVersion.setForTesting(null));

  group('upgrading a 1.0.5 nightly install', () {
    test('a trip searched between two points keeps no stops', () async {
      _seed({
        _stamp: '1.0.5-dev.45',
        _savedTrips: jsonEncode([
          _tripAsIn105('trip-a', departure, withEdgeWalks: true),
        ]),
      });

      await StorageMigrations.run();

      final [raw] = await _raw(_savedTrips);
      expect(raw.containsKey('fromStopId'), isFalse);
      expect(raw.containsKey('toStopId'), isFalse);
      final trip = SavedTrip.fromJson(raw);
      // Searched again from where it was searched, not from the stop it
      // boards at.
      expect(trip.start, const PlannerPlace.at(52.52, 13.405));
      expect(trip.end, const PlannerPlace.at(52.362, 13.51));
    });

    test('a trip searched between two stops keeps them', () async {
      _seed({
        _stamp: '1.0.5-dev.45',
        _recentTrips: jsonEncode([
          _tripAsIn105('trip-b', departure, withEdgeWalks: false),
        ]),
      });

      await StorageMigrations.run();

      final [raw] = await _raw(_recentTrips);
      expect(raw['fromStopId'], 'stop-from');
      expect(raw['toStopId'], 'stop-to');
      expect(SavedTrip.fromJson(raw).start, isA<PlannerStop>());
    });

    test('saved and recent trips are both brought up', () async {
      _seed({
        _stamp: '1.0.5',
        _savedTrips: jsonEncode([
          _tripAsIn105('trip-a', departure, withEdgeWalks: true),
        ]),
        _recentTrips: jsonEncode([
          _tripAsIn105('trip-c', departure, withEdgeWalks: true),
        ]),
      });

      await StorageMigrations.run();

      for (final key in [_savedTrips, _recentTrips]) {
        final [raw] = await _raw(key);
        expect(raw.containsKey('fromStopId'), isFalse, reason: key);
      }
      expect(await SharedPreferencesAsync().getString(_stamp), '1.0.6-dev.50');
    });
  });

  test('running it twice writes what running it once did', () async {
    _seed({
      _savedTrips: jsonEncode([
        _tripAsIn105('trip-a', departure, withEdgeWalks: true),
        _tripAsIn105('trip-b', departure, withEdgeWalks: false),
      ]),
    });
    final prefs = SharedPreferencesAsync();

    await MigrateV105ToV106.run(prefs);
    final once = await prefs.getString(_savedTrips);
    await MigrateV105ToV106.run(prefs);

    expect(await prefs.getString(_savedTrips), once);
  });

  test('unreadable trips are left as they are', () async {
    _seed({_savedTrips: 'not json'});
    final prefs = SharedPreferencesAsync();

    await MigrateV105ToV106.run(prefs);

    expect(await prefs.getString(_savedTrips), 'not json');
  });

  test('a trip without a snapshot is left as it is', () async {
    final trip = _tripAsIn105('trip-a', departure, withEdgeWalks: true)
      ..remove('itinerary');
    _seed({
      _savedTrips: jsonEncode([trip]),
    });
    final prefs = SharedPreferencesAsync();

    await MigrateV105ToV106.run(prefs);

    final [raw] = await _raw(_savedTrips);
    expect(raw['fromStopId'], 'stop-from');
  });
}
