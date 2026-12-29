import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/place_clock.dart';

import '../support/phone_zone.dart';

final DateTime _now = DateTime(2026, 9, 27, 12);

void main() {
  group('toSearchLabel', () {
    test('the default reads as leaving now', () {
      expect(
        TimeSelection.now().toSearchLabel(now: _now, tz: null),
        'Leave now',
      );
    });

    test('today goes unsaid', () {
      final leave = TimeSelection(
        dateTime: DateTime(2026, 9, 27, 14, 5),
        isArriveBy: false,
      );
      final arrive = TimeSelection(
        dateTime: DateTime(2026, 9, 27, 14, 5),
        isArriveBy: true,
      );

      expect(leave.toSearchLabel(now: _now, tz: null), 'Leave 14:05');
      expect(arrive.toSearchLabel(now: _now, tz: null), 'Arrive 14:05');
    });

    test('another day is named', () {
      final tomorrow = TimeSelection(
        dateTime: DateTime(2026, 9, 28, 8, 15),
        isArriveBy: false,
      );
      final later = TimeSelection(
        dateTime: DateTime(2026, 10, 3, 9, 0),
        isArriveBy: true,
      );

      expect(
        tomorrow.toSearchLabel(now: _now, tz: null),
        'Leave Tomorrow 08:15',
      );
      expect(
        later.toSearchLabel(now: _now, tz: null),
        'Arrive Sat 3 Oct 09:00',
      );
    });

    test('a journey’s time, in UTC, reads on the rider’s clock', () {
      final local = DateTime(2026, 9, 27, 14, 5);
      final selection = TimeSelection(
        dateTime: local.toUtc(),
        isArriveBy: false,
      );

      expect(selection.toSearchLabel(now: _now, tz: null), 'Leave 14:05');
      // Late in the evening, the UTC day can be another one.
      final lateEvening = TimeSelection(
        dateTime: DateTime(2026, 9, 28, 0, 30).toUtc(),
        isArriveBy: false,
      );
      expect(
        lateEvening.toSearchLabel(now: _now, tz: null),
        'Leave Tomorrow 00:30',
      );
    });

    test('just before midnight, tomorrow is still named', () {
      final lateNight = DateTime(2026, 9, 27, 23, 59);
      final justAfter = TimeSelection(
        dateTime: DateTime(2026, 9, 28, 0, 1),
        isArriveBy: false,
      );

      expect(
        justAfter.toSearchLabel(now: lateNight, tz: null),
        'Leave Tomorrow 00:01',
      );
    });
  });

  group('for a journey from London to Paris, on a phone in Germany', () {
    usePhoneZone('Europe/Berlin');

    const london = 'Europe/London';
    const paris = 'Europe/Paris';
    final now = DateTime.utc(2026, 12, 29, 8);
    final picked = TimeSelection(
      dateTime: DateTime.utc(2026, 12, 29, 11, 30),
      isArriveBy: false,
    );

    TransitousLocationSuggestion place(String? tz) =>
        TransitousLocationSuggestion(
          id: 'a',
          name: 'A',
          lat: 1,
          lon: 1,
          type: 'STOP',
          tz: tz,
        );

    test('it counts at the start to leave at, at the end to arrive by', () {
      RoutingParams search(TimeSelection time) =>
          RoutingParams(from: place(london), to: place(paris), time: time);

      final leave = search(picked);
      expect(
        leave.time.toSearchLabel(tz: leave.timeTz, now: now),
        'Leave 11:30 GMT',
      );
      final arrive = search(picked.copyWith(isArriveBy: true));
      expect(
        arrive.time.toSearchLabel(tz: arrive.timeTz, now: now),
        'Arrive 12:30',
      );
    });

    test('the digits picked stay when the place they are for changes', () {
      final fromParis = picked.movedTo(from: london, to: paris);
      expect(fromParis.dateTime, DateTime.utc(2026, 12, 29, 10, 30));
      expect(fromParis.toSearchLabel(tz: paris, now: now), 'Leave 11:30');
      expect(
        fromParis.movedTo(from: paris, to: london).dateTime,
        picked.dateTime,
      );
    });

    test('now is now everywhere', () {
      final asked = TimeSelection.now();
      expect(asked.movedTo(from: london, to: paris), same(asked));
    });

    test('stored, it is the same moment after the phone changed zone', () {
      final chosen = TimeSelection(
        dateTime: momentOf(
          DateTime(2026, 12, 29),
          hour: 11,
          minute: 30,
          tz: london,
        ),
        isArriveBy: false,
      );
      final stored = chosen.toJson();
      // With its zone: without one it would be read as the phone's own time.
      expect(stored['dateTime'], '2026-12-29T11:30:00.000Z');

      debugPhoneZone = 'America/New_York';
      expect(
        TimeSelection.fromJson(stored).toSearchLabel(tz: london, now: now),
        'Leave 11:30 GMT',
      );
    });
  });
}
