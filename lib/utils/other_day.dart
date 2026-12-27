import '../models/time_selection.dart';
import 'time_utils.dart';

/// What was searched for, and that nothing is there: 'No trips on Sun 27 Dec
/// after 09:00', 'No trips arrive on Sun 27 Dec by 09:00'. [things] names
/// what was looked for.
String nothingOnDayText(TimeSelection asked, {String things = 'trips'}) {
  final day = formatDate(asked.dateTime);
  final time = formatTime(asked.dateTime);
  if (asked.isArriveBy) return 'No $things arrive on $day by $time';
  // From midnight on is the whole day.
  if (time == '00:00') return 'No $things on $day';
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
DateTime? nearestOnOtherDay(TimeSelection asked, Iterable<DateTime> times) {
  final time = asked.dateTime;
  DateTime? nearest;
  for (final candidate in times) {
    final isMinuteAsked = isSameMinute(candidate, time);
    if (asked.isArriveBy) {
      if (candidate.isAfter(time) && !isMinuteAsked) continue;
    } else {
      if (candidate.isBefore(time) && !isMinuteAsked) continue;
    }
    if (_isOnDayAsked(asked, candidate)) return null;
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

bool _isOnDayAsked(TimeSelection asked, DateTime time) {
  if (isSameDay(asked.dateTime, time)) return true;
  return asked.isArriveBy &&
      asked.localDateTime.hour < _kNightEndsHour &&
      calendarDaysFrom(asked.dateTime, time) == -1;
}
