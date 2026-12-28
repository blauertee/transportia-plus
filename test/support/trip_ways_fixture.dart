import 'package:transportia/utils/place_clock.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';

import 'evening_plans_fixture.dart' show delayRide, leipzig;
import 'journey_fixtures.dart';

/// Trips from Alexanderplatz put together ride by ride, on invented trains,
/// for the ways their plans make together.

const dresden = FixturePlace(
  'Dresden Hbf',
  51.0403,
  13.7319,
  stopId: 'dresden',
);
const erfurt = FixturePlace('Erfurt Hbf', 50.9725, 11.0380, stopId: 'erfurt');

/// [hour]:[minute] on the day they travel, local time.
DateTime at(int hour, int minute) =>
    momentOf(DateTime(2030, 6), hour: hour, minute: minute, tz: null);

/// A ride by the clock: "s5", 8:00 to 8:08. [calls] are the stops between,
/// with when it calls there.
class Timed {
  const Timed(
    this.tripId,
    this.from,
    this.leaves,
    this.to,
    this.arrives, {
    this.calls = const {},
  });

  final String tripId;
  final FixturePlace from;
  final (int, int) leaves;
  final FixturePlace to;
  final (int, int) arrives;
  final Map<FixturePlace, (int, int)> calls;
}

DateTime _at((int, int) time) => at(time.$1, time.$2);

const s5 = Timed('s5', alexanderplatz, (8, 0), hauptbahnhof, (8, 8));
const re1 = Timed('re1', alexanderplatz, (8, 10), hauptbahnhof, (8, 20));
const s7 = Timed('s7', alexanderplatz, (8, 5), hauptbahnhof, (8, 13));
const ice597 = Timed('ice 597', hauptbahnhof, (8, 30), leipzig, (9, 45));
const ice91 = Timed('ice 91', hauptbahnhof, (8, 55), leipzig, (10, 5));
const re50 = Timed('re50', leipzig, (9, 55), dresden, (11, 35));
const ic2447 = Timed('ic 2447', leipzig, (10, 15), dresden, (11, 45));

/// [rides] with a walk of [walk] at each change, those named [cancelled] and
/// [late] as live data has them.
Itinerary timed(
  List<Timed> rides, {
  Set<String> cancelled = const {},
  Map<String, Duration> late = const {},
  Duration walk = const Duration(minutes: 3),
  FixturePlace? start,
  FixturePlace? end,
}) {
  final json = journeyJson(
    departure: _at(
      rides.first.leaves,
    ).subtract(start == null ? Duration.zero : const Duration(minutes: 5)),
    start: start,
    end: end,
    rides: [
      for (final (i, ride) in rides.indexed)
        FixtureRide(
          ride.from,
          ride.to,
          tripId: ride.tripId,
          length: _at(ride.arrives).difference(_at(ride.leaves)),
          changeAfter: i + 1 < rides.length
              ? _at(rides[i + 1].leaves).difference(_at(ride.arrives))
              : Duration.zero,
        ),
    ],
  );
  String time(DateTime t) => t.toUtc().toIso8601String();
  Map<String, dynamic>? before;
  for (final leg in (json['legs'] as List).cast<Map<String, dynamic>>()) {
    final tripId = leg['tripId'];
    if (tripId == null) {
      if (before == null) continue;
      // As the planner gives a walk: from when the ride gets in, for as long
      // as it takes, saying when that was.
      final arrives = DateTime.parse(before['endTime'] as String);
      if (leg['to']['name'] != 'END') {
        leg['duration'] = walk.inSeconds;
        leg['distance'] = walk.inMinutes * 70.0;
      }
      leg['startTime'] = time(arrives);
      leg['endTime'] = time(
        arrives.add(Duration(seconds: leg['duration'] as int)),
      );
      (leg['from'] as Map)['arrival'] = time(arrives);
      continue;
    }
    before = leg;
    leg['intermediateStops'] = [
      for (final MapEntry(key: stop, value: calls)
          in rides.firstWhere((ride) => ride.tripId == tripId).calls.entries)
        {
          ...stop.json(),
          for (final key in [
            'arrival',
            'scheduledArrival',
            'departure',
            'scheduledDeparture',
          ])
            key: time(_at(calls)),
        },
    ];
    if (cancelled.contains(tripId)) {
      leg['cancelled'] = true;
      leg['realTime'] = true;
    }
    if (late[tripId] case final by?) delayRide(leg, by);
  }
  json['startTime'] = (json['legs'] as List).first['startTime'];
  json['endTime'] = (json['legs'] as List).last['endTime'];
  return Itinerary.fromJson(json);
}

/// Berlin Hbf as two feeds have it: the S-Bahn's and the long-distance trains'.
const hbfOfSBahn = FixturePlace(
  'S+U Berlin Hauptbahnhof',
  52.5254,
  13.3692,
  stopId: 'de-VBB_de:11000:900003201',
);
const hbfOfTrains = FixturePlace(
  'S+U Berlin Hauptbahnhof',
  52.5250,
  13.3694,
  stopId: 'de-DELFI_de:11000:900003200',
);

/// From the ICE 597 at Leipzig Hbf on to Augustusplatz: by tram, or on foot to
/// [augustusplatz], which is no stop.
const _leipzigTram = FixturePlace(
  'Leipzig, Hauptbahnhof (Tram/Bus)',
  51.3436,
  12.3806,
  stopId: 'leipzig-tram',
);
const tram11 = Timed(
  '11',
  _leipzigTram,
  (9, 50),
  FixturePlace(
    'Leipzig, Augustusplatz',
    51.3387,
    12.3809,
    stopId: 'augustusplatz',
  ),
  (9, 53),
);
const augustusplatz = FixturePlace('Augustusplatz', 51.3387, 12.3809);

/// The way from [from] to [to] by [mode] alone, leaving at [leaves].
Itinerary underOwnSteam(
  FixturePlace from,
  FixturePlace to, {
  required DateTime leaves,
  required int minutes,
  String mode = 'WALK',
}) {
  final arrives = leaves.add(Duration(minutes: minutes));
  String time(DateTime t) => t.toUtc().toIso8601String();
  return Itinerary.fromJson({
    'duration': minutes * 60,
    'startTime': time(leaves),
    'endTime': time(arrives),
    'transfers': 0,
    'legs': [
      {
        'mode': mode,
        'startTime': time(leaves),
        'endTime': time(arrives),
        'duration': minutes * 60,
        'distance': minutes * 70.0,
        'from': from.json(as: from.stopId == null ? 'START' : null),
        'to': to.json(as: to.stopId == null ? 'END' : null),
      },
    ],
  });
}

/// [journeys] as the plans A, B, C… of one trip.
List<SavedTrip> plansOf(List<Itinerary> journeys) => [
  for (final (i, journey) in journeys.indexed)
    savedJourney(
      journey,
    ).asPlan(group: 'trip', letter: String.fromCharCode(65 + i)),
];

/// The rides of [journey] by name: "S5 ICE 597 RE50".
String ridesIn(Itinerary journey) => journey.legs
    .where((leg) => leg.isRide)
    .map((leg) => leg.displayName)
    .join(' ');
