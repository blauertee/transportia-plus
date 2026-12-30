import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_branches.dart';
import 'package:transportia/utils/line_words.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/walk_times.dart';
import 'package:transportia/utils/way_on.dart';

import 'support/evening_plans_fixture.dart' show leipzig;
import 'support/journey_fixtures.dart';
import 'support/still_works_support.dart';
import 'support/trip_ways_fixture.dart';

/// A plan is only written off once it surely can't be taken any more.

TripWays _trip(List<SavedTrip> plans) =>
    TripWays(plans, open: plans.first.itinerary, openAs: plans.first);

/// The letters of the plans still open beside the first of [journeys].
Set<String?> _open(List<Itinerary> journeys, DateTime now) => {
  for (final working in waysThatStillWork(_trip(plansOf(journeys)), now: now))
    ?working.way.plan?.letter,
};

/// What Saved trips says of them: "B: ICE 91 from Berlin Hbf".
List<String> _onCard(List<Itinerary> journeys, DateTime now) {
  return [
    for (final option in plansThatStillWork(_trip(plansOf(journeys)), now: now))
      '${option.plan.letter}: ${option.places.map(boardingText).join(', ')}',
  ];
}

({JourneyLine line, List<LineBranch> branches}) _line(
  List<Itinerary> journeys,
  DateTime now,
) {
  final trip = _trip(plansOf(journeys));
  final line = JourneyLine(
    journeys.first,
    now: now,
    wayOn: wayOnOf(trip, now: now),
  );
  return (line: line, branches: lineBranchesOf(line, trip));
}

