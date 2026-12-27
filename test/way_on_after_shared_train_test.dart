import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/still_works.dart';

import 'support/journey_fixtures.dart';
import 'support/shared_train_plans_fixture.dart';

/// Where [other] can still be boarded by a rider on [base], latest first.
List<String> _boarded(Itinerary base, Itinerary other, DateTime now) => [
  for (final option in plansThatStillWork(base, [
    savedJourney(other),
  ], now: now))
    for (final place in option.places)
      '${place.ride.displayName} from ${place.boardingName}',
];

String _why(Itinerary base, Itinerary other, DateTime now) =>
    whyNoLongerWorks(base, savedJourney(other), now: now);

void main() {
  final beforeLeaving = morning(9, 50);
  final onTheIce = morning(11, 0);
  final noRe50 = sharedTrainPlanA(cancelled: {re50});
  const fromLeipzig = ['IC 2447 from Leipzig Hbf'];

  group('a plan sharing a train is judged from where it is boarded:', () {
    test('its cancelled way to the train does not count', () {
      final b = sharedTrainPlanB(cancelled: {re1});
      expect(_boarded(noRe50, b, onTheIce), fromLeipzig);
      // Before leaving too, but not from the start: its RE1 doesn't run.
      expect(_boarded(noRe50, b, beforeLeaving), fromLeipzig);
    });

    test('nor does its missed change to the train', () {
      final b = sharedTrainPlanB(late: {re1: const Duration(minutes: 14)});
      expect(PlanBreak.of(b)?.change?.placeName, 'Berlin Hauptbahnhof');
      expect(_boarded(noRe50, b, onTheIce), fromLeipzig);
      expect(_boarded(noRe50, b, beforeLeaving), fromLeipzig);
    });

    test('whole, it is boarded from the start as well until it leaves', () {
      final b = sharedTrainPlanB();
      expect(_boarded(noRe50, b, beforeLeaving), [
        ...fromLeipzig,
        'RE1 from Alexanderplatz',
      ]);
      expect(_boarded(noRe50, b, onTheIce), fromLeipzig);
    });

    test('the ride boarded cancelled, it does not work', () {
      final b = sharedTrainPlanB(cancelled: {ic2447});
      for (final now in [beforeLeaving, onTheIce]) {
        expect(_boarded(noRe50, b, now), isEmpty);
        expect(_why(noRe50, b, now), 'IC 2447 is cancelled');
      }
    });

    test('broken before and after, the break ahead of the rider is why', () {
      final b = sharedTrainPlanB(cancelled: {re1, ic2447});
      expect(_boarded(noRe50, b, onTheIce), isEmpty);
      expect(_why(noRe50, b, onTheIce), 'IC 2447 is cancelled');
    });

    test('the shared train cancelled, neither goes on from it', () {
      final a = sharedTrainPlanA(cancelled: {ice597});
      final b = sharedTrainPlanB(cancelled: {ice597});
      expect(_boarded(a, b, beforeLeaving), isEmpty);
      expect(_why(a, b, beforeLeaving), 'ICE 597 is cancelled');
    });
  });

  group('the change to the ride boarded is made on the open plan:', () {
    const tooLate = Duration(minutes: 24);

    test('missed by the other plan’s times alone, it does not count', () {
      final b = sharedTrainPlanB(late: {ice597: tooLate});
      expect(PlanBreak.of(b)?.change?.placeName, 'Leipzig Hbf');
      expect(_boarded(noRe50, b, onTheIce), fromLeipzig);
    });

    test('missed by the open plan’s, it does', () {
      final a = sharedTrainPlanA(
        cancelled: {re50},
        late: {ice597: const Duration(minutes: 30)},
      );
      final b = sharedTrainPlanB(cancelled: {re1});
      expect(_boarded(a, b, onTheIce), isEmpty);
      expect(_why(a, b, onTheIce), 'You won’t get to Leipzig Hbf in time');
    });

    test('once its ride has left, that is why, not what broke before', () {
      final b = sharedTrainPlanB(cancelled: {re1});
      expect(_boarded(noRe50, b, morning(12, 15)), fromLeipzig);
      expect(_boarded(noRe50, b, morning(12, 16)), isEmpty);
      expect(_why(noRe50, b, morning(12, 16)), 'IC 2447 left at 12:16');
    });
  });

  group('the other way round, Plan A from an open Plan B:', () {
    final noIc = sharedTrainPlanB(cancelled: {ic2447});
    // 25 minutes at Leipzig for B; A's RE50 leaves after 10.
    const fromLeipzig = ['RE50 from Leipzig Hbf'];

    test('its cancelled or missed way to the train does not count', () {
      for (final a in [
        sharedTrainPlanA(cancelled: {s5}),
        sharedTrainPlanA(late: {s5: const Duration(minutes: 9)}),
      ]) {
        expect(PlanBreak.of(a), isNotNull);
        expect(_boarded(noIc, a, onTheIce), fromLeipzig);
        expect(_boarded(noIc, a, beforeLeaving), fromLeipzig);
      }
    });

    test('nothing of it is left where its own way on is cancelled', () {
      final b = sharedTrainPlanB(cancelled: {re1});
      for (final now in [beforeLeaving, onTheIce]) {
        expect(_boarded(b, noRe50, now), isEmpty);
        expect(_why(b, noRe50, now), 'RE50 is cancelled');
      }
    });

    test('a break of the open plan still ends what it gets the rider to', () {
      // RE1 doesn't run: on Plan B nobody gets to Leipzig.
      final b = sharedTrainPlanB(cancelled: {re1});
      final a = sharedTrainPlanA();
      expect(_boarded(b, a, beforeLeaving), ['S5 from Alexanderplatz']);
      expect(_boarded(b, a, onTheIce), isEmpty);
      expect(_why(b, a, onTheIce), 'S5 left at 10:20');
    });
  });

  group('of several places to board, those past the last break stay:', () {
    const start = 'RE1 from Alexanderplatz';
    const hbf = 'ICE 91 from Berlin Hbf';
    const leipzig = 'IC 2447 from Leipzig Hbf';

    test('all of them while it is whole', () {
      expect(_boarded(noRe50, ownTrainPlan(), beforeLeaving), [
        leipzig,
        hbf,
        start,
      ]);
    });

    test('not the start with the first ride cancelled', () {
      final other = ownTrainPlan(cancelled: {re1});
      expect(_boarded(noRe50, other, beforeLeaving), [leipzig, hbf]);
    });

    test('not Berlin Hbf either with the second', () {
      final other = ownTrainPlan(cancelled: {ice91});
      expect(_boarded(noRe50, other, beforeLeaving), [leipzig]);
    });

    test('nor with the change after the second missed', () {
      final other = ownTrainPlan(late: {ice91: const Duration(minutes: 9)});
      expect(PlanBreak.of(other)?.change?.placeName, 'Leipzig Hbf');
      expect(_boarded(noRe50, other, beforeLeaving), [leipzig]);
    });

    test('none with the last', () {
      final other = ownTrainPlan(cancelled: {ic2447});
      expect(_boarded(noRe50, other, beforeLeaving), isEmpty);
      expect(_why(noRe50, other, beforeLeaving), 'IC 2447 is cancelled');
    });

    test('a break past the only place still reached is why', () {
      // The ICE 597 doesn't run either: Berlin Hbf is as far as A gets.
      final a = sharedTrainPlanA(cancelled: {ice597, re50});
      final other = ownTrainPlan(late: {ice91: const Duration(minutes: 9)});
      expect(_boarded(a, other, beforeLeaving), isEmpty);
      expect(
        _why(a, other, beforeLeaving),
        'Its change at Leipzig Hbf will likely be missed',
      );
    });
  });

  test('a plan says where it works from only when it can’t be taken whole', () {
    WorkingPlan working(Itinerary other) => plansThatStillWork(noRe50, [
      savedJourney(other),
    ], now: beforeLeaving).single;

    final partial = working(sharedTrainPlanB(cancelled: {re1}));
    expect(partial.onlyFrom?.boardingName, 'Leipzig Hbf');
    expect(partial.isTakenFromItsStart, isFalse);
    final whole = working(sharedTrainPlanB());
    expect(whole.onlyFrom, isNull);
    expect(whole.isTakenFromItsStart, isTrue);
  });

  test('the soonest arrival counts a plan working from there on only', () {
    final SavedTrip a = savedJourney(noRe50);
    final b = savedJourney(sharedTrainPlanB(cancelled: {re1}));
    final working = plansThatStillWork(noRe50, [b], now: onTheIce);
    expect(soonestArriving(working, base: a)?.plan.id, b.id);
  });

  test('a plan broken after the change does not take over if it is missed', () {
    // Both on the ICE 597, eight minutes late: 2 min left for the RE50.
    const late = {ice597: Duration(minutes: 8)};
    final a = sharedTrainPlanA(late: late);
    final ice = a.legs.indexWhere((leg) => leg.tripId == ice597);
    // Plan A as far as Leipzig, then the IC 2447.
    Itinerary parting({Set<String> cancelled = const {}}) {
      final b = sharedTrainPlanB(cancelled: cancelled, late: late);
      final json = a.sourceJson!;
      final legs = json['legs'] as List;
      final others = b.sourceJson!['legs'] as List;
      return Itinerary.fromJson({
        ...json,
        'endTime': b.sourceJson!['endTime'],
        'legs': [...legs.sublist(0, ice + 1), ...others.sublist(ice + 1)],
      });
    }

    expect(
      planIfMissed(a, [
        savedJourney(parting()),
      ], ice)?.places.single.ride.tripId,
      ic2447,
    );
    expect(
      planIfMissed(a, [
        savedJourney(parting(cancelled: {ic2447})),
      ], ice),
      isNull,
    );
  });
}
