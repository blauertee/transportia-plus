import 'package:transportia/utils/place_clock.dart';
import 'package:transportia/models/itinerary.dart';

import 'journey_fixtures.dart';

/// Leipzig's main station, where [eveningPlanA] and its other plans end.
const leipzig = FixturePlace(
  'Leipzig Hbf',
  51.3455,
  12.3821,
  stopId: 'leipzig',
);
const _halle = FixturePlace(
  'Halle (Saale) Hbf',
  51.4775,
  11.9871,
  stopId: 'halle',
);

/// [hour]:[minute] on the evening the plans below travel; past midnight from
/// 24 on. Local time, so the times the app writes are the ones given here.
DateTime evening(int hour, int minute) =>
    momentOf(DateTime(2030, 6), hour: hour, minute: minute, tz: null);

/// Alexanderplatz 23:10 → Leipzig Hbf 00:50: RE1, ICE 373 (cancelled),
/// IC 2235. With [late], its RE1 is reported to leave and get in that much
/// later than planned.
Itinerary eveningPlanA({Duration late = Duration.zero}) {
  final json = journeyJson(
    departure: evening(23, 10),
    rides: const [
      FixtureRide(
        alexanderplatz,
        hauptbahnhof,
        tripId: 're1',
        length: Duration(minutes: 6),
        changeAfter: Duration(minutes: 10),
      ),
      FixtureRide(
        hauptbahnhof,
        _halle,
        tripId: 'ice 373',
        length: Duration(minutes: 57),
        changeAfter: Duration(minutes: 8),
      ),
      FixtureRide(
        _halle,
        leipzig,
        tripId: 'ic 2235',
        length: Duration(minutes: 19),
      ),
    ],
  );
  final legs = json['legs'] as List;
  legs[2]['cancelled'] = true;
  legs[2]['realTime'] = true;
  if (late > Duration.zero) {
    delayRide(legs[0] as Map<String, dynamic>, late);
    json['startTime'] = legs[0]['startTime'];
  }
  return Itinerary.fromJson(json);
}

/// Alexanderplatz 22:55 → Leipzig Hbf 00:22, before [eveningPlanA] leaves
/// and never at a station with it: S7, ICE 507. From [start], it walks five
/// minutes to its S7; from [station], the S7 leaves there instead.
Itinerary eveningPlanC({
  FixturePlace? start,
  FixturePlace station = alexanderplatz,
  bool cancelled = false,
}) {
  final json = journeyJson(
    departure: evening(22, start == null ? 55 : 50),
    start: start,
    rides: [
      FixtureRide(
        station,
        hauptbahnhof,
        tripId: 's7',
        length: const Duration(minutes: 6),
      ),
      const FixtureRide(
        hauptbahnhof,
        leipzig,
        tripId: 'ice 507',
        length: Duration(minutes: 75),
      ),
    ],
  );
  if (cancelled) {
    final ice = (json['legs'] as List).last as Map<String, dynamic>;
    ice['cancelled'] = true;
    ice['realTime'] = true;
  }
  return Itinerary.fromJson(json);
}

/// Alexanderplatz 23:53 → Leipzig Hbf 01:17, after [eveningPlanA] leaves:
/// S5, ICE 599.
Itinerary eveningPlanE() => journey(
  departure: evening(23, 53),
  rides: const [
    FixtureRide(
      alexanderplatz,
      hauptbahnhof,
      tripId: 's5',
      length: Duration(minutes: 6),
    ),
    FixtureRide(
      hauptbahnhof,
      leipzig,
      tripId: 'ice 599',
      length: Duration(minutes: 72),
    ),
  ],
);

/// Reports [ride]'s JSON [late] at both ends, as the live feed would.
void delayRide(Map<String, dynamic> ride, Duration late) {
  String later(Object? at) =>
      DateTime.parse(at! as String).add(late).toIso8601String();
  ride['realTime'] = true;
  ride['startTime'] = later(ride['startTime']);
  ride['endTime'] = later(ride['endTime']);
  final from = ride['from'] as Map<String, dynamic>;
  final to = ride['to'] as Map<String, dynamic>;
  from['departure'] = later(from['departure']);
  to['arrival'] = later(to['arrival']);
}
