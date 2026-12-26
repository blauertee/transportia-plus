import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/device_calendar.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/calendar_sync_service.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/calendar_fingerprint.dart';

import '../support/fake_calendar_bridge.dart';
import '../support/plan_fixtures.dart';

/// Literals, as released builds have written them.
const String _wantedKey = 'calendar_sync_wanted';
const String _calendarKey = 'calendar_sync_calendar';
const String _eventsKey = 'calendar_sync_events';
const String _tripsKey = 'saved_trips';

const _calendar = DeviceCalendar(
  id: 7,
  name: 'Trips',
  accountName: 'me@cloud.example.org',
  accountType: 'bitfire.at.davdroid',
  color: 0xFF8E5BD0,
);

final _departure = DateTime(2030, 3, 4, 8, 15);
final _dayBefore = DateTime(2030, 3, 3);

SavedTrip _trip(String tripId, {int minutesLater = 0}) =>
    SavedTrip.fromItinerary(
      itinerary: Itinerary.fromJson(
        planItineraryJson(
          tripId: tripId,
          departure: _departure.add(Duration(minutes: minutesLater)),
        ),
      ),
    );

void main() {
  late FakeCalendarBridge bridge;
  late bool permitted;

  // One trip, named after the plan it was founded with.
  final a = _trip('a');
  final b = _trip('b', minutesLater: 30);
  final c = _trip('c', minutesLater: 60);
  final tripKey = a.id;
  final plans = [
    a.asPlan(group: tripKey, letter: 'A'),
    b.asPlan(group: tripKey, letter: 'B'),
    c.asPlan(group: tripKey, letter: 'C'),
  ];

  SharedPreferencesAsync prefs() => SharedPreferencesAsync();

  Future<void> storeTrips(List<SavedTrip> trips) => prefs().setString(
    _tripsKey,
    jsonEncode([for (final trip in trips) trip.toJson()]),
  );

  /// Stores [events]: what each key's event shows, all as the app wrote
  /// them. Returns the event ids in the same order.
  Future<List<int>> storeEvents(Map<String, SavedTrip> events) async {
    final stored = <String, Object>{};
    final ids = <int>[];
    for (final MapEntry(:key, value: trip) in events.entries) {
      final id = await bridge.insertEvent(
        calendarId: _calendar.id,
        title: 'Event',
        description: 'As written',
        location: '',
        start: trip.departureTime,
        end: trip.arrivalTime,
      );
      ids.add(id);
      stored[key] = {
        'event': id,
        'calendar': _calendar.id,
        'fingerprint': calendarEventFingerprint(
          title: 'Event',
          description: 'As written',
          startMillis: trip.departureTime.millisecondsSinceEpoch,
          endMillis: trip.arrivalTime.millisecondsSinceEpoch,
        ),
        'plan': trip.id,
      };
    }
    await prefs().setString(_eventsKey, jsonEncode(stored));
    bridge.calls.clear();
    return ids;
  }

  /// What the app looks after: the event stored under each key.
  Future<Map<String, int>> lookedAfter() async {
    final raw = await prefs().getString(_eventsKey);
    final decoded = jsonDecode(raw!) as Map<String, dynamic>;
    return {
      for (final MapEntry(:key, :value) in decoded.entries)
        key: (value as Map<String, dynamic>)['event'] as int,
    };
  }

  Future<void> tidy({DateTime? now}) =>
      SavedTripsService.tidyCalendar(now: now ?? _dayBefore);

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    bridge = FakeCalendarBridge(calendars: [_calendar]);
    permitted = true;
    CalendarSyncService.bridge = bridge;
    CalendarSyncService.hasAccess = () async => permitted;
    await prefs().setBool(_wantedKey, true);
    await prefs().setInt(_calendarKey, _calendar.id);
  });

  group('an event for every plan', () {
    late int eventA, eventB, eventC;

    setUp(() async {
      await storeTrips(plans);
      [eventA, eventB, eventC] = await storeEvents({a.id: a, b.id: b, c.id: c});
    });

    test('leaves Plan A\'s', () async {
      await tidy();

      expect(bridge.events.keys, [eventA]);
      expect(await lookedAfter(), {tripKey: eventA});
    });

    test('a second run finds nothing to do', () async {
      await tidy();
      final after = await prefs().getString(_eventsKey);
      bridge.calls.clear();

      await tidy();

      expect(bridge.calls, isEmpty);
      expect(await prefs().getString(_eventsKey), after);
    });

    test('one the rider edited stays theirs and is forgotten', () async {
      bridge.events[eventB]!.title = 'Mine now';

      await tidy();

      expect(bridge.events.keys, [eventA, eventB]);
      expect(await lookedAfter(), {tripKey: eventA});
    });

    test('one the rider moved stays theirs and is forgotten', () async {
      bridge.events[eventB]!.calendarId = 8;
      final event = bridge.events[eventC]!;
      event.start = event.start.add(const Duration(minutes: 5));

      await tidy();

      expect(bridge.events.keys, [eventA, eventB, eventC]);
      expect(await lookedAfter(), {tripKey: eventA});
    });

    test('one the rider deleted is forgotten', () async {
      bridge.events.remove(eventB);
      bridge.events[eventC]!.isDeleted = true;

      await tidy();

      expect(bridge.calls, isNot(contains('deleteEvent')));
      expect(await lookedAfter(), {tripKey: eventA});
    });

    test('goes too when the trip is over but still listed', () async {
      await tidy(now: _departure.add(const Duration(days: 20)));

      expect(bridge.events.keys, [eventA]);
    });

    test('goes with a trip that was removed', () async {
      // Removing the trip took the event under its group only.
      await CalendarSyncService.onRemoved(tripKey);
      await storeTrips([]);
      expect(bridge.events.keys, [eventB, eventC]);

      await tidy();

      expect(bridge.events, isEmpty);
      expect(await lookedAfter(), isEmpty);
    });

    for (final prunesFirst in [true, false]) {
      test('stays as history of a trip cleared as long past, tidied '
          '${prunesFirst ? 'after' : 'before'} the clearing', () async {
        final later = _departure.add(const Duration(days: 40));
        if (prunesFirst) await SavedTripsService.pruneExpired(now: later);
        await tidy(now: later);
        if (!prunesFirst) await SavedTripsService.pruneExpired(now: later);
        // In turn after what pruning told the calendar.
        await CalendarSyncService.currentCalendar();
        await pumpEventQueue();

        expect(bridge.events.keys, [eventA, eventB, eventC]);
        expect(await lookedAfter(), isEmpty);
      });
    }

    test('nothing happens without the permission', () async {
      permitted = false;
      await tidy();

      expect(bridge.calls, isEmpty);
      expect(await lookedAfter(), hasLength(3));
    });

    test('nothing happens with the setting off', () async {
      await prefs().setBool(_wantedKey, false);
      await tidy();

      expect(bridge.calls, isEmpty);
      expect(await lookedAfter(), hasLength(3));
    });

    test('nothing happens when a saved trip cannot be read', () async {
      // It may be the trip the events are for.
      await prefs().setString(_tripsKey, '[{"id": "from a later version"}]');
      await tidy();
      await prefs().setString(_tripsKey, 'not JSON');
      await tidy();

      expect(bridge.calls, isEmpty);
      expect(await lookedAfter(), hasLength(3));
    });

    test('Android refusing midway fails nothing, and is made up for', () async {
      bridge.isRevoked = true;
      await expectLater(tidy(), completes);
      expect(await lookedAfter(), hasLength(3));

      bridge.isRevoked = false;
      await tidy();
      expect(bridge.events.keys, [eventA]);
    });
  });

  group('Plan A swapped', () {
    setUp(
      () => storeTrips([
        a.asPlan(group: tripKey, letter: 'B'),
        b.asPlan(group: tripKey, letter: 'A'),
      ]),
    );

    test('before an event for each: Plan A\'s is kept as it is, under the '
        'trip', () async {
      final [_, eventB] = await storeEvents({a.id: a, b.id: b});

      await tidy();

      expect(bridge.events.keys, [eventB]);
      expect(bridge.calls, isNot(contains('insertEvent')));
      expect(await lookedAfter(), {tripKey: eventB});

      // Found by the trip now: no second event, and removed with it.
      await CalendarSyncService.onMainChanged(
        b.asPlan(group: tripKey, letter: 'A'),
      );
      expect(bridge.events.keys, [eventB]);
      await CalendarSyncService.onRemoved(tripKey);
      expect(bridge.events, isEmpty);
    });

    test('an edited Plan A event is put under the trip unread', () async {
      final [eventB] = await storeEvents({b.id: b});
      bridge.events[eventB]!.title = 'Mine now';

      await tidy();

      expect(bridge.calls, isEmpty);
      expect(await lookedAfter(), {tripKey: eventB});
    });

    test('unseen by the calendar: the trip\'s event moves to it', () async {
      await storeEvents({tripKey: a});

      await tidy();

      final event = bridge.events.values.single;
      expect(event.start.isAtSameMomentAs(b.departureTime), isTrue);
      expect((await lookedAfter()).keys, [tripKey]);
    });

    test(
      'unseen, and the event edited: it stays and none is written',
      () async {
        final [eventA] = await storeEvents({tripKey: a});
        bridge.events[eventA]!.title = 'Mine now';

        await tidy();

        expect(bridge.events.keys, [eventA]);
        expect(await lookedAfter(), isEmpty);
      },
    );
  });

  test('events written before trips had plans are left as they are', () async {
    await storeTrips([a]);
    final [eventA] = await storeEvents({a.id: a});
    final raw = await prefs().getString(_eventsKey);
    final stored = jsonDecode(raw!) as Map<String, dynamic>;
    (stored[a.id] as Map<String, dynamic>).remove('plan');
    await prefs().setString(_eventsKey, jsonEncode(stored));

    await tidy();

    expect(bridge.calls, isEmpty);
    expect(await lookedAfter(), {a.id: eventA});
  });

  test('without any events the trips are not even read', () async {
    await CalendarSyncService.tidy(
      readTrips: () async => fail('read'),
      keepEndedBefore: _dayBefore,
    );

    expect(bridge.calls, isEmpty);
  });
}
