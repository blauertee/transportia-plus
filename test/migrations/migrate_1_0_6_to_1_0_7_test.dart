import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/migrations/migrate_1_0_6_to_1_0_7.dart';
import 'package:transportia/migrations/storage_migrations.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_journey.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/app_version.dart';

import '../support/joined_trip_fixture.dart';

/// Key names as released builds wrote them, not through `PrefsKeys`.
const _stamp = 'storage_version';
const _savedTrips = 'saved_trips';
const _recentTrips = 'recent_trips';
const _calendarEvents = 'calendar_sync_events';

final _day = DateTime.utc(2030, 6, 1);

const _berlin = '52.5251,13.3694';
const _muenchen = '48.1402,11.5583';

/// The tram stop outside München Hbf, 60 m from the platform.
const _muenchenTram = '48.1408,11.5583';

const _onA =
    '51.3455,12.3812>$_muenchen@2030-06-01T10:30:00.000Z#ice600#ice700';
const _onB =
    '51.3455,12.3812>$_muenchen@2030-06-01T11:00:00.000Z#ice601#ice701';

/// [journey] as 1.0.6 stored it, as a plan of the trip 'g'.
Map<String, dynamic> _planAsIn106(
  Itinerary journey, {
  required String id,
  String group = 'g',
  String? letter,
  String? label,
  List<String> parts = const [],
}) => {
  'id': id,
  'group': group,
  'letter': ?letter,
  'label': ?label,
  'fromName': 'Berlin Hbf',
  'fromLat': 52.5251,
  'fromLon': 13.3694,
  'fromStopId': 'b',
  'toName': 'München Hbf',
  'toLat': 48.1408,
  'toLon': 11.5583,
  'toStopId': 'm',
  'timeSelection': {
    'dateTime': journey.startTime.toIso8601String(),
    'isArriveBy': false,
  },
  'departureTime': journey.startTime.toIso8601String(),
  'arrivalTime': journey.endTime.toIso8601String(),
  'savedAt': '2030-05-01T09:00:00.000Z',
  'isDirect': false,
  'itinerary': journey.sourceJson,
  if (parts.isNotEmpty) 'parts': parts,
};

void _seed(Map<String, Object> values) {
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData(values);
}

Future<List<dynamic>> _raw(String key) async =>
    jsonDecode((await SharedPreferencesAsync().getString(key))!) as List;

