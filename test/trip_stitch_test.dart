import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/services/trip_stitch_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/trip_match.dart';

import 'support/fake_planner.dart';
import 'support/journey_fixtures.dart';
import 'support/leipzig_trip_fixture.dart';

final _nine = DateTime.utc(2030, 6, 1, 9);

/// Hauptbahnhof → Alexanderplatz, 09:00–09:20, on the station.
SavedTrip _toAlex({DateTime? at, FixturePlace? end}) => savedJourney(
  journey(
    departure: at ?? _nine,
    rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
    end: end,
  ),
);

/// Alexanderplatz → Potsdam, leaving [at], 30 minutes.
SavedTrip _alexToPotsdam(DateTime at, {FixturePlace? start}) => savedJourney(
  journey(
    departure: at,
    rides: const [
      FixtureRide(
        alexanderplatz,
        potsdam,
        tripId: 's7',
        length: Duration(minutes: 30),
      ),
    ],
    start: start,
  ),
);

List<String> _rides(Itinerary it) => [
  for (final leg in it.legs)
    if (leg.isRide) leg.tripId!,
];

TripGroup _group(List<SavedTrip> plans) => TripGroup.fromTrips([
  for (final (i, plan) in plans.indexed)
    plan.asPlan(
      group: plans.first.id,
      letter: plans.length == 1 ? null : String.fromCharCode(65 + i),
    ),
]).single;

