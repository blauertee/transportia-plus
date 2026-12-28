import 'package:transportia/models/itinerary.dart';

import 'journey_fixtures.dart';

/// Berlin → Leipzig by an S-Bahn, an ICE and a tram, and the journeys that
/// meet it. The tram stop at the station is another stop than the station,
/// and Augustusplatz is near enough to both to count as the same place.
const leipzigHbf = FixturePlace(
  'Leipzig Hbf',
  51.3455,
  12.3812,
  stopId: 'lhbf',
);
const leipzigTram = FixturePlace(
  'Leipzig, Hauptbahnhof (Tram/Bus)',
  51.3444,
  12.3806,
  stopId: 'ltram',
);
const augustusplatz = FixturePlace(
  'Leipzig, Augustusplatz',
  51.3389,
  12.3810,
  stopId: 'augustus',
);

const _ice = Duration(minutes: 72);
const _tram = Duration(minutes: 3);

DateTime _at(DateTime day, int hour, int minute) =>
    day.add(Duration(hours: hour, minutes: minute));

/// Plan A: Alexanderplatz 09:18 → S5 → ICE 597 (09:32) → tram 11 (10:47) →
/// Augustusplatz 10:50.
Itinerary planToAugustusplatz(DateTime day) => journey(
  departure: _at(day, 9, 18),
  rides: const [
    FixtureRide(
      alexanderplatz,
      hauptbahnhof,
      tripId: 's5',
      length: Duration(minutes: 7),
      changeAfter: Duration(minutes: 7),
    ),
    FixtureRide(
      hauptbahnhof,
      leipzigHbf,
      tripId: 'ice597',
      length: _ice,
      changeAfter: Duration(minutes: 3),
    ),
    FixtureRide(leipzigTram, augustusplatz, tripId: 'tram11', length: _tram),
  ],
);

/// Berlin Hbf → Leipzig Hbf by an ICE leaving at [hour]:[minute], then on
/// foot to Augustusplatz.
Itinerary iceToAugustusplatz(
  DateTime day,
  int hour,
  int minute, {
  Duration length = _ice,
}) => journey(
  departure: _at(day, hour, minute),
  rides: [
    FixtureRide(hauptbahnhof, leipzigHbf, tripId: 'ice505', length: length),
  ],
  end: augustusplatz,
);

/// The same train, only to Leipzig Hbf.
Itinerary iceToLeipzigHbf(DateTime day, int hour, int minute) => journey(
  departure: _at(day, hour, minute),
  rides: const [
    FixtureRide(hauptbahnhof, leipzigHbf, tripId: 'ice505', length: _ice),
  ],
);
