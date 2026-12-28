import 'package:flutter/foundation.dart';
import 'package:timezone/data/latest_10y.dart' as table;
import 'package:timezone/timezone.dart' as zones;

import 'zone_aliases.dart';

/// Reads the clock on the wall at a place.
///
/// The one place an instant becomes a day, an hour and a minute, or the other
/// way round. A place is given by its IANA zone, as the planner sends it with
/// every stop (`TransitPlace.tz`); null, or a name the table doesn't have,
/// stands for the phone's own clock. `test/place_clock_guard_test.dart` fails
/// on `toLocal()` anywhere else.

/// The zones, read on the first use: 3 ms, and not before a place's time is
/// shown, so that the app's start doesn't wait for it.
final Map<String, zones.Location> _zones = () {
  table.initializeTimeZones();
  // The package has one table for all; this is the app's own.
  return {...zones.timeZoneDatabase.locations};
}();

zones.Location? _zoneOf(String? tz) {
  if (tz == null || tz.isEmpty) return null;
  return _zones[tz] ?? _zones[kZoneAliases[tz]];
}

/// The zone the phone is set to, for a test that must not depend on the
/// machine it runs on. Null is the machine's own.
@visibleForTesting
String? debugPhoneZone;

/// How far the clock at [tz] is ahead of UTC at [time].
Duration clockOffset(DateTime time, {required String? tz}) {
  final zone = _zoneOf(tz) ?? _zoneOf(debugPhoneZone);
  if (zone == null) return time.toLocal().timeZoneOffset;
  return zone.timeZone(time.millisecondsSinceEpoch).offset;
}

/// What the clock at [tz] reads at [time]: its year, month, day, hour and
/// minute, to be printed or compared. It is no moment in time itself.
DateTime clockAt(DateTime time, {required String? tz}) =>
    time.toUtc().add(clockOffset(time, tz: tz));

/// The day on the calendar at [tz] at [time], as [clockAt] gives it.
DateTime dayAt(DateTime time, {required String? tz}) {
  final clock = clockAt(time, tz: tz);
  return DateTime.utc(clock.year, clock.month, clock.day);
}

/// When the clock at [tz] shows [hour]:[minute] on [day], a date by its
/// year, month and day alone.
///
/// An hour that comes twice, as the clocks go back, is the first of the two;
/// one that is skipped, as they go forward, is as much later as they jump.
DateTime momentOf(
  DateTime day, {
  int hour = 0,
  int minute = 0,
  required String? tz,
}) {
  final shown = DateTime.utc(day.year, day.month, day.day, hour, minute);
  // No two changes of the clock are within a day of each other.
  const around = Duration(days: 1);
  final before = clockOffset(shown.subtract(around), tz: tz);
  final after = clockOffset(shown.add(around), tz: tz);
  final isAfter =
      before != after &&
      clockOffset(shown.subtract(before), tz: tz) != before &&
      clockOffset(shown.subtract(after), tz: tz) == after;
  return shown.subtract(isAfter ? after : before);
}

/// What tells the clock at [tz] from the phone's: 'GMT', 'GMT+1',
/// 'GMT-3:30'. Null where both show the same at [time], so that a time with
/// no sign is always one by the phone's clock.
String? zoneSign(DateTime time, {required String? tz}) {
  final offset = clockOffset(time, tz: tz);
  if (offset == clockOffset(time, tz: null)) return null;
  return zoneName(offset);
}

/// 'GMT' for a clock [offset] ahead of UTC, with the hours it is.
String zoneName(Duration offset) {
  final minutes = offset.inMinutes.abs();
  if (minutes == 0) return 'GMT';
  final hours = minutes ~/ Duration.minutesPerHour;
  final rest = minutes % Duration.minutesPerHour;
  return 'GMT${offset.isNegative ? '-' : '+'}$hours'
      '${rest == 0 ? '' : ':${rest.toString().padLeft(2, '0')}'}';
}
