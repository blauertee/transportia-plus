/// The time a dump of logcat covers, read from its first and last lines.
///
/// logcat's buffer is small and shared by the whole device, so old lines
/// drop out, sometimes within minutes. Saying which minutes the copied logs
/// cover keeps anyone from expecting yesterday's problem in them.
class LogSpan {
  const LogSpan(this.oldest, this.newest);

  final DateTime oldest;
  final DateTime newest;

  /// `threadtime` format: `12-06 14:02:33.123  1234  1250 I tag: message`.
  static final RegExp _stamp = RegExp(
    r'^(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d{3})',
  );

  /// logcat leaves the year out. A stamp more than this far ahead of [now]
  /// can only be from last year, around new year's eve.
  static const Duration _clockSkew = Duration(days: 1);

  /// The span of the stamped lines in [lines], or null if none is stamped.
  static LogSpan? of(Iterable<String> lines, {required DateTime now}) {
    DateTime? oldest;
    DateTime? newest;
    for (final line in lines) {
      final time = _timeOf(line, now);
      if (time == null) continue;
      if (oldest == null || time.isBefore(oldest)) oldest = time;
      if (newest == null || time.isAfter(newest)) newest = time;
    }
    if (oldest == null || newest == null) return null;
    return LogSpan(oldest, newest);
  }

  static DateTime? _timeOf(String line, DateTime now) {
    final match = _stamp.firstMatch(line);
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 6; i++) int.parse(match.group(i)!)];
    DateTime at(int year) => DateTime(
      year,
      parts[0],
      parts[1],
      parts[2],
      parts[3],
      parts[4],
      parts[5],
    );
    final thisYear = at(now.year);
    return thisYear.isAfter(now.add(_clockSkew)) ? at(now.year - 1) : thisYear;
  }

  /// "Logs from 14:02 to 14:37 today", naming each end's day relative to
  /// [now] where it can.
  String describe({required DateTime now}) {
    final from = '${_clock(oldest)} ${_day(oldest, now)}';
    final to = '${_clock(newest)} ${_day(newest, now)}';
    if (_day(oldest, now) == _day(newest, now)) {
      return 'Logs from ${_clock(oldest)} to $to';
    }
    return 'Logs from $from to $to';
  }

  static const List<String> _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _day(DateTime time, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(time.year, time.month, time.day);
    if (day == today) return 'today';
    if (day == DateTime(today.year, today.month, today.day - 1)) {
      return 'yesterday';
    }
    return 'on ${time.day} ${_months[time.month - 1]}';
  }

  static String _clock(DateTime time) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}';
  }
}
