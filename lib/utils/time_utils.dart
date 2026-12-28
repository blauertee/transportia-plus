String formatTime(DateTime? dateTime, {String nullPlaceholder = '-'}) {
  if (dateTime == null) return nullPlaceholder;

  final local = dateTime.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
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

/// Whether [a] and [b] fall in the same local wall-clock minute.
bool isSameMinute(DateTime a, DateTime b) {
  final aLocal = a.toLocal();
  final bLocal = b.toLocal();
  return aLocal.year == bLocal.year &&
      aLocal.month == bLocal.month &&
      aLocal.day == bLocal.day &&
      aLocal.hour == bLocal.hour &&
      aLocal.minute == bLocal.minute;
}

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

/// How many local calendar days [dateTime] is after [now]: 0 for today, 1
/// for tomorrow, negative for the past.
int calendarDaysFrom(DateTime now, DateTime dateTime) {
  // In UTC, where every day has 24 hours: local midnights are 23 apart when
  // the clocks go forward, which counted tomorrow as today.
  DateTime dayOf(DateTime time) {
    final local = time.toLocal();
    return DateTime.utc(local.year, local.month, local.day);
  }

  return dayOf(dateTime).difference(dayOf(now)).inDays;
}

/// Whether [a] and [b] fall on the same local calendar day.
bool isSameDay(DateTime a, DateTime b) => calendarDaysFrom(a, b) == 0;

/// Whether a list that names each day once names it over an entry at [time]:
/// over the first one, and wherever the entry [before] is on another day.
bool startsDay(DateTime time, {required DateTime? before}) =>
    before == null || !isSameDay(before, time);

/// The date with its weekday, e.g. 'Mon 28 Dec': how the app says which day
/// a trip is on, everywhere.
String formatDate(DateTime dateTime) {
  final local = dateTime.toLocal();
  return '${formatWeekday(local)} ${formatDayMonth(local)}';
}

/// The day or days from [start] to [end]: 'Mon 28 Dec', or, for a trip over
/// midnight, 'Mon 28 – Tue 29 Dec' and 'Thu 31 Dec – Fri 1 Jan'.
String formatDateRange(DateTime start, DateTime end) {
  if (isSameDay(start, end)) return formatDate(start);
  final from = start.toLocal();
  final to = end.toLocal();
  final first = from.month == to.month
      ? '${formatWeekday(from)} ${from.day}'
      : formatDate(from);
  return '$first – ${formatDate(to)}';
}

/// The date, and next to now also what the rider calls it: 'Today, Thu 24
/// Dec', 'Tomorrow, Fri 25 Dec', and just 'Mon 28 Dec' further off. For a
/// trip getting in at [end], both days when that is past midnight.
String formatRelativeDay(DateTime dateTime, {DateTime? end, DateTime? now}) {
  final date = formatDateRange(dateTime, end ?? dateTime);
  return switch (calendarDaysFrom(now ?? DateTime.now(), dateTime)) {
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
