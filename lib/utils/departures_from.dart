import 'time_utils.dart';

/// When a stop's departures are asked from: the journey's own time there while
/// it is still ahead, else null, for now. What left before now is of no use to
/// anyone, and for a day past the timetable the server answers with one of its
/// choosing.
DateTime? departuresFrom(DateTime journeyTime, {required DateTime now}) =>
    journeyTime.isAfter(now) ? journeyTime : null;

/// Heads departures asked for from [from], null for now: 'Departures from
/// now', 'Departures from 17:20', and on another day than today 'Departures
/// from Sun 27 Dec 09:27'. By the clock at the stop, in [tz].
String departuresFromText(
  DateTime? from, {
  required DateTime now,
  required String? tz,
}) {
  if (from == null) return 'Departures from now';
  final time = formatTime(from, tz: tz);
  if (isSameDay(from, now, tz: tz)) return 'Departures from $time';
  return 'Departures from ${formatDate(from, tz: tz)} $time';
}
