import '../models/time_selection.dart';
import 'place_clock.dart';
import 'time_utils.dart';

/// What was searched for, and that nothing is there: 'No trips on Sun 27 Dec
/// after 09:00', 'No trips arrive on Sun 27 Dec by 09:00'. [things] names
/// what was looked for, and [tz] is where the time asked for counts.
String nothingOnDayText(
  TimeSelection asked, {
  required String? tz,
  String things = 'trips',
}) {
  final day = formatDate(asked.dateTime, tz: tz);
  final time = formatTime(asked.dateTime, tz: tz);
  if (asked.isArriveBy) return 'No $things arrive on $day by $time';
  // From midnight on is the whole day.
  final clock = clockAt(asked.dateTime, tz: tz);
  if (clock.hour == 0 && clock.minute == 0) return 'No $things on $day';
  return 'No $things on $day after $time';
}

/// When none of [times] is on the day [asked] for: the one nearest to what
/// was asked, on the day the results are for instead. Null when there is one
/// on that day, or none at all. For an arrival in the night, the day before
/// counts as the day asked for too.
///
/// [times] are when the results leave, or arrive for a search by arrival.
/// Results from before the time asked for, or after it by arrival, come from
/// paging the other way and say nothing about it.
///
/// [tz] is where the time asked for counts, and its days are that place's:
/// the start of the journeys, or where they arrive.
DateTime? nearestOnOtherDay(
  TimeSelection asked,
  Iterable<DateTime> times, {
  required String? tz,
}) {
  final time = asked.dateTime;
  DateTime? nearest;
  for (final candidate in times) {
    final isMinuteAsked = isSameMinute(candidate, time);
    if (asked.isArriveBy) {
      if (candidate.isAfter(time) && !isMinuteAsked) continue;
    } else {
      if (candidate.isBefore(time) && !isMinuteAsked) continue;
    }
    if (_isOnDayAsked(asked, candidate, tz)) return null;
    if (nearest == null ||
        (asked.isArriveBy
            ? candidate.isAfter(nearest)
            : candidate.isBefore(nearest))) {
      nearest = candidate;
    }
  }
  return nearest;
}

/// Until when a night still belongs to the evening before it: whoever has to
/// be there by 00:30 takes a train of that evening, by 05:00 the first one of
/// the day.
const int _kNightEndsHour = 4;

bool _isOnDayAsked(TimeSelection asked, DateTime time, String? tz) {
  if (isSameDay(asked.dateTime, time, tz: tz)) return true;
  return asked.isArriveBy &&
      clockAt(asked.dateTime, tz: tz).hour < _kNightEndsHour &&
      calendarDaysFrom(asked.dateTime, time, tz: tz) == -1;
}
