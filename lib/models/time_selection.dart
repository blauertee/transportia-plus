import '../utils/place_clock.dart';
import '../utils/time_utils.dart';

class TimeSelection {
  /// The moment itself, which no change of zone moves. A time picked is in UTC,
  /// which is stored with the zone it is in; the phone's own would not be.
  final DateTime dateTime;
  final bool isArriveBy;
  final bool _isDefaultNow;

  const TimeSelection({
    required this.dateTime,
    required this.isArriveBy,
    bool isDefaultNow = false,
  }) : _isDefaultNow = isDefaultNow;

  factory TimeSelection.now() {
    return TimeSelection(
      dateTime: DateTime.now(),
      isArriveBy: false,
      isDefaultNow: true,
    );
  }

  bool get isNow => _isDefaultNow;

  /// 'Now', 'Today 14:05', 'Tomorrow 8:15 GMT', 'Sat 3 Oct 9:00'. [tz] is
  /// where the time counts: see [RoutingParams.timeTz].
  String toDisplayString({required String? tz, DateTime? now}) {
    if (isNow) return 'Now';

    final day = calendarDaysFrom(now ?? DateTime.now(), dateTime, tz: tz);
    final dateStr = switch (day) {
      0 => 'Today',
      1 => 'Tomorrow',
      _ => formatDate(dateTime, tz: tz),
    };

    final clock = clockAt(dateTime, tz: tz);
    final timeStr = '${clock.hour}:${clock.minute.toString().padLeft(2, '0')}';
    return [dateStr, timeStr, ?zoneSign(dateTime, tz: tz)].join(' ');
  }

  /// This selection for a place in [to] rather than in [from]: the clock there
  /// shows what the rider picked, whichever place they picked it for first.
  TimeSelection movedTo({required String? from, required String? to}) {
    if (isNow || from == to) return this;
    final clock = clockAt(dateTime, tz: from);
    return copyWith(
      dateTime: momentOf(clock, hour: clock.hour, minute: clock.minute, tz: to),
    );
  }

  /// The search card's line under the origin: what the rider will do, and
  /// when. Today goes without saying, so only another day is named. [tz] as
  /// for [toDisplayString].
  String toSearchLabel({required String? tz, DateTime? now}) {
    if (isNow) return 'Leave now';
    final when = toDisplayString(tz: tz, now: now);
    final time = when.startsWith(_todayPrefix)
        ? when.substring(_todayPrefix.length)
        : when;
    return '${isArriveBy ? 'Arrive' : 'Leave'} $time';
  }

  static const String _todayPrefix = 'Today ';

  Map<String, dynamic> toJson() => {
    'dateTime': dateTime.toIso8601String(),
    'isArriveBy': isArriveBy,
    'isDefaultNow': _isDefaultNow,
  };

  factory TimeSelection.fromJson(Map<String, dynamic> json) {
    return TimeSelection(
      dateTime: DateTime.parse(json['dateTime'] as String),
      isArriveBy: json['isArriveBy'] as bool? ?? false,
      isDefaultNow: json['isDefaultNow'] as bool? ?? false,
    );
  }

  TimeSelection copyWith({
    DateTime? dateTime,
    bool? isArriveBy,
    bool? isDefaultNow,
  }) {
    return TimeSelection(
      dateTime: dateTime ?? this.dateTime,
      isArriveBy: isArriveBy ?? this.isArriveBy,
      isDefaultNow: isDefaultNow ?? _isDefaultNow,
    );
  }
}
