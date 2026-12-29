import 'package:transportia/models/itinerary.dart';

/// When [longTrip] sets off: 08:00 in Berlin.
final DateTime longTripStart = DateTime.utc(2030, 6, 1, 6);

/// Invented rides between public stations, one after the other with at
/// least five minutes to change: the second an ICE of 75 minutes, the others of 6. Named
/// and timed alike whenever made; [train] is the ICE's name, [late] the minutes
/// the first ride gets in late, and [wait] those the ICE leaves later.
Itinerary longTrip(
  int rides, {
  String train = 'ICE 597',
  int late = 0,
  int wait = 0,
  List<int> walks = const [],
}) {
  const places = ['Alexanderplatz', 'Berlin Hbf', 'Leipzig Hbf'];
  String nameOf(int i) => i < places.length ? places[i] : 'Station $i';
  String at(int minutes) =>
      longTripStart.add(Duration(minutes: minutes)).toIso8601String();
  Map<String, dynamic> place(int i, {int? leaves, int? arrives}) => {
    'name': nameOf(i),
    'stopId': 'stop $i',
    'lat': 52.5 - i / 10,
    'lon': 13.4,
    'tz': 'Europe/Berlin',
    if (leaves != null) 'departure': at(leaves),
    if (arrives != null) 'arrival': at(arrives),
  };
  Map<String, dynamic> leg(int from, int to) => {
    'startTime': at(from),
    'endTime': at(to),
    'duration': (to - from) * 60,
  };

  final legs = <Map<String, dynamic>>[];
  var clock = 0;
  for (var i = 0; i < rides; i++) {
    final isTrain = i == 1 || rides == 1;
    final name = isTrain ? train : 'S$i';
    final into = clock + (isTrain ? 75 : 6);
    final arrives = into + (i == 0 ? late : 0);
    legs.add({
      ...leg(clock, arrives),
      'scheduledStartTime': at(clock),
      'scheduledEndTime': at(into),
      'mode': isTrain ? 'HIGHSPEED_RAIL' : 'SUBURBAN',
      'realTime': true,
      'tripId': '$name at $clock',
      'displayName': name,
      'from': place(i, leaves: clock),
      'to': place(i + 1, arrives: arrives),
    });
    clock = into + 5;
    if (i + 1 == rides) continue;
    final onFoot = i < walks.length ? walks[i] : 2;
    clock = into + onFoot + 3 + (i == 0 ? wait : 0);
    legs.add({
      ...leg(arrives, arrives + onFoot),
      'mode': 'WALK',
      'distance': 80.0 * onFoot,
      'from': place(i + 1),
      'to': place(i + 1),
    });
  }
  final end = legs.last['endTime'] as String;
  return Itinerary.fromJson({
    'startTime': at(0),
    'endTime': end,
    'duration': DateTime.parse(end).difference(longTripStart).inSeconds,
    'transfers': rides - 1,
    'legs': legs,
  });
}
