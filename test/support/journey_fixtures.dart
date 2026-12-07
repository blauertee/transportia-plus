import 'dart:convert';

import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';

/// A place on the fixtures' map: a station with a stop id, or a plain
/// coordinate (a stop id of null), which the planner names START or END.
class FixturePlace {
  const FixturePlace(this.name, this.lat, this.lon, {this.stopId});

  final String name;
  final double lat;
  final double lon;
  final String? stopId;

  /// A spot [metres] north of this one, as a coordinate.
  FixturePlace north(double metres, String name) =>
      FixturePlace(name, lat + metres / 111320, lon);

  Map<String, dynamic> json({String? as}) => {
    'name': as ?? name,
    'lat': lat,
    'lon': lon,
    'stopId': ?stopId,
  };
}

/// Public landmarks, a few kilometres apart.
const hauptbahnhof = FixturePlace(
  'Berlin Hauptbahnhof',
  52.5251,
  13.3694,
  stopId: 'hbf',
);
const alexanderplatz = FixturePlace(
  'Alexanderplatz',
  52.5219,
  13.4132,
  stopId: 'alex',
);
const ostkreuz = FixturePlace('Ostkreuz', 52.5030, 13.4690, stopId: 'ostkreuz');
const potsdam = FixturePlace(
  'Potsdam Hauptbahnhof',
  52.3915,
  13.0670,
  stopId: 'potsdam',
);
const zoo = FixturePlace(
  'Zoologischer Garten',
  52.5069,
  13.3325,
  stopId: 'zoo',
);

/// One ride of a fixture journey.
class FixtureRide {
  const FixtureRide(
    this.from,
    this.to, {
    required this.tripId,
    this.length = const Duration(minutes: 20),
    this.changeAfter = const Duration(minutes: 6),
  });

  final FixturePlace from;
  final FixturePlace to;
  final String tripId;
  final Duration length;

  /// The walk to the next ride, when there is one.
  final Duration changeAfter;
}

/// Planner JSON for a journey leaving [departure]: a walk from [start] when
/// it is a coordinate rather than the first ride's station, [rides] with a
/// walk between each, and a walk to [end] when it is a coordinate.
Map<String, dynamic> journeyJson({
  required DateTime departure,
  required List<FixtureRide> rides,
  FixturePlace? start,
  FixturePlace? end,
  Duration walk = const Duration(minutes: 5),
}) {
  var at = departure;
  String time(DateTime t) => t.toUtc().toIso8601String();
  Map<String, dynamic> street(FixturePlace a, FixturePlace b, Duration d) {
    final leg = {
      'mode': 'WALK',
      'startTime': time(at),
      'endTime': time(at.add(d)),
      'duration': d.inSeconds,
      'distance': 300.0,
      'from': a.json(as: a.stopId == null ? 'START' : null),
      'to': b.json(as: b.stopId == null ? 'END' : null),
    };
    at = at.add(d);
    return leg;
  }

  final legs = <Map<String, dynamic>>[
    if (start != null) street(start, rides.first.from, walk),
  ];
  for (final (i, ride) in rides.indexed) {
    final leaves = at;
    final arrives = at.add(ride.length);
    legs.add({
      'mode': 'REGIONAL_RAIL',
      'startTime': time(leaves),
      'endTime': time(arrives),
      'scheduledStartTime': time(leaves),
      'scheduledEndTime': time(arrives),
      'duration': ride.length.inSeconds,
      'tripId': ride.tripId,
      'routeShortName': ride.tripId.toUpperCase(),
      'displayName': ride.tripId.toUpperCase(),
      'headsign': ride.to.name,
      'realTime': false,
      'scheduled': true,
      'from': {
        ...ride.from.json(),
        'departure': time(leaves),
        'scheduledDeparture': time(leaves),
      },
      'to': {
        ...ride.to.json(),
        'arrival': time(arrives),
        'scheduledArrival': time(arrives),
      },
    });
    at = arrives;
    if (i + 1 < rides.length) {
      legs.add(street(ride.to, rides[i + 1].from, ride.changeAfter));
    }
  }
  if (end != null) legs.add(street(rides.last.to, end, walk));
  final first = DateTime.parse(legs.first['startTime'] as String);
  return jsonDecode(
        jsonEncode({
          'duration': at.difference(first).inSeconds,
          'startTime': legs.first['startTime'],
          'endTime': legs.last['endTime'],
          'transfers': rides.length - 1,
          'legs': legs,
        }),
      )
      as Map<String, dynamic>;
}

Itinerary journey({
  required DateTime departure,
  required List<FixtureRide> rides,
  FixturePlace? start,
  FixturePlace? end,
}) => Itinerary.fromJson(
  journeyJson(departure: departure, rides: rides, start: start, end: end),
);

/// [itinerary] saved, from and to where it starts and ends.
SavedTrip savedJourney(Itinerary itinerary, {DateTime? savedAt}) =>
    SavedTrip.fromItinerary(
      itinerary: itinerary,
      savedAt: savedAt ?? DateTime.utc(2030),
    );
