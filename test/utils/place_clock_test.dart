import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_all.dart' as full;
import 'package:timezone/timezone.dart' as zones;
import 'package:transportia/utils/place_clock.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/utils/zone_aliases.dart';

import '../support/phone_zone.dart';

const _berlin = 'Europe/Berlin';
const _london = 'Europe/London';
const _paris = 'Europe/Paris';

void main() {
  usePhoneZoneHere(_berlin);

  group('a time by the clock of its place', () {
    final leaves = DateTime.utc(2026, 12, 29, 11, 31);

    test('is the station’s own, and says its zone where the phone’s is '
        'another', () {
      expect(formatTime(leaves, tz: _london), '11:31 GMT');
    });

    test('says no zone where the clock is the phone’s', () {
      expect(formatTime(leaves, tz: _paris), '12:31');
      expect(formatTime(leaves, tz: _berlin), '12:31');
    });

    test('is the phone’s for a place without a zone, or one not known', () {
      expect(formatTime(leaves, tz: null), '12:31');
      expect(formatTime(leaves, tz: ''), '12:31');
      expect(formatTime(leaves, tz: 'Mars/Olympus_Mons'), '12:31');
    });

    test('goes by the offset, not by the name of the zone', () {
      // Berlin's in winter, an hour behind it in summer.
      expect(formatTime(leaves, tz: 'Africa/Algiers'), '12:31');
      expect(
        formatTime(DateTime.utc(2026, 7, 1, 11, 31), tz: 'Africa/Algiers'),
        '12:31 GMT+1',
      );
    });

    test('says a summer time in London as GMT+1', () {
      final summer = DateTime.utc(2026, 7, 1, 11, 31);
      expect(formatTime(summer, tz: _london), '12:31 GMT+1');
    });

    test('is the same moment whatever the phone is set to', () {
      debugPhoneZone = _london;
      expect(formatTime(leaves, tz: _london), '11:31');
      expect(formatTime(leaves, tz: _paris), '12:31 GMT+1');
    });
  });

  test('zones of half and quarter hours, and behind GMT', () {
    final time = DateTime.utc(2026, 12, 29, 12);
    expect(formatTime(time, tz: 'Asia/Kolkata'), '17:30 GMT+5:30');
    expect(formatTime(time, tz: 'Asia/Kathmandu'), '17:45 GMT+5:45');
    expect(formatTime(time, tz: 'America/St_Johns'), '08:30 GMT-3:30');
    expect(formatTime(time, tz: 'America/New_York'), '07:00 GMT-5');
  });

  group('the day', () {
    test(
      'is the place’s: near midnight it can be another than the phone’s',
      () {
        final time = DateTime.utc(2026, 12, 28, 23, 30);
        expect(formatDate(time, tz: _london), 'Mon 28 Dec');
        expect(formatDate(time, tz: _berlin), 'Tue 29 Dec');
      },
    );

    test('of a journey is each end’s own', () {
      // 23:30 in London to 02:00 in Paris.
      expect(
        formatDateRange(
          DateTime.utc(2026, 12, 28, 23, 30),
          DateTime.utc(2026, 12, 29, 1),
          startTz: _london,
          endTz: _paris,
        ),
        'Mon 28 – Tue 29 Dec',
      );
      // 00:10 in Paris to 23:40 in London, the day before by the clock there.
      expect(
        formatDateRange(
          DateTime.utc(2026, 12, 28, 23, 10),
          DateTime.utc(2026, 12, 28, 23, 40),
          startTz: _paris,
          endTz: _london,
        ),
        'Tue 29 – Mon 28 Dec',
      );
    });

    test('today and tomorrow are the place’s, as the date beside them', () {
      // 00:30 in Berlin, and still the evening before in London.
      final now = DateTime.utc(2026, 12, 28, 23, 30);
      final morning = DateTime.utc(2026, 12, 29, 8);
      expect(
        formatRelativeDay(morning, tz: _london, now: now),
        'Tomorrow, Tue 29 Dec',
      );
      expect(
        formatRelativeDay(morning, tz: _berlin, now: now),
        'Today, Tue 29 Dec',
      );
    });

    test('a list names it again only where the places’ days differ', () {
      final time = DateTime.utc(2026, 12, 28, 23, 30);
      bool starts(String tz, String beforeTz) =>
          startsDay((at: time, tz: tz), before: (at: time, tz: beforeTz));
      expect(starts(_london, _london), isFalse);
      expect(starts(_paris, _berlin), isFalse);
      expect(starts(_berlin, _london), isTrue);
    });
  });

  group('when a clock shows a time', () {
    DateTime at(int hour, int minute, String? tz, {DateTime? on}) => momentOf(
      on ?? DateTime(2026, 12, 29),
      hour: hour,
      minute: minute,
      tz: tz,
    );

    test('is a moment, in UTC', () {
      expect(at(11, 30, _london), DateTime.utc(2026, 12, 29, 11, 30));
      expect(at(11, 30, _paris), DateTime.utc(2026, 12, 29, 10, 30));
      expect(at(11, 30, null), DateTime.utc(2026, 12, 29, 10, 30));
      expect(at(0, 0, 'Asia/Kolkata'), DateTime.utc(2026, 12, 28, 18, 30));
    });

    test('an hour that comes twice is the first', () {
      // Berlin's clocks go back from 03:00 to 02:00 at 01:00 UTC.
      final night = DateTime(2026, 10, 25);
      expect(at(1, 59, _berlin, on: night), DateTime.utc(2026, 10, 24, 23, 59));
      expect(at(2, 30, _berlin, on: night), DateTime.utc(2026, 10, 25, 0, 30));
      expect(at(3, 0, _berlin, on: night), DateTime.utc(2026, 10, 25, 2));
    });

    test('an hour that is skipped is the one after it', () {
      // They go forward from 02:00 to 03:00 at 01:00 UTC.
      final night = DateTime(2026, 3, 29);
      expect(at(1, 59, _berlin, on: night), DateTime.utc(2026, 3, 29, 0, 59));
      expect(at(2, 30, _berlin, on: night), DateTime.utc(2026, 3, 29, 1, 30));
      expect(formatTime(at(2, 30, _berlin, on: night), tz: _berlin), '03:30');
      expect(at(3, 0, _berlin, on: night), DateTime.utc(2026, 3, 29, 1));
      // West of Greenwich too.
      final there = DateTime(2026, 3, 8);
      expect(
        formatTime(
          at(2, 30, 'America/New_York', on: there),
          tz: 'America/New_York',
        ),
        '03:30 GMT-4',
      );
    });
  });

  test('two times of one minute are, whatever the zones', () {
    final time = DateTime.utc(2026, 12, 29, 11, 31, 20);
    expect(isSameMinute(time, time.add(const Duration(seconds: 39))), isTrue);
    expect(isSameMinute(time, time.add(const Duration(seconds: 40))), isFalse);
    expect(isSameMinute(time, time.toLocal()), isTrue);
  });

  // `package:timezone` in its full form knows every name; the app's table is
  // the small one, with the aliases for the rest.
  test('every zone there is keeps its time in the app’s own table', () {
    // Loads the small table, which the full one then takes the place of.
    expect(clockOffset(DateTime.utc(2026), tz: _london), Duration.zero);
    full.initializeTimeZones();
    final all = zones.timeZoneDatabase.locations;
    expect(all.length, greaterThan(500));
    final off = <String>[];
    // From before anybody saved a trip to near the end of the small table.
    for (final MapEntry(key: name, value: zone) in all.entries) {
      for (var month = 0; month < 12 * 6; month++) {
        final time = DateTime.utc(2025, 1 + month, 15);
        final right = zone.timeZone(time.millisecondsSinceEpoch).offset;
        if (clockOffset(time, tz: name) == right) continue;
        off.add('$name at $time');
        break;
      }
    }
    expect(off, isEmpty);
    expect(kZoneAliases.keys.where((name) => !all.containsKey(name)), isEmpty);
  });
}