void main() {
  group('a station two feeds have by different ids', () {
    const s5 = Timed('s5', alexanderplatz, (8, 0), hbfOfSBahn, (8, 8));
    const s9 = Timed('s9', alexanderplatz, (8, 40), hbfOfSBahn, (8, 48));
    const ice597 = Timed('ice 597', hbfOfTrains, (8, 30), leipzig, (9, 45));
    const ice91 = Timed('ice 91', hbfOfTrains, (8, 55), leipzig, (10, 5));
    // The S5 leaves 08:24 and gets in at 08:32: the ICE 597 has gone.
    final journeys = [
      timed([s5, ice597, ic2447], late: {'s5': const Duration(minutes: 24)}),
      timed([s9, ice91, ic2447]),
    ];
    final onTheS5 = at(8, 26);

    test('is where the other plan is boarded, not the start behind', () {
      expect(_onCard(journeys, onTheS5), ['B: Berlin Hbf 08:55']);
      expect(_open(journeys, onTheS5), {'B'});
    });

    test('is where the itinerary goes on with it', () {
      final (:line, :branches) = _line(journeys, onTheS5);
      expect(line.wayOn?.plan?.letter, 'B');
      expect(line.steps[line.fork!].name, 'S+U Berlin Hauptbahnhof');
      expect(rideLabel(line.steps[line.goesOnAt! + 1].ride!), 'ICE 91');
      // Nothing says the S9 is missed.
      expect(branches, isEmpty);
    });
  });

  group('a plan that ends on foot from the train both take', () {
    const late = {'ice 597': Duration(minutes: 10)};
    final byTram = timed([s5, ice597, tram11], late: late);
    final onFoot = timed([s5, ice597], end: augustusplatz, late: late);
    final onTheIce = at(9, 0);

    test('is not lost once the trip has started', () {
      final noDelay = [
        timed([s5, ice597, tram11]),
        timed([s5, ice597], end: augustusplatz),
      ];
      for (final now in [at(8, 1), onTheIce, at(9, 52)]) {
        expect(_open(noDelay, now), {'A', 'B'}, reason: '$now');
        expect(_open(noDelay.reversed.toList(), now), contains('A'));
      }
    });

    test('nor where the way to the train was another', () {
      final viaRe1 = timed([re1, ice597], end: augustusplatz);
      final open = timed([s5, ice597, tram11]);
      expect(_open([open, viaRe1], onTheIce), {'A', 'B'});
      expect(_open([byTram, viaRe1], onTheIce), {'B'});
      expect(_line([byTram, viaRe1], onTheIce).line.wayOn?.plan?.letter, 'B');
      // On the train both take to the very end, that way has just left.
      final toTheEnd = timed([s5, ice597], end: augustusplatz);
      expect(_open([toTheEnd, viaRe1], onTheIce), {'A'});
      expect(_open([toTheEnd, viaRe1], at(8, 0)), {'A'});
      expect(_open([toTheEnd, viaRe1], at(7, 59)), {'A', 'B'});
    });

    test('but where the train itself doesn’t run', () {
      const off = {'ice 597'};
      final journeys = [
        timed([s5, ice597, tram11], cancelled: off),
        timed([s5, ice597], end: augustusplatz, cancelled: off),
      ];
      expect(_open(journeys, at(8, 1)), isEmpty);
      expect(_line(journeys, at(8, 1)).line.wayOn, isNull);
    });

    test('or where the open plan has gone on from there', () {
      // Off the S5 on foot, while the ICE 597 has left with the rider.
      final fromHbf = timed([s5], end: augustusplatz);
      final broken = timed([s5, ice597, tram11], cancelled: {'11'});
      expect(_open([broken, fromHbf], at(8, 29)), {'B'});
      expect(_open([broken, fromHbf], at(8, 30)), isEmpty);
    });

    test('ends at the station, or goes on by bike', () {
      final there = timed([s5, ice597], late: late);
      expect(_open([byTram, there], onTheIce), {'B'});
      expect(_onCard([byTram, there], onTheIce), ['B: Leipzig Hbf']);
      final (:line, branches: _) = _line([byTram, there], onTheIce);
      expect(line.steps.last.name, 'Leipzig Hbf');
      expect(line.steps.last.kind, LineStepKind.finish);
      expect(line.steps[line.goesOnAt! + 1], same(line.steps.last));

      final json =
          jsonDecode(jsonEncode(onFoot.sourceJson)) as Map<String, dynamic>;
      (json['legs'] as List).last['mode'] = 'BIKE';
      final byBike = Itinerary.fromJson(json);
      expect(_onCard([byTram, byBike], onTheIce), [
        'B: Leipzig Hbf, 5 min by bike',
      ]);
      final bike = _line([byTram, byBike], onTheIce).line;
      expect(bike.steps[bike.goesOnAt! + 1].ride?.mode, 'BIKE');
    });

    test('takes over where the tram may be missed', () {
      final plans = plansOf([byTram, onFoot]);
      final ice = byTram.legs.indexWhere((leg) => leg.tripId == 'ice 597');
      final option = planIfMissed(byTram, plans.skip(1), ice);
      expect(boardingText(option!.places.single), 'Leipzig Hbf, 5 min walk');
      expect(planIfMissed(byTram, plans.skip(1), 0), isNull);
    });

    test('carries on where the tram is missed', () {
      expect(_open([byTram, onFoot], onTheIce), {'B'});
      expect(_onCard([byTram, onFoot], onTheIce), [
        'B: Leipzig Hbf, 5 min walk',
      ]);
      final (:line, :branches) = _line([byTram, onFoot], onTheIce);
      expect(line.wayOn?.plan?.letter, 'B');
      expect(line.steps[line.fork!].name, 'Leipzig Hbf');
      expect(
        spokenWords(stretchWordsOf(line, line.goesOnAt!)!.whole),
        '5 min walk',
      );
      expect(line.steps.last.kind, LineStepKind.finish);
      expect(line.steps.last.starts, onFoot.endTime);
      expect(branches, isEmpty);
    });
  });

  group('a missed train the rider gets all the same', () {
    // The S5 gets in five minutes after the ICE 597 has left.
    const late = {'s5': Duration(minutes: 27)};
    final a = timed([s5, ice597, re50], late: late);
    const taken = {'ice 597'};
    // Six minutes too late for that, and that two for the RE50.
    const furtherLate = {
      's5': Duration(minutes: 40),
      'ice 597': Duration(minutes: 12),
    };

    test('breaks nothing', () {
      expect(PlanBreak.of(a)?.change?.departing?.tripId, 'ice 597');
      expect(PlanBreak.of(a, takenAnyway: taken), isNull);
      final plan = plansOf([a]).single;
      PlanBreak? ofPlan(SavedTrip plan) =>
          PlanBreak.of(plan.itinerary, takenAnyway: plan.ridesTakenAnyway);
      expect(ofPlan(plan), isNotNull);
      expect(ofPlan(plan.takingAnyway('ice 597')), isNull);
      // Another one than the one it breaks at.
      expect(PlanBreak.of(a, takenAnyway: {'ice 91'})?.change, isNotNull);
    });

    test('and what breaks after it, or before, is told', () {
      final further = timed([s5, ice597, re50], late: furtherLate);
      expect(PlanBreak.of(further)?.change?.departing?.tripId, 'ice 597');
      expect(
        PlanBreak.of(further, takenAnyway: taken)?.change?.departing?.tripId,
        're50',
      );
      expect(PlanBreak.of(further, takenAnyway: {'ice 597', 're50'}), isNull);
      final noS5 = timed([s5, ice597, re50], cancelled: {'s5'});
      expect(PlanBreak.of(noS5, takenAnyway: taken)?.cancelled?.tripId, 's5');
    });

    test('has got every one before it too', () {
      final further = timed([s5, ice597, re50], late: furtherLate);
      expect(PlanBreak.of(further, takenAnyway: {'re50'}), isNull);
      // But none that doesn't run: past that they only read on.
      final noRe50 = timed(
        [s5, ice597, re50],
        late: furtherLate,
        cancelled: {'re50'},
      );
      expect(
        PlanBreak.of(noRe50, takenAnyway: {'re50'})?.change?.departing?.tripId,
        'ice 597',
      );
      expect(
        JourneyLine(further, now: at(8, 41), takenAnyway: 're50').lostRide,
        isNull,
      );
    });

    test('nor the first train, once they get a later one', () {
      const home = FixturePlace('Home', 52.5174, 13.4132);
      final early = timed(
        [s5, ice597, re50],
        start: home,
        late: {'s5': const Duration(minutes: -4)},
      );
      JourneyLine line(String? ride) =>
          JourneyLine(early, now: at(7, 56), takenAnyway: ride);
      expect(line(null).lostRide, isNotNull);
      expect(line('s5').lostRide, isNull);
      expect(line('ice 597').lostRide, isNull);
      expect(line('ice 91').lostRide, isNotNull);
    });

    test('but one that doesn’t run nobody gets', () {
      final off = timed([s5, ice597, re50], cancelled: {'ice 597'});
      expect(
        PlanBreak.of(off, takenAnyway: taken)?.cancelled?.tripId,
        'ice 597',
      );
    });

    test('leaves its plan working, on screen and beside another', () {
      final b = timed([s5, ice91, re50], cancelled: {'ice 91'}, late: late);
      final plans = plansOf([a, b]);
      final now = at(8, 28);
      expect(waysThatStillWork(_trip(plans), now: now), isEmpty);
      final got = [plans.first.takingAnyway('ice 597'), plans.last];
      final open = waysThatStillWork(_trip(got), now: now);
      expect(open.map((it) => it.way.plan?.letter), ['A']);
      expect(wayOnOf(_trip(got), now: now), isNull);
      // From Plan B, whose ICE 91 doesn't run.
      final fromB = [got.last, got.first];
      expect(
        stillWorkingBeside(b, [got.first], now: at(8, 20)).single.plan.letter,
        'A',
      );
      expect(stillWorkingBeside(b, [plans.first], now: at(8, 20)), isEmpty);
      expect(
        waysThatStillWork(
          _trip(fromB),
          now: at(8, 20),
        ).map((it) => it.way.plan?.letter),
        contains('A'),
      );
      // What the rider says on screen goes before what is stored.
      final onScreen = TripWays(
        plans,
        open: a,
        openAs: plans.first,
        takenAnyway: taken,
      );
      expect(wayOnOf(onScreen, now: now), isNull);
      expect(waysThatStillWork(onScreen, now: now), isNotEmpty);
    });

    test('is on the line as any other, up to where it breaks again', () {
      final further = timed([s5, ice597, re50], late: furtherLate);
      final line = JourneyLine(further, now: at(8, 41), takenAnyway: 'ice 597');
      expect(rideLabel(line.steps[line.lostRide!].ride!), 'RE50');
      final change = line.steps.indexWhere((step) => step.change != null);
      expect(line.isLost(change + 1), isFalse);
      expect(line.stretchOf(change)!.isTight, isTrue);
    });
  });

  group(
    'a plan staying on the shared train past where the open one gets off',
    () {
      // The ICE 597 goes on from Leipzig Hbf to Erfurt, or stops before it.
      const onward = Timed(
        'ice 597',
        hauptbahnhof,
        (8, 30),
        erfurt,
        (10, 30),
        calls: {leipzig: (9, 45)},
      );
      const re3 = Timed('re3', erfurt, (10, 40), dresden, (12, 50));
      final broken = timed([s5, ice597, re50], cancelled: {'re50'});
      final staying = timed([s5, onward, re3]);
      final onTheIce = at(9, 0);

      test('works on the card as in the itinerary', () {
        expect(_open([broken, staying], onTheIce), {'B'});
        expect(_onCard([broken, staying], onTheIce), ['B: Erfurt Hbf 10:40']);
        expect(
          _line([broken, staying], onTheIce).line.wayOn?.plan?.letter,
          'B',
        );
      });

      test('also where it gets back on a train of the open one', () {
        // By the S7 from Leipzig Hbf to that train, or on the ICE to it.
        const s7 = Timed('s7', leipzig, (9, 55), erfurt, (10, 25));
        final viaS7 = timed([s5, ice597, s7, re3], cancelled: {'s7'});
        expect(_open([viaS7, staying], onTheIce), {'B'});
        expect(_onCard([viaS7, staying], onTheIce), hasLength(1));
        expect(_line([viaS7, staying], onTheIce).line.wayOn?.plan?.letter, 'B');
      });

      test('also with the same trains to an end nearby', () {
        const nearby = FixturePlace('Nearby', 51.3410, 12.3809);
        final journeys = [
          timed([s5, ice597], end: augustusplatz),
          timed([s5, ice597], end: nearby),
        ];
        expect(_open(journeys, onTheIce), {'A', 'B'});
      });

      test('also where it comes to that train another way', () {
        final viaRe1 = timed([re1, onward, re3]);
        expect(_open([broken, viaRe1], onTheIce), {'B'});
        expect(_onCard([broken, viaRe1], onTheIce), ['B: Erfurt Hbf 10:40']);
        final on = _line([broken, viaRe1], onTheIce).line.wayOn;
        expect(on?.plan?.letter, 'B');
      });

      test('and no longer in either once its train has gone', () {
        final now = at(10, 40);
        expect(_open([broken, staying], now), isEmpty);
        expect(_onCard([broken, staying], now), isEmpty);
        final plans = plansOf([broken, staying]);
        expect(
          whyNoLongerWorks(_trip(plans), plans.last, now: now),
          'RE3 left at 10:40',
        );
      });

      test('also where it walks on from there', () {
        const inErfurt = FixturePlace('Domplatz', 50.9760, 11.0230);
        final walking = timed([s5, onward], end: inErfurt);
        expect(_open([broken, walking], onTheIce), {'B'});
        expect(_onCard([broken, walking], onTheIce), [
          'B: Erfurt Hbf, 5 min walk',
        ]);
        expect(_open([broken, walking], at(10, 30)), isEmpty);
        expect(_onCard([broken, walking], at(10, 30)), isEmpty);
      });

      test('the card has the plans the itinerary has, whatever breaks', () {
        final journeys = [
          [s5, ice597, re50],
          [s5, onward, re3],
          [re1, onward, re3],
          [re1, onward],
          [re1, ice597, ic2447],
          [re1, ice91, ic2447],
          [s5, onward],
        ];
        for (final cancelled in ['s5', 're1', 'ice 597', 're50', 're3']) {
          for (final late in [0, 9, 23]) {
            final plans = [
              for (final rides in journeys)
                timed(
                  rides,
                  cancelled: {cancelled},
                  late: {'s5': Duration(minutes: late)},
                ),
            ];
            for (final now in [at(7, 30), at(8, 5), at(8, 31), at(9, 0)]) {
              expect(
                _onCard(plans, now).map((it) => it[0]).toSet(),
                _open(plans, now).difference({'A'}),
                reason: '$cancelled cancelled, S5 $late min late, at $now',
              );
            }
          }
        }
      });
    },
  );

  group('a plan that starts on foot', () {
    const home = FixturePlace('Home', 52.5174, 13.4132);
    const there = FixturePlace('There', 52.5251, 13.3700);
    final walk = underOwnSteam(home, there, leaves: at(8, 0), minutes: 40);
    // Five minutes to the S5 at 08:05.
    const s5 = Timed('s5', alexanderplatz, (8, 5), hauptbahnhof, (8, 13));
    final byTrain = timed([s5], start: home, end: there);

    test('and never rides can be taken until the trip is over', () {
      for (final now in [at(8, 1), at(8, 4), at(8, 30)]) {
        expect(_open([byTrain, walk], now), contains('B'), reason: '$now');
      }
    });

    test('and never rides goes when the rider does', () {
      final noTrain = timed([s5], start: home, end: there, cancelled: {'s5'});
      // The S5 never ran: from the start, now, not when it was planned.
      final now = at(8, 10).add(const Duration(seconds: 40));
      final (:line, branches: _) = _line([noTrain, walk], now);
      expect(line.wayOn?.plan?.letter, 'B');
      expect(line.steps.first.starts, at(8, 10).toUtc());
      expect(line.steps.last.starts, at(8, 50).toUtc());
      expect(stretchWordsOf(line, line.goesOnAt!)?.walk, startsWith('40m'));
      expect(_onCard([noTrain, walk], now), ['B: 40 min walk']);
      // Before its time, as planned.
      expect(setOffBy(walk, now: at(7, 50)), same(walk));
      expect(setOffBy(walk, now: at(8, 0)), same(walk));
      expect(setOffBy(byTrain, now: at(8, 30)), same(byTrain));
    });

    test('and never rides is no way on from where a train went', () {
      final broken = timed([s5, ice597], start: home, cancelled: {'ice 597'});
      final toLeipzig = underOwnSteam(
        home,
        leipzig,
        leaves: at(8, 0),
        minutes: 600,
      );
      expect(_open([broken, toLeipzig], at(8, 6)), {'B'});
      expect(_line([broken, toLeipzig], at(8, 4)).line.wayOn, isNotNull);
      expect(_line([broken, toLeipzig], at(8, 5)).line.wayOn, isNull);
    });

    test('is not lost to one on foot while its train can be reached', () {
      const s7 = Timed('s7', alexanderplatz, (8, 10), hauptbahnhof, (8, 18));
      final later = timed([s7], start: home, end: there);
      expect(later.startTime, at(8, 5).toUtc());
      expect(_open([walk, later], at(8, 2)), {'A', 'B'});
      expect(_open([walk, later], at(8, 5)), {'A', 'B'});
      final last = at(8, 5).add(const Duration(seconds: 59));
      expect(_open([walk, later], last), {'A', 'B'});
      expect(_open([walk, later], at(8, 6)), {'A'});
    });

    test('is open in the tabs too when the first train goes early', () {
      const s7 = Timed('s7', alexanderplatz, (8, 10), hauptbahnhof, (8, 18));
      final early = timed(
        [s5],
        start: home,
        end: there,
        late: {'s5': const Duration(minutes: -3)},
      );
      final journeys = [
        early,
        timed([s7], start: home, end: there),
        walk,
      ];
      final plans = plansOf(journeys);
      Set<String?> openAt(DateTime now) {
        final trip = _trip(plans);
        final line = JourneyLine(early, now: now);
        expect(line.atFirstStop, isNotNull);
        final open = openPlansOf(line, trip);
        return {
          for (final plan in plans)
            if (open.contains(plan.id)) plan.letter,
        };
      }

      expect(openAt(at(8, 1)), {'B', 'C'});
      expect(openAt(at(8, 9)), {'B', 'C'});
      // The S7 has left. One can still walk.
      expect(openAt(at(8, 10)), {'C'});
    });
  });
}