/// [value] as it reads back from storage.
Object? _stored(Object? value) => jsonDecode(jsonEncode(value));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Itinerary a, b;
  setUp(() async {
    AppVersion.setForTesting('1.0.7-dev.60');
    final plans = await joinedPlans(_day);
    a = plans[0].itinerary;
    b = plans[1].itinerary;
  });
  tearDown(() => AppVersion.setForTesting(null));

  const ownA =
      '$_berlin>$_muenchen@2030-06-01T09:00:00.000Z#ice500#ice600#ice700';
  const ownB =
      '$_berlin>$_muenchen@2030-06-01T09:00:00.000Z#ice500#ice601#ice701';
  const tramB =
      '$_berlin>$_muenchenTram@2030-06-01T09:00:00.000Z#ice500#ice601#ice701';

  test('a plan stored under another id than its snapshot gives gets that '
      'one too, and nothing else changes', () async {
    final planA = _planAsIn106(a, id: ownA, letter: 'A', label: 'Holiday');
    final planB = _planAsIn106(b, id: tramB, letter: 'B', label: 'Holiday');
    final recent = jsonEncode([_planAsIn106(a, id: ownA)]);
    _seed({
      _stamp: '1.0.6-dev.50',
      _savedTrips: jsonEncode([planA, planB]),
      _recentTrips: recent,
      _calendarEvents: '{"g":{"eventId":1}}',
    });
    SavedJourney? find(List<dynamic> stored) => SavedJourney.find(
      [for (final plan in stored) SavedTrip.fromJson(plan)],
      SavedTrip.idOf(b),
      b,
    );
    expect(find(await _raw(_savedTrips)), isNull);

    await StorageMigrations.run();

    final stored = await _raw(_savedTrips);
    expect(stored, [
      _stored(planA),
      _stored({
        ...planB,
        'parts': [ownB],
      }),
    ]);
    expect(find(stored)?.plan.letter, 'B');
    expect(find(stored)?.isWhole, isTrue);
    final prefs = SharedPreferencesAsync();
    expect(await prefs.getString(_recentTrips), recent);
    expect(await prefs.getString(_calendarEvents), '{"g":{"eventId":1}}');
    expect(await prefs.getString(_stamp), '1.0.7-dev.60');
  });

  test(
    'a part goes from a plan that does not ride it, where another does',
    () async {
      _seed({
        _savedTrips: jsonEncode([
          _planAsIn106(a, id: ownA, letter: 'A', parts: [_onA]),
          _planAsIn106(b, id: ownB, letter: 'B', parts: [_onA, _onB]),
        ]),
      });

      await MigrateV106ToV107.run(SharedPreferencesAsync());

      final [planA, planB] = await _raw(_savedTrips);
      expect(planA['parts'], [_onA]);
      expect(planB['parts'], [_onB]);
    },
  );

  test('a part no plan left rides stays, and one only renumbered', () async {
    // Plan A was removed; and a plan whose rides have new ids since, beside
    // one that still has the old ones.
    final renumbered = Itinerary.fromJson({
      ...a.sourceJson!,
      'legs': [
        for (final leg in a.sourceJson!['legs'] as List)
          {
            ...leg as Map<String, dynamic>,
            if (leg['tripId'] != null) 'tripId': 'new-${leg['tripId']}',
          },
      ],
    });
    final removed = _planAsIn106(b, id: ownB, parts: [_onA, _onB]);
    _seed({
      _savedTrips: jsonEncode([removed]),
    });
    await MigrateV106ToV107.run(SharedPreferencesAsync());
    expect(await _raw(_savedTrips), [_stored(removed)]);

    final ownNow = SavedTrip.idOf(renumbered)!;
    _seed({
      _savedTrips: jsonEncode([
        _planAsIn106(a, id: ownA, letter: 'A', parts: [_onA]),
        // Joined from a plan already renumbered: none of its ids has the
        // old names of the part.
        _planAsIn106(renumbered, id: ownNow, letter: 'B', parts: [_onA]),
      ]),
    });
    await MigrateV106ToV107.run(SharedPreferencesAsync());
    final [_, planB] = await _raw(_savedTrips);
    expect(planB['parts'], [_onA]);
  });

  test('storage with nothing to put right is not written', () async {
    // Not as jsonEncode would write it, so a rewrite would show.
    final raw =
        ' ${jsonEncode([
          _planAsIn106(a, id: ownA, parts: [_onA]),
        ])}';
    _seed({_savedTrips: raw});
    final prefs = SharedPreferencesAsync();

    await MigrateV106ToV107.run(prefs);

    expect(await prefs.getString(_savedTrips), raw);
  });

  test('an id from before every ride counted needs none: it is read as the '
      'plan\'s own', () async {
    const old = '$_berlin>$_muenchen@2030-06-01T09:00:00.000Z#ice500';
    final plan = _planAsIn106(a, id: old, group: old);
    _seed({
      _savedTrips: jsonEncode([plan]),
    });

    await MigrateV106ToV107.run(SharedPreferencesAsync());

    expect(await _raw(_savedTrips), [_stored(plan)]);
  });

  test('entries it cannot read are left as they are, the others brought up, '
      'and a second run changes nothing', () async {
    final noTimes = _planAsIn106(a, id: ownA)..remove('departureTime');
    final noLegs = {
      ..._planAsIn106(a, id: ownA),
      'itinerary': {...a.sourceJson!, 'legs': <Object>[]},
    };
    final brokenLegs = {
      ..._planAsIn106(a, id: ownA),
      'itinerary': {
        ...a.sourceJson!,
        'legs': [1],
      },
    };
    _seed({
      _stamp: '1.0.6',
      _savedTrips: jsonEncode([
        'not a trip',
        noTimes,
        noLegs,
        brokenLegs,
        _planAsIn106(a, id: ownA, letter: 'A', parts: [_onA]),
        _planAsIn106(b, id: tramB, letter: 'B', parts: [_onA, _onB]),
      ]),
    });
    final prefs = SharedPreferencesAsync();

    await StorageMigrations.run();

    final once = await prefs.getString(_savedTrips);
    final stored = await _raw(_savedTrips);
    expect(stored.take(4), [
      'not a trip',
      _stored(noTimes),
      _stored(noLegs),
      _stored(brokenLegs),
    ]);
    expect(stored.last['parts'], [_onB, ownB]);

    await MigrateV106ToV107.run(prefs);
    expect(await prefs.getString(_savedTrips), once);
  });

  test('unreadable trips, none, or no list are left as they are', () async {
    for (final raw in ['not json', '', '{}', '[]']) {
      _seed({_savedTrips: raw});
      final prefs = SharedPreferencesAsync();
      await MigrateV106ToV107.run(prefs);
      expect(await prefs.getString(_savedTrips), raw);
    }
    _seed({});
    final prefs = SharedPreferencesAsync();
    await MigrateV106ToV107.run(prefs);
    expect(await prefs.containsKey(_savedTrips), isFalse);
  });
}