void main() {
  group('stitchWith', () {
    test('a journey on from where the trip ends, after it gets in', () {
      final plan = _toAlex();
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));

      final stitch = stitchWith(on, plan);

      expect(stitch?.fit, PlanFit.after);
      expect(stitch?.gap, const Duration(minutes: 40));
      expect(stitch?.extendsPlan, isTrue);
      expect(stitch?.end, TripEnd.destination);
    });

    test('a journey to where the trip starts, before it leaves', () {
      final plan = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
      final before = _toAlex();

      final stitch = stitchWith(before, plan);

      expect(stitch?.fit, PlanFit.before);
      expect(stitch?.end, TripEnd.start);
    });

    test('a change too short to make does not fit', () {
      final plan = _toAlex();
      // Leaves Alexanderplatz the minute the trip gets there.
      final on = _alexToPotsdam(_nine.add(const Duration(minutes: 21)));

      expect(stitchWith(on, plan), isNull);
    });

    test('exactly the change margin fits', () {
      final plan = _toAlex();
      final on = _alexToPotsdam(
        _nine.add(const Duration(minutes: 20)).add(kChangeMargin),
      );

      expect(stitchWith(on, plan)?.fit, PlanFit.after);
    });

    test('later than the window is a trip of its own', () {
      final plan = _toAlex();
      final on = _alexToPotsdam(
        _nine.add(const Duration(minutes: 21)).add(kContinueWindow),
      );

      expect(stitchWith(on, plan), isNull);
    });

    test('a journey from somewhere else does not fit', () {
      final plan = _toAlex();
      final elsewhere = savedJourney(
        journey(
          departure: _nine.add(const Duration(hours: 1)),
          rides: const [FixtureRide(zoo, potsdam, tripId: 'x')],
        ),
      );

      expect(stitchWith(elsewhere, plan), isNull);
    });

    test('a trip ending at a place of its own is not gone on from, yet', () {
      // Two walks in a row (to the café and on from it) are no journey
      // MOTIS takes until Transitous updates (awaiting-transitous-update).
      final cafe = alexanderplatz.north(600, 'Café');
      final plan = _toAlex(end: cafe);
      final on = _alexToPotsdam(
        _nine.add(const Duration(hours: 1)),
        start: cafe,
      );

      expect(stitchWith(on, plan), isNull);
    });

    test('a trip starting at a place of its own is not got to, yet', () {
      final cafe = alexanderplatz.north(600, 'Café');
      final before = _toAlex(end: cafe);
      final plan = _alexToPotsdam(
        _nine.add(const Duration(hours: 1)),
        start: cafe,
      );

      expect(stitchWith(before, plan), isNull);
    });

    test('the way back is not the trip going on, unless asked for', () {
      final plan = _toAlex();
      final back = savedJourney(
        journey(
          departure: _nine.add(const Duration(hours: 2)),
          rides: const [FixtureRide(alexanderplatz, hauptbahnhof, tripId: 'b')],
        ),
      );

      expect(stitchWith(back, plan), isNull);
      expect(stitchWith(back, plan, allowReturn: true)?.fit, PlanFit.after);
    });

    test('leaving a change while the plan is under way branches off', () {
      // Hauptbahnhof → Alexanderplatz → Ostkreuz, changing at Alexanderplatz.
      final plan = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      // On from Alexanderplatz before the plan gets to Ostkreuz.
      final on = _alexToPotsdam(_nine.add(const Duration(minutes: 25)));

      final stitch = stitchWith(on, plan);

      expect(stitch?.fit, PlanFit.branchesOff);
      expect(stitch?.ride?.tripId, 's1');
      expect(stitch?.extendsPlan, isFalse);
    });

    test('getting to a change after the plan has left joins in', () {
      final plan = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(zoo, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      // Hauptbahnhof → Alexanderplatz 09:01–09:21, in time for the U5 at
      // 09:26.
      final before = _toAlex(at: _nine.add(const Duration(minutes: 1)));

      final stitch = stitchWith(before, plan);

      expect(stitch?.fit, PlanFit.joinsIn);
      expect(stitch?.ride?.tripId, 'u5');
    });

    group('at a change, the two not under way at the same time', () {
      // Zoo 09:00 → Alexanderplatz 09:20, on at 09:26, in at 09:46.
      final plan = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(zoo, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      final ride = _nine.add(const Duration(minutes: 26));

      SavedTrip inAt(DateTime time) =>
          _toAlex(at: time.subtract(const Duration(minutes: 20)));

      test('getting there before the plan has left joins in', () {
        final early = inAt(_nine.subtract(const Duration(minutes: 10)));

        final stitch = stitchWith(early, plan);

        expect(stitch?.fit, PlanFit.joinsIn);
        expect(stitch?.gap, const Duration(minutes: 36));
      });

      test('up to three hours before the train, longer only for a journey '
          'looked for as part of the trip', () {
        final latest = inAt(ride.subtract(kSameJourneyWindow));
        final earlier = inAt(
          ride.subtract(kSameJourneyWindow + const Duration(minutes: 1)),
        );

        expect(stitchWith(latest, plan)?.fit, PlanFit.joinsIn);
        expect(stitchWith(earlier, plan), isNull);
        expect(
          stitchWith(earlier, plan, apart: kContinueWindow)?.fit,
          PlanFit.joinsIn,
        );
      });

      test('leaving there after the plan got in branches off', () {
        final next = _alexToPotsdam(_nine.add(const Duration(minutes: 50)));

        final stitch = stitchWith(next, plan);

        expect(stitch?.fit, PlanFit.branchesOff);
        expect(stitch?.ride?.tripId, 's1');
        expect(
          stitchWith(_alexToPotsdam(_nine.add(const Duration(hours: 4))), plan),
          isNull,
        );
      });
    });

    test('a cancelled train is none to go on with', () {
      final json = journeyJson(
        departure: _nine,
        rides: const [
          FixtureRide(zoo, alexanderplatz, tripId: 's1'),
          FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
        ],
      );
      (json['legs'] as List<dynamic>).last['cancelled'] = true;
      final plan = savedJourney(Itinerary.fromJson(json));

      expect(
        stitchWith(_toAlex(at: _nine.add(const Duration(minutes: 1))), plan),
        isNull,
      );
    });
  });

  group('a trip with a plan that only gets to a change', () {
    SavedTrip plan(String first, String second, {int leaves = 0}) =>
        savedJourney(
          journey(
            departure: _nine.add(Duration(minutes: leaves)),
            rides: [
              FixtureRide(zoo, alexanderplatz, tripId: first),
              FixtureRide(alexanderplatz, ostkreuz, tripId: second),
            ],
          ),
        );
    SavedTrip toAlex(String tripId) => savedJourney(
      journey(
        departure: _nine.add(const Duration(minutes: 1)),
        rides: [FixtureRide(zoo, alexanderplatz, tripId: tripId)],
      ),
    );

    test('another way to that change is no way to where the trip goes', () {
      final trip = _group([plan('s1', 'u5'), toAlex('bus')]);
      final another = toAlex('tram');

      expect(isAnotherWay(another, trip.plans.last), isTrue);
      expect(isAnotherWayTo(another, trip), isFalse);
      expect(goesAllTheWay(another, trip), isFalse);
      expect(goesAllTheWay(plan('s3', 'u5', leaves: 1), trip), isTrue);
    });

    test('a train two plans take is one to go on with, another train is '
        'one more', () {
      final trip = _group([
        plan('s1', 'u5'),
        plan('s2', 'u5'),
        plan('s3', 'u8', leaves: 10),
        toAlex('bus'),
      ]);

      final trains = trainsAtChange(stitchesInto(toAlex('tram'), trip));

      expect(trains.map((s) => s.plan.letter), ['A', 'C']);
      expect(trainsAtChange(const []), isEmpty);
    });
  });

  group('a change near an end of the trip', () {
    final day = DateTime.utc(2030, 6, 1);
    final plan = savedJourney(planToAugustusplatz(day));

    test('a journey that gets to the destination does not join in just '
        'before it', () {
      final whole = savedJourney(iceToAugustusplatz(day, 8, 29));

      expect(stitchWith(whole, plan), isNull);
    });

    test('one that only gets to the change does', () {
      final stitch = stitchWith(
        savedJourney(iceToLeipzigHbf(day, 8, 29)),
        plan,
      );

      expect(stitch?.fit, PlanFit.joinsIn);
      expect(stitch?.ride?.tripId, 'tram11');
    });

    // The mirror: a bus of a few hundred metres to the station, then on.
    final stop = FixturePlace(
      'Alexanderplatz (Bus)',
      alexanderplatz.lat + 600 / 111320,
      alexanderplatz.lon,
      stopId: 'alex-bus',
    );
    final withBus = savedJourney(
      journey(
        departure: _nine,
        rides: [
          FixtureRide(
            stop,
            alexanderplatz,
            tripId: 'bus100',
            length: const Duration(minutes: 3),
          ),
          const FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
        ],
      ),
    );
    SavedTrip toPotsdamFrom(FixturePlace start) => savedJourney(
      journey(
        departure: _nine.add(const Duration(minutes: 10)),
        rides: [FixtureRide(start, potsdam, tripId: 're1')],
      ),
    );

    test('a journey from the start does not branch off just after it', () {
      expect(stitchWith(toPotsdamFrom(stop), withBus), isNull);
    });

    test('one from the change does', () {
      final stitch = stitchWith(toPotsdamFrom(alexanderplatz), withBus);

      expect(stitch?.fit, PlanFit.branchesOff);
      expect(stitch?.ride?.tripId, 'bus100');
    });

    test('the last stretch by another tram still takes the trip up to it', () {
      final tram = savedJourney(
        journey(
          departure: day.add(const Duration(hours: 10, minutes: 49)),
          rides: const [
            FixtureRide(leipzigTram, augustusplatz, tripId: 'tram4'),
          ],
        ),
      );
      final stitch = stitchWith(tram, plan);

      expect(stitch?.fit, PlanFit.branchesOff);
      expect(stitch?.ride?.tripId, 'ice597');
    });
  });

  group('stitchableTrips', () {
    test('the closest trip first, and past trips not at all', () {
      final soon = _toAlex();
      final later = _toAlex(at: _nine.add(const Duration(hours: 2)));
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 3)));

      final found = stitchableTrips(on, [
        _group([soon]),
        _group([later]),
      ], now: _nine.subtract(const Duration(hours: 1)));

      expect(found.map((t) => t.group.id), [later.id, soon.id]);
      expect(
        stitchableTrips(on, [
          _group([soon]),
        ], now: _nine.add(const Duration(hours: 1))),
        isEmpty,
      );
    });

    test('a journey already part of a trip is not offered to it again', () {
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
      final plan = _toAlex();
      final joined = SavedTrip.fromItinerary(
        itinerary: plan.itinerary,
        parts: [on.id],
      );

      expect(
        stitchableTrips(on, [
          _group([joined]),
        ], now: _nine),
        isEmpty,
      );
    });
  });

  group('appendJourney', () {
    test('joins at the stations when the trip ends at one', () {
      final plan = _toAlex();
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));

      final (:journey, :upTo) = appendJourney(plan.itinerary, on.itinerary);

      expect(_rides(journey), ['s1', 's7']);
      expect(upTo?.tripId, 's1');
      expect(hasStopover(journey), isFalse);
      expect(journey.sourceJson?['legs'], hasLength(2));
    });

    test('keeps a place of its own between, with every leg', () {
      final cafe = alexanderplatz.north(600, 'Café');
      final plan = _toAlex(end: cafe);
      final on = _alexToPotsdam(
        _nine.add(const Duration(hours: 1)),
        start: cafe,
      );

      final (:journey, :upTo) = appendJourney(plan.itinerary, on.itinerary);

      expect(upTo, isNull);
      expect(journey.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'WALK',
        'REGIONAL_RAIL',
      ]);
      expect(hasStopover(journey), isTrue);
      expect(journey.sourceJson?['legs'], hasLength(4));
    });

    test('names the place kept between where the planner did not', () {
      final cafe = alexanderplatz.north(600, 'Café');
      final plan = _toAlex(end: cafe);
      final on = _alexToPotsdam(
        _nine.add(const Duration(hours: 1)),
        start: cafe,
      );

      final (:journey, upTo: _) = appendJourney(
        plan.itinerary,
        on.itinerary,
        placeName: 'Café',
      );

      expect(journey.legs[1].to.name, 'Café');
      expect(journey.legs[2].from.name, 'Café');
      // The journey's own ends keep theirs.
      expect(journey.legs.first.from.name, hauptbahnhof.name);
    });

    test('a walk to the station itself is still the station', () {
      final door = alexanderplatz.north(80, 'Door');
      final plan = _toAlex(end: door);
      final on = _alexToPotsdam(
        _nine.add(const Duration(hours: 1)),
        start: door,
      );

      final (:journey, :upTo) = appendJourney(plan.itinerary, on.itinerary);

      expect(upTo?.tripId, 's1');
      expect(journey.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'REGIONAL_RAIL',
      ]);
    });
    test('two rides at two stops nearby are joined at the rides', () {
      // Each searched by its stop: one gets in at Alexanderplatz, the
      // other leaves from a stop up the road. Nothing is between them to
      // keep, so the planner is asked for the walk from one to the other.
      final upTheRoad = FixturePlace(
        'Alexanderplatz (Tram)',
        alexanderplatz.lat + 400 / 111320,
        alexanderplatz.lon,
        stopId: 'alex-tram',
      );
      final plan = _toAlex();
      final on = savedJourney(
        journey(
          departure: _nine.add(const Duration(hours: 1)),
          rides: [FixtureRide(upTheRoad, potsdam, tripId: 'm4')],
        ),
      );

      final (journey: joined, :upTo) = appendJourney(
        plan.itinerary,
        on.itinerary,
      );

      expect(upTo?.tripId, 's1');
      expect(_rides(joined), ['s1', 'm4']);
      final asked = plannerItineraryId(joined)!;
      expect(asked.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'REGIONAL_RAIL',
      ]);
      expect(asked.legs[1].fromId, 'alex');
      expect(asked.legs[1].toId, 'alex-tram');
    });

    test('a stop searched by its id is passed through, however far', () {
      // Searched to and from a stop the planner walks to from a better one
      // nearby: the two walks become the one change the planner works out.
      final searched = FixturePlace(
        'Alexanderplatz (Bus)',
        alexanderplatz.lat + 400 / 111320,
        alexanderplatz.lon,
        stopId: 'alex-bus',
      );
      final plan = _toAlex(end: searched);
      final on = _alexToPotsdam(
        _nine.add(const Duration(hours: 1)),
        start: searched,
      );

      final (journey: joined, :upTo) = appendJourney(
        plan.itinerary,
        on.itinerary,
      );

      expect(upTo?.tripId, 's1');
      expect(joined.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'REGIONAL_RAIL',
      ]);
      expect(plannerItineraryId(joined)!.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'REGIONAL_RAIL',
      ]);
    });
  });

  group('startsAtStation / endsAtStation', () {
    final nearbyStop = FixturePlace(
      'Alexanderplatz (Bus)',
      alexanderplatz.lat + 400 / 111320,
      alexanderplatz.lon,
      stopId: 'alex-bus',
    );
    final nearbyPoint = alexanderplatz.north(400, 'Café');

    test('a journey on the ride from end to end', () {
      final it = _toAlex().itinerary;

      expect(startsAtStation(it), isTrue);
      expect(endsAtStation(it), isTrue);
    });

    test('a stop searched by its id, with a walk to a better one', () {
      expect(endsAtStation(_toAlex(end: nearbyStop).itinerary), isTrue);
      expect(
        startsAtStation(_alexToPotsdam(_nine, start: nearbyStop).itinerary),
        isTrue,
      );
    });

    test('a point of its own is not a station', () {
      expect(endsAtStation(_toAlex(end: nearbyPoint).itinerary), isFalse);
      expect(
        startsAtStation(_alexToPotsdam(_nine, start: nearbyPoint).itinerary),
        isFalse,
      );
    });
  });

  group('TripStitchService.join', () {
    test('a plan going on keeps its start and takes the new end', () async {
      final plan = _toAlex();
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
      final stitch = stitchWith(on, plan)!;

      final (trip: joined, problem: _) = await TripStitchService.join(
        on,
        stitch,
        fetch: plannerOf([plan.itinerary, on.itinerary]),
      );

      expect(joined, isNotNull);
      expect(joined!.fromName, plan.fromName);
      expect(joined.toName, on.toName);
      expect(joined.departureTime, plan.departureTime);
      expect(joined.arrivalTime, on.arrivalTime);
      expect(joined.covers(on.id), isTrue);
      expect(_rides(joined.itinerary), ['s1', 's7']);
      // The walk between the two rides, as the planner worked it out.
      expect(joined.itinerary.hasBareChange, isFalse);
      expect(joined.itinerary.id, 'planned');
    });

    test('nothing is joined when the planner cannot plan the whole', () async {
      // Joined as it is, the two rides would follow each other with no walk
      // between: nothing to draw, and MOTIS reads it as staying seated.
      final plan = _toAlex();
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
      final stitch = stitchWith(on, plan)!;

      final (trip: joined, :problem) = await TripStitchService.join(
        on,
        stitch,
        fetch: (_, _) => throw StateError('offline'),
      );

      expect(joined, isNull);
      expect(problem, JoinProblem.unreachable);
    });

    test('says so when the planner turns the change down', () async {
      final plan = _toAlex();
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));

      final (trip: joined, :problem) = await TripStitchService.join(
        on,
        stitchWith(on, plan)!,
        // Answered with the plan alone: other rides.
        fetch: (_, _) async => Itinerary.fromJson({
          ...plan.itinerary.sourceJson!,
          'id': 'planned',
        }),
      );

      expect(joined, isNull);
      expect(problem, JoinProblem.turnedDown);
    });

    test(
      'takes the planner\'s whole journey when it is the same rides',
      () async {
        final plan = _toAlex();
        final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
        final stitch = stitchWith(on, plan)!;
        ItineraryId? asked;
        final planned = appendJourney(plan.itinerary, on.itinerary).journey;
        final withId = Itinerary.fromJson({
          ...planned.sourceJson!,
          'id': 'whole',
        });

        final (trip: joined, problem: _) = await TripStitchService.join(
          on,
          stitch,
          fetch: (id, _) async {
            asked = id;
            return withId;
          },
        );

        // The walk between the two rides is put in for the planner.
        expect(asked?.legs.map((l) => l.mode), [
          'REGIONAL_RAIL',
          'WALK',
          'REGIONAL_RAIL',
        ]);
        expect(joined?.itinerary.id, 'whole');
      },
    );

    test('a change between two stops is asked of the planner', () async {
      final upTheRoad = FixturePlace(
        'Alexanderplatz (Tram)',
        alexanderplatz.lat + 400 / 111320,
        alexanderplatz.lon,
        stopId: 'alex-tram',
      );
      final plan = _toAlex();
      final on = savedJourney(
        journey(
          departure: _nine.add(const Duration(hours: 1)),
          rides: [FixtureRide(upTheRoad, potsdam, tripId: 'm4')],
        ),
      );
      final stitch = stitchWith(on, plan)!;
      ItineraryId? asked;

      await TripStitchService.join(
        on,
        stitch,
        fetch: (id, _) async {
          asked = id;
          throw StateError('offline');
        },
      );

      expect(asked?.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'REGIONAL_RAIL',
      ]);
    });

    test('branching off keeps the plan up to the change', () async {
      final plan = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      final on = _alexToPotsdam(_nine.add(const Duration(minutes: 25)));
      final stitch = stitchWith(on, plan)!;

      final (trip: joined, problem: _) = await TripStitchService.join(
        on,
        stitch,
        fetch: plannerOf([plan.itinerary, on.itinerary]),
      );

      expect(_rides(joined!.itinerary), ['s1', 's7']);
      expect(joined.toName, on.toName);
    });

    test('joining in keeps the plan from the change', () async {
      final plan = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(zoo, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      final before = _toAlex(at: _nine.add(const Duration(minutes: 1)));
      final stitch = stitchWith(before, plan)!;

      final (trip: joined, problem: _) = await TripStitchService.join(
        before,
        stitch,
        fetch: plannerOf([before.itinerary, plan.itinerary]),
      );

      expect(_rides(joined!.itinerary), ['s1', 'u5']);
      expect(joined.itinerary.legs.first.from.name, hauptbahnhof.name);
      expect(joined.toName, plan.toName);
    });
  });

  group('TripStitchService.extend', () {
    test('a plan it does not fit searches on from its last ride', () async {
      // Gets to Alexanderplatz 11:20, after the journey on has left.
      final plan = _toAlex(at: _nine.add(const Duration(hours: 2)));
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
      JourneyGraphSearch? asked;
      final found = appendJourney(
        plan.itinerary,
        _alexToPotsdam(_nine.add(const Duration(hours: 3))).itinerary,
      ).journey;
      final slower = appendJourney(
        plan.itinerary,
        _alexToPotsdam(_nine.add(const Duration(hours: 4))).itinerary,
      ).journey;

      final extended = await TripStitchService.extend(
        plan,
        on,
        TripEnd.destination,
        search: (search) async {
          asked = search;
          return JourneyGraphPage([slower, found]);
        },
      );

      expect(asked?.lock?.upTo.tripId, 's1');
      expect(asked?.query.to, on.end);
      // The one that gets in first.
      expect(extended?.arrivalTime, found.endTime);
      expect(extended?.toName, on.toName);
      expect(extended?.covers(on.id), isFalse);
    });

    test('a plan it fits is joined with it, without a search', () async {
      final plan = _toAlex();
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));

      final extended = await TripStitchService.extend(
        plan,
        on,
        TripEnd.destination,
        search: (_) => throw StateError('no search'),
        fetch: plannerOf([plan.itinerary, on.itinerary]),
      );

      expect(extended?.covers(on.id), isTrue);
    });

    test('nothing found leaves the plan as it is', () async {
      final plan = _toAlex(at: _nine.add(const Duration(hours: 2)));
      final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));

      final extended = await TripStitchService.extend(
        plan,
        on,
        TripEnd.destination,
        search: (_) async => const JourneyGraphPage([]),
      );

      expect(extended, isNull);
    });

    group('from an earlier start, by a way to catch its first ride', () {
      // Leaves Alexanderplatz 10:00; the journey there gets in too late.
      final plan = _alexToPotsdam(_nine.add(const Duration(hours: 1)));
      final from = _toAlex(at: _nine.add(const Duration(minutes: 50)));
      final way = appendJourney(_toAlex().itinerary, plan.itinerary).journey;

      Future<SavedTrip?> extend(List<Itinerary> found) =>
          TripStitchService.extend(
            plan,
            from,
            TripEnd.start,
            search: (_) async => JourneyGraphPage(found),
            fetch: plannerOf([_toAlex().itinerary, plan.itinerary]),
          );

      test('takes a way from there, not the plan\'s own', () async {
        final extended = await extend([plan.itinerary, way]);

        expect(_rides(extended!.itinerary), ['s1', 's7']);
        expect(extended.fromName, hauptbahnhof.name);
      });

      test('only the plan\'s own way left leaves the plan as it is', () async {
        expect(await extend([plan.itinerary]), isNull);
      });
    });
  });

  group('a plan taken further more than once', () {
    /// Zoo → Hauptbahnhof 08:20, Hauptbahnhof → Alexanderplatz 09:00,
    /// Alexanderplatz → Potsdam 10:00.
    final to = savedJourney(
      journey(
        departure: _nine.subtract(const Duration(minutes: 40)),
        rides: const [FixtureRide(zoo, hauptbahnhof, tripId: 's0')],
      ),
    );
    final middle = _toAlex();
    final on = _alexToPotsdam(_nine.add(const Duration(hours: 1)));

    /// Each journey the planner plans whole gets an id of its own.
    var asked = 0;
    Future<SavedTrip> extend(SavedTrip plan, SavedTrip by, TripEnd end) async {
      final extended = await TripStitchService.extend(
        plan,
        by,
        end,
        search: (_) => throw StateError('no search'),
        fetch: plannerOf([
          plan.itinerary,
          by.itinerary,
        ], id: 'planned${asked++}'),
      );
      return extended!;
    }

    test('knows every journey it took, and is known by its own', () async {
      for (final ends in [
        [TripEnd.destination, TripEnd.start],
        [TripEnd.start, TripEnd.destination],
      ]) {
        SavedTrip by(TripEnd end) => end == TripEnd.start ? to : on;
        final once = await extend(middle, by(ends.first), ends.first);
        final twice = await extend(once, by(ends.last), ends.last);

        expect(_rides(twice.itinerary), ['s0', 's1', 's7']);
        for (final plan in [once, twice]) {
          expect(plan.id, SavedTrip.idOf(plan.itinerary));
          // It gets an id to share: the planner planned it whole.
          expect(plan.itinerary.id, startsWith('planned'));
        }
        for (final part in [middle, on, to, once]) {
          expect(twice.covers(part.id), isTrue);
          expect(twice.isWholly(part.id, part.itinerary), isFalse);
        }
        expect(twice.isWholly(twice.id, twice.itinerary), isTrue);
      }
    });

    test('by a way of its own that arrives beside where the journey picked '
        'does, it is still known by its own', () async {
      final tram = hauptbahnhof.north(60, 'Hauptbahnhof (Tram)');
      final from = savedJourney(
        journey(
          departure: _nine.add(const Duration(minutes: 50)),
          rides: [
            FixtureRide(
              FixturePlace(tram.name, tram.lat, tram.lon, stopId: 'hbf-tram'),
              alexanderplatz,
              tripId: 'm5',
            ),
          ],
        ),
      );
      final way = appendJourney(middle.itinerary, on.itinerary).journey;

      final extended = await TripStitchService.extend(
        on,
        from,
        TripEnd.start,
        search: (_) async => JourneyGraphPage([way]),
        fetch: plannerOf([middle.itinerary, on.itinerary]),
      );

      expect(_rides(extended!.itinerary), ['s1', 's7']);
      expect(extended.id, SavedTrip.idOf(extended.itinerary));
      expect(extended.itinerary.id, 'planned');
      expect(extended.covers(on.id), isTrue);
      expect(extended.covers(from.id), isFalse);
    });

    test('has a plan branching off it that names only what it rides, by the '
        'ids it had before a renumbering too', () async {
      final once = await extend(middle, to, TripEnd.start);
      final twice = await extend(once, on, TripEnd.destination);
      final other = savedJourney(
        journey(
          departure: _nine.add(const Duration(minutes: 30)),
          rides: const [FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5')],
        ),
      );
      final renumbered = twice.withRenumberedRides(const {'s0': 'new0'});
      for (final plan in [twice, renumbered]) {
        final stitch = stitchWith(other, plan)!;
        expect(stitch.fit, PlanFit.branchesOff);
        final (trip: branch, problem: _) = await TripStitchService.join(
          other,
          stitch,
          fetch: plannerOf([plan.itinerary, other.itinerary]),
        );

        expect(branch!.itinerary.id, 'planned');
        expect(branch.id, SavedTrip.idOf(branch.itinerary));
        expect(
          branch.parts,
          unorderedEquals([once.id, to.id, middle.id, other.id]),
        );
      }
    });
  });

  group('a journey found in the Mesh with the plan locked', () {
    /// The plan's ride, Hauptbahnhof → Alexanderplatz on s1, then [then].
    Itinerary onFrom(List<FixtureRide> then) => journey(
      departure: _nine,
      rides: [
        const FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
        ...then,
      ],
    );

    test('going on, it is held at the start, and adds what comes after', () {
      final plan = _toAlex();
      final whole = onFrom(const [
        FixtureRide(alexanderplatz, potsdam, tripId: 's7'),
      ]);

      final held = heldIn(whole, plan.itinerary, onward: true);
      expect(held, isNotNull);
      expect(held!.staysOn, isFalse);
      expect(_rides(held.added!), ['s7']);
      // Not as the way to it: the plan's rides are not its last.
      expect(heldIn(whole, plan.itinerary, onward: false), isNull);
    });

    test(
      'getting there, it is held at the end, and adds what comes before',
      () {
        final plan = _toAlex(at: _nine.add(const Duration(hours: 1)));
        final whole = journey(
          departure: _nine,
          rides: const [
            FixtureRide(zoo, hauptbahnhof, tripId: 's0'),
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
          ],
        );

        final held = heldIn(whole, plan.itinerary, onward: false);
        expect(_rides(held!.added!), ['s0']);
        expect(heldIn(whole, plan.itinerary, onward: true), isNull);
      },
    );

    test('the plan alone, or other rides, are not held', () {
      final plan = _toAlex();
      expect(heldIn(plan.itinerary, plan.itinerary, onward: true), isNull);
      expect(
        heldIn(_alexToPotsdam(_nine).itinerary, plan.itinerary, onward: true),
        isNull,
      );
      // Another train between the same stations.
      final other = journey(
        departure: _nine,
        rides: const [
          FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's2'),
          FixtureRide(alexanderplatz, potsdam, tripId: 's7'),
        ],
      );
      expect(heldIn(other, plan.itinerary, onward: true), isNull);
    });

    test('staying on the last ride past where the plan gets off is held, '
        'with nothing to cut off', () {
      final plan = _toAlex();
      final whole = journey(
        departure: _nine,
        rides: const [FixtureRide(hauptbahnhof, ostkreuz, tripId: 's1')],
      );

      final held = heldIn(whole, plan.itinerary, onward: true);
      expect(held?.staysOn, isTrue);
      expect(held?.added, isNull);
    });

    test(
      'extending the plan with it takes it as it is, without a search',
      () async {
        final plan = _toAlex();
        final whole = savedJourney(
          onFrom(const [FixtureRide(alexanderplatz, potsdam, tripId: 's7')]),
        );

        final extended = await TripStitchService.extend(
          plan,
          whole,
          TripEnd.destination,
          search: (_) => throw StateError('no search'),
          fetch: (_, _) => throw StateError('offline'),
        );

        expect(_rides(extended!.itinerary), ['s1', 's7']);
        expect(extended.fromName, plan.fromName);
        expect(extended.toName, whole.toName);
        expect(extended.id, SavedTrip.idOf(whole.itinerary));
        expect(extended.parts, [plan.id]);
      },
    );

    test('what it adds joins another plan ending there', () async {
      final plan = _toAlex();
      final whole = savedJourney(
        onFrom(const [FixtureRide(alexanderplatz, potsdam, tripId: 's7')]),
      );
      final added = TripStitchService.addedTo(plan, whole, TripEnd.destination);
      expect(_rides(added!.itinerary), ['s7']);
      expect(added.toName, whole.toName);

      // Plan B: an earlier train to Alexanderplatz.
      final planB = savedJourney(
        journey(
          departure: _nine.subtract(const Duration(minutes: 30)),
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's2'),
          ],
        ),
      );
      expect(
        TripStitchService.takesFurther(planB, whole, TripEnd.destination),
        isFalse,
      );
      final extended = await TripStitchService.extend(
        planB,
        added,
        TripEnd.destination,
        search: (_) => throw StateError('no search'),
        fetch: plannerOf([planB.itinerary, added.itinerary]),
      );
      expect(_rides(extended!.itinerary), ['s2', 's7']);
    });
  });
}
