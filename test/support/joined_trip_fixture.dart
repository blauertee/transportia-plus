import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/trip_stitch_service.dart';
import 'package:transportia/utils/trip_match.dart';

import 'fake_planner.dart';
import 'journey_fixtures.dart';

const berlin = FixturePlace('Berlin Hbf', 52.5251, 13.3694, stopId: 'b');
const leipzig = FixturePlace('Leipzig Hbf', 51.3455, 12.3812, stopId: 'l');
const nuernberg = FixturePlace('Nürnberg Hbf', 49.4456, 11.0825, stopId: 'n');
const muenchen = FixturePlace('München Hbf', 48.1402, 11.5583, stopId: 'm');

/// Berlin Hbf → Leipzig Hbf, 09:00 to 10:15 on [day].
Itinerary toLeipzig(DateTime day) => journey(
  departure: day.add(const Duration(hours: 9)),
  rides: const [
    FixtureRide(
      berlin,
      leipzig,
      tripId: 'ice500',
      length: Duration(minutes: 75),
    ),
  ],
);

/// Leipzig Hbf → München Hbf with a change at Nürnberg Hbf, three times on
/// [day]: at 10:30, 11:00 and 11:30.
List<Itinerary> toMuenchen(DateTime day) => [
  for (var i = 0; i < 3; i++)
    journey(
      departure: day.add(Duration(hours: 10, minutes: 30 * (i + 1))),
      rides: [
        FixtureRide(
          leipzig,
          nuernberg,
          tripId: 'ice60$i',
          length: const Duration(minutes: 110),
          changeAfter: const Duration(minutes: 12),
        ),
        FixtureRide(
          nuernberg,
          muenchen,
          tripId: 'ice70$i',
          length: const Duration(minutes: 65),
        ),
      ],
    ),
];

/// The trip to Leipzig with each of [toMuenchen] saved into it, as the app
/// joins them: Plan A goes on with the first, B and C leave it at Leipzig
/// with the second and third.
Future<List<SavedTrip>> joinedPlans(DateTime day) async {
  final start = savedJourney(toLeipzig(day));
  final onward = toMuenchen(day);
  final fetch = plannerOf([start.itinerary, ...onward]);
  Future<SavedTrip> join(Itinerary journey, SavedTrip plan) async {
    final candidate = savedJourney(journey);
    final joined = await TripStitchService.join(
      candidate,
      stitchWith(candidate, plan)!,
      fetch: fetch,
    );
    return joined.trip!;
  }

  final a = await join(onward[0], start);
  final b = await join(onward[1], a);
  final c = await join(onward[2], a);
  return [
    for (final (letter, plan) in [('A', a), ('B', b), ('C', c)])
      plan.asPlan(group: a.id, letter: letter),
  ];
}

/// [plans] with every part of Plan A named by the others too, as 1.0.6 and
/// before stored the plans branching off it.
List<SavedTrip> asBranchedIn106(List<SavedTrip> plans) => [
  plans.first,
  for (final plan in plans.skip(1))
    SavedTrip.fromJson({
      ...plan.toJson(),
      'parts': [...plans.first.parts, ...plan.parts],
    }),
];
