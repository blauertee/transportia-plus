import 'dart:convert';
import 'dart:io';

import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/walk_times.dart';

import 'evening_plans_fixture.dart' show delayRide;

/// Real answers of Transitous with one train under two trip ids: the
/// `two_timetables` files in `test/fixtures/transitous/`.

Map<String, dynamic> _read(String name) =>
    jsonDecode(File('test/fixtures/transitous/$name').readAsStringSync())
        as Map<String, dynamic>;

List<Map<String, dynamic>> _journeys(String name) =>
    (_read(name)['itineraries'] as List).cast();

/// Alexanderplatz → Augustusplatz on 4 January 2027 as one search answers it:
/// the S3 to Berlin Hbf, ICE 91 at 09:56 and on from Leipzig Hbf at 11:12. The
/// German timetable's ICE 91 and a walk, then the Austrian one's and tram 4 at
/// 11:19. Each ICE is as late as given, by live data of its own; the Austrian
/// one may be [cancelled].
({Itinerary german, Itinerary austrian}) oneSearch({
  Duration germanLate = Duration.zero,
  Duration austrianLate = Duration.zero,
  bool cancelled = false,
}) {
  final [german, austrian] = _journeys('plan_two_timetables.json');
  return (
    german: _asRun(german, late: germanLate),
    austrian: _asRun(
      austrian,
      late: austrianLate,
      cancelled: cancelled ? 'ICE 91' : null,
    ),
  );
}

/// Potsdamer Platz → Augustusplatz: bus M41 to Berlin Hbf, ICE 91 as the German
/// timetable has it, a walk.
Itinerary busToGerman({Duration late = Duration.zero}) =>
    _asRun(_journeys('plan_two_timetables_apart.json')[0], late: late);

/// FEX to Südkreuz, ICE 91 as the Austrian timetable has it, tram 4.
Itinerary fexToAustrian({Duration late = Duration.zero, String? cancelled}) =>
    _asRun(
      _journeys('plan_two_timetables_apart.json')[1],
      late: late,
      cancelled: cancelled,
    );

/// [json] with ICE 91 [late] at every stop by live data and the walk after it
/// moved along, and the ride called [cancelled] so.
Itinerary _asRun(
  Map<String, dynamic> json, {
  required Duration late,
  String? cancelled,
}) {
  for (final leg in (json['legs'] as List).cast<Map<String, dynamic>>()) {
    if (leg['displayName'] == cancelled && cancelled != null) {
      leg['cancelled'] = true;
      leg['realTime'] = true;
    }
    if (late == Duration.zero || leg['displayName'] != 'ICE 91') continue;
    delayRide(leg, late);
    for (final stop in (leg['intermediateStops'] as List).cast<Map>()) {
      for (final event in ['arrival', 'departure']) {
        stop[event] = DateTime.parse(
          stop[event] as String,
        ).add(late).toIso8601String();
      }
    }
  }
  return withWalksAfterRides(Itinerary.fromJson(json));
}

/// The whole run of a trip of `trips_two_timetables.json`: "rjx66_at".
Leg wholeRun(String name) => Itinerary.fromJson(
  _read('trips_two_timetables.json')[name] as Map<String, dynamic>,
).legs.single;

/// [run] from its first stop named like [from] to that like [to].
Leg stretchOf(Leg run, String from, String to) {
  TransitPlace named(String name) => [
    run.from,
    ...run.intermediateStops,
    run.to,
  ].firstWhere((stop) => stop.name.contains(name));
  return run.sliceBetween(named(from), named(to));
}

/// A journey of [rides] alone, for what only looks at the trains.
Itinerary onlyRides(List<Leg> rides) => Itinerary(
  duration: rides.last.endTime.difference(rides.first.startTime).inSeconds,
  startTime: rides.first.startTime,
  endTime: rides.last.endTime,
  transfers: rides.length - 1,
  legs: rides,
);

/// A journey of [rides], real or [feeder]s, as the planner would send it.
Itinerary sentAs(List<Leg> rides) => Itinerary.fromJson({
  'duration': rides.last.endTime.difference(rides.first.startTime).inSeconds,
  'startTime': rides.first.startTime.toUtc().toIso8601String(),
  'endTime': rides.last.endTime.toUtc().toIso8601String(),
  'transfers': rides.length - 1,
  'legs': [for (final ride in rides) ride.sourceJson],
});

/// A bus called [name] between two places on the day of RJX 66, leaving at
/// [leaves] in UTC and taking ten minutes.
Leg feeder(String name, TransitPlace from, TransitPlace to, (int, int) leaves) {
  final start = DateTime.utc(2026, 12, 30, leaves.$1, leaves.$2);
  String at(int minutes) =>
      start.add(Duration(minutes: minutes)).toIso8601String();
  Map<String, dynamic> stop(TransitPlace place, String event, int minutes) => {
    'name': place.name,
    'lat': place.lat,
    'lon': place.lon,
    'stopId': place.stopId ?? place.name,
    event: at(minutes),
    'scheduled${event[0].toUpperCase()}${event.substring(1)}': at(minutes),
  };
  return Leg.fromJson({
    'mode': 'BUS',
    'tripId': name,
    'displayName': name,
    'duration': 600,
    'startTime': at(0),
    'endTime': at(10),
    'scheduledStartTime': at(0),
    'scheduledEndTime': at(10),
    'from': stop(from, 'departure', 0),
    'to': stop(to, 'arrival', 10),
  });
}

/// The two minutes from where [off] gets in to where [on] leaves, as the planner
/// sends a walk.
Leg walkOver(Leg off, Leg on) {
  String written(DateTime at) => at.toUtc().toIso8601String();
  final done = off.endTime.add(const Duration(minutes: 2));
  Map<String, dynamic> spot(TransitPlace place, DateTime arrival) => {
    'name': place.name,
    'lat': place.lat,
    'lon': place.lon,
    'stopId': place.stopId ?? place.name,
    'arrival': written(arrival),
  };
  return Leg.fromJson({
    'mode': 'WALK',
    'duration': 120,
    'distance': 140,
    'startTime': written(off.endTime),
    'endTime': written(done),
    'from': spot(off.to, off.endTime),
    'to': spot(on.from, done),
  });
}
