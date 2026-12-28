import 'place_clock.dart';

/// [dateTime] as the clock at the place shows it: '14:50', and '11:31 GMT'
/// where that clock isn't the phone's.
///
/// [tz] is the place's time zone, null where it isn't known or the time is
/// the phone's own; see `place_clock.dart`.
String formatTime(
  DateTime? dateTime, {
  required String? tz,
  String nullPlaceholder = '-',
}) {
  if (dateTime == null) return nullPlaceholder;
  return [clockDigits(dateTime, tz: tz), ?zoneSign(dateTime, tz: tz)].join(' ');
}

/// [formatTime] without the zone: only for what draws [zoneSign] itself,
/// smaller or under the time.
String clockDigits(DateTime dateTime, {required String? tz}) {
  final clock = clockAt(dateTime, tz: tz);
  final hour = clock.hour.toString().padLeft(2, '0');
  final minute = clock.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// The start of the minute the clock shows at [time].
DateTime minuteOf(DateTime time) => time.subtract(
  Duration(
    seconds: time.second,
    milliseconds: time.millisecond,
    microseconds: time.microsecond,
  ),
);

/// Whether [a] and [b] fall in the same minute, whatever clock shows them:
/// every zone is whole minutes from the next.
bool isSameMinute(DateTime a, DateTime b) =>
    minuteOf(a).isAtSameMomentAs(minuteOf(b));

Duration? computeDelay(
  DateTime? scheduledTime,
  DateTime actualTime, {
  Duration threshold = const Duration(minutes: 1),
}) {
  if (scheduledTime == null) return null;
  final diff = actualTime.difference(scheduledTime);
  if (diff.inSeconds.abs() < threshold.inSeconds) return null;
  return diff;
}

String formatDelay(Duration delay) {
  final isNegative = delay.isNegative;
  final totalMinutes = delay.inMinutes.abs();
  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;
  final buffer = <String>[];
  if (hours > 0) buffer.add('${hours}h');
  if (minutes > 0 || buffer.isEmpty) buffer.add('${minutes}m');
  final sign = isNegative ? '-' : '+';
  return '$sign${buffer.join(' ')}';
}

const List<String> _weekdayNames = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

const List<String> _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _fullMonthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// How many calendar days [dateTime] is after [now] on the calendar at [tz]:
/// 0 for today, 1 for tomorrow, negative for the past.
int calendarDaysFrom(DateTime now, DateTime dateTime, {required String? tz}) =>
    dayAt(dateTime, tz: tz).difference(dayAt(now, tz: tz)).inDays;

/// Whether [a] and [b] fall on the same day of the calendar at [tz].
bool isSameDay(DateTime a, DateTime b, {required String? tz}) =>
    calendarDaysFrom(a, b, tz: tz) == 0;

/// A moment, and the time zone of the place it is at: what a list that names
/// each day once goes by.
typedef PlaceTime = ({DateTime at, String? tz});

/// Whether a list that names each day once names it over an entry at [time]:
/// over the first one, and wherever the entry [before] is on another day.
/// Each is on the day its own place has.
bool startsDay(PlaceTime time, {required PlaceTime? before}) =>
    before == null ||
    dayAt(before.at, tz: before.tz) != dayAt(time.at, tz: time.tz);

/// The date at [tz] with its weekday, e.g. 'Mon 28 Dec': how the app says
/// which day a trip is on, everywhere.
String formatDate(DateTime dateTime, {required String? tz}) =>
    _formatDay(dayAt(dateTime, tz: tz));

String _formatDay(DateTime day) =>
    '${formatWeekday(day)} ${formatDayMonth(day)}';

/// The day or days from [start] to [end], each by the clock of its own place:
/// 'Mon 28 Dec', or, for a trip over midnight, 'Mon 28 – Tue 29 Dec' and
/// 'Thu 31 Dec – Fri 1 Jan'.
String formatDateRange(
  DateTime start,
  DateTime end, {
  required String? startTz,
  required String? endTz,
}) {
  final from = dayAt(start, tz: startTz);
  final to = dayAt(end, tz: endTz);
  if (from == to) return _formatDay(from);
  final first = from.month == to.month
      ? '${formatWeekday(from)} ${from.day}'
      : _formatDay(from);
  return '$first – ${_formatDay(to)}';
}

/// The date, and next to now also what it is called there: 'Today, Thu 24
/// Dec', 'Tomorrow, Fri 25 Dec', and just 'Mon 28 Dec' further off. For a
/// trip getting in at [end], in [endTz], both days when that is past
/// midnight.
///
/// Today is the place's too, as the date beside it is: at half past midnight
/// in Berlin it is still the day before in London.
String formatRelativeDay(
  DateTime dateTime, {
  required String? tz,
  DateTime? end,
  String? endTz,
  DateTime? now,
}) {
  final date = end == null
      ? formatDate(dateTime, tz: tz)
      : formatDateRange(dateTime, end, startTz: tz, endTz: endTz);
  return switch (calendarDaysFrom(now ?? DateTime.now(), dateTime, tz: tz)) {
    0 => 'Today, $date',
    1 => 'Tomorrow, $date',
    -1 => 'Yesterday, $date',
    _ => date,
  };
}

/// Short weekday name, e.g. 'Thu'.
String formatWeekday(DateTime dateTime) => _weekdayNames[dateTime.weekday - 1];

/// Day of month and short month name, e.g. '25 Sep'.
String formatDayMonth(DateTime dateTime) =>
    '${dateTime.day} ${_monthNames[dateTime.month - 1]}';

/// Month name and year, e.g. 'September 2026'.
String formatMonthYear(DateTime dateTime) =>
    '${_fullMonthNames[dateTime.month - 1]} ${dateTime.year}';

/// The month holding [month] laid out as calendar rows, Monday first: whole
/// weeks of seven, with null for the cells before the 1st and after the last
/// day.
List<DateTime?> monthGrid(DateTime month) {
  final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
  final leadingBlanks = DateTime(month.year, month.month).weekday - 1;
  final cellCount =
      ((leadingBlanks + daysInMonth + DateTime.daysPerWeek - 1) ~/
          DateTime.daysPerWeek) *
      DateTime.daysPerWeek;
  return [
    for (var cell = 0; cell < cellCount; cell++)
      cell < leadingBlanks || cell >= leadingBlanks + daysInMonth
          ? null
          : DateTime(month.year, month.month, cell - leadingBlanks + 1),
  ];
}

/// Local midnight of each calendar day from [first] to [last], both included;
/// empty when [last] is before [first].
///
/// Steps by calendar day rather than by 24 hours, so a daylight-saving switch
/// neither skips nor repeats a day.
List<DateTime> calendarDays(DateTime first, DateTime last) {
  final end = DateTime(last.year, last.month, last.day);
  return [
    for (
      var day = DateTime(first.year, first.month, first.day);
      !day.isAfter(end);
      day = DateTime(day.year, day.month, day.day + 1)
    )
      day,
  ];
}

String formatIso8601Millis(DateTime dateTime) {
  final utc = dateTime.toUtc();
  final base = utc.toIso8601String();
  final dot = base.indexOf('.');
  if (dot == -1) {
    return base;
  }
  final millis = utc.millisecond.toString().padLeft(3, '0');
  return '${base.substring(0, dot)}.${millis}Z';
}
