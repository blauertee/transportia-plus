import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/way_branches.dart';

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/trip_plans_fixture.dart';
import '../support/trip_ways_fixture.dart';

/// The branches off the first of [plans].
List<WayBranch> _branches(List<Itinerary> plans, DateTime now) {
  final saved = plansOf(plans);
  return branchesOf(
    TripWays(saved, open: plans.first, openAs: saved.first),
    now: now,
  );
}

/// "RE1 from Alexanderplatz: back on ICE 597 (B)", with the plans that ride
/// it, or "IC 2447 from Leipzig Hbf: +10 (B)".
List<String> _said(List<WayBranch> branches) => [
  for (final branch in branches)
    '${branch.ride.displayName} from ${branch.place.boardingName}: '
        '${switch (branch.backOn) {
          final ride? => 'back on ${ride.displayName}',
          null => switch (branch.later) {
            final later? => '${later.isNegative ? '' : '+'}${later.inMinutes}',
            null => 'elsewhere',
          },
        }} '
        '(${branch.plans.map((plan) => plan.letter).join()})',
];

void main() {
  final before = at(7, 30);
  final a = timed([s5, ice597, re50]);
  final b = timed([re1, ice597, ic2447]);

  test('a way to a shared train, and a way on from it', () {
    final branches = _branches([a, b], before);
    expect(_said(branches), [
      'RE1 from Alexanderplatz: back on ICE 597 (B)',
      'IC 2447 from Leipzig Hbf: +10 (B)',
    ]);
    // Neither is saved: only that stretch is swapped.
    expect(branches.map((branch) => branch.way.plan), [null, null]);
    expect(branches.map((branch) => ridesIn(branch.way.itinerary)), [
      'RE1 ICE 597 RE50',
      'S5 ICE 597 IC 2447',
    ]);
    expect(branches.first.place.onArrival, isFalse);
    expect(branches.first.later, Duration.zero);
    expect(branches.last.place.onArrival, isTrue);
    expect(branches.last.place.walk, const Duration(minutes: 3));
    expect(branches.last.arrival, at(11, 45).toUtc());
    expect(branches.every((branch) => branch.isWorking), isTrue);
  });

  test('one saved is that plan', () {
    final branches = _branches([
      a,
      b,
      timed([s5, ice597, ic2447]),
    ], before);
    expect(_said(branches).last, 'IC 2447 from Leipzig Hbf: +10 (BC)');
    expect(branches.last.way.plan?.letter, 'C');
  });

  test('plans on one train up to a point are one branch, the sooner', () {
    const re3 = Timed('re3', leipzig, (10, 20), dresden, (12, 20));
    final branches = _branches([
      timed([s5, ice597, re50]),
      timed([s5, ice91, re3]),
      timed([s5, ice91, ic2447]),
    ], before);
    expect(_said(branches), ['ICE 91 from Berlin Hbf: +10 (BC)']);
    expect(branches.single.way.plan?.letter, 'C');
  });

  test('of several at one place, the soonest to leave comes first', () {
    const ice95 = Timed('ice 95', hauptbahnhof, (8, 45), leipzig, (10, 8));
    final branches = _branches([
      a,
      timed([s5, ice91, ic2447]),
      timed([s5, ice95, ic2447]),
    ], before);
    expect(branches.map((branch) => branch.ride.displayName), [
      'ICE 95',
      'ICE 91',
    ]);
  });

  test('a backup back on the same later train costs nothing', () {
    final open = timed([s5, ice597, ic2447]);
    final branches = _branches([
      open,
      timed([s5, ice91, ic2447]),
    ], before);
    expect(_said(branches), ['ICE 91 from Berlin Hbf: back on IC 2447 (B)']);
    expect(branches.single.later, Duration.zero);
    expect(branches.single.backOn, same(open.legs.last));
  });

  test('where it could go either way, what gets in first counts', () {
    // The ICE 91 meets this trip's IC 2447, or a train of its own that is
    // there before it.
    const ice7 = Timed('ice 7', leipzig, (10, 20), dresden, (11, 30));
    final branches = _branches([
      timed([s5, ice597, ic2447]),
      timed([s5, ice91, ic2447]),
      timed([s5, ice91, ice7]),
    ], before);
    expect(_said(branches), ['ICE 91 from Berlin Hbf: -15 (BC)']);
  });

  test('a plan sharing no train is no branch, but at a tight change', () {
    final own = timed([s7, ice91, ic2447]);
    expect(_branches([a, own], before), isEmpty);

    // 22 minutes for a 3 minute walk: 18 late it is tight, 20 late missed.
    Itinerary late(int minutes) =>
        timed([s5, ice597, re50], late: {'s5': Duration(minutes: minutes)});
    expect(_branches([late(3), own], before), isEmpty);
    for (final minutes in [18, 20]) {
      final branch = _branches([late(minutes), own], before).single;
      expect(branch.ride.displayName, 'ICE 91', reason: '$minutes');
      expect(branch.place.stationName, 'Berlin Hbf');
      expect(branch.needsMissedChange, isTrue);
      expect(branch.isWorking, isTrue);
      // The plan itself: how to walk to its train here nobody has said.
      expect(branch.way.plan?.letter, 'B');
      expect(branch.plans.single.letter, 'B');
      expect(branch.later, const Duration(minutes: 10));
    }
  });

  test('of a way back on that then leaves again, only the way back on', () {
    final branches = _branches([
      timed([s5, ice597, ic2447]),
      timed([re1, ice597, re50]),
    ], before);
    // RE1 + ICE 597 + RE50 would get in sooner, but that is two swaps.
    expect(_said(branches), [
      'RE1 from Alexanderplatz: back on ICE 597 (B)',
      'RE50 from Leipzig Hbf: -10 (B)',
    ]);
    expect(ridesIn(branches.first.way.itinerary), 'RE1 ICE 597 IC 2447');
  });

  test('a plan from or to somewhere else', () {
    const re7 = Timed('re7', potsdam, (7, 40), hauptbahnhof, (8, 15));
    final branches = _branches([
      a,
      timed([re7, ice597, ic2447]),
      timed([s5, ice91]),
    ], before);
    // The way there from Potsdam is not one from here; the way on is.
    expect(_said(branches), [
      'ICE 91 from Berlin Hbf: elsewhere (C)',
      'IC 2447 from Leipzig Hbf: +10 (B)',
    ]);
    expect(branches.first.later, isNull);
  });

  test('one that can’t be taken any more says so', () {
    List<bool> working(Itinerary open, Itinerary other, DateTime now) => [
      for (final branch in _branches([open, other], now)) branch.isWorking,
    ];
    expect(working(a, b, at(8, 5)), [false, true]);
    expect(working(a, b, at(10, 15)), [false, false]);
    final noRe1 = timed([re1, ice597, ic2447], cancelled: {'re1'});
    expect(working(a, noRe1, before), [false, true]);
    // Past the break of the open journey nobody gets to Leipzig on it.
    final noS5 = timed([s5, ice597, re50], cancelled: {'s5'});
    expect(working(noS5, b, before), [true, false]);
    // Too late for the change to it.
    final late = timed(
      [s5, ice597, re50],
      late: {'ice 597': const Duration(minutes: 29)},
    );
    expect(working(late, b, before).last, isFalse);
  });

  test('off a way nobody saved, back to the plans', () {
    final plans = plansOf([a, b]);
    final shown = TripWays(plans).all[2].itinerary;
    expect(ridesIn(shown), 'S5 ICE 597 IC 2447');
    final branches = branchesOf(TripWays(plans, open: shown), now: before);
    expect(_said(branches), [
      'RE1 from Alexanderplatz: back on ICE 597 (B)',
      'RE50 from Leipzig Hbf: -10 (A)',
    ]);
    expect(branches.map((branch) => branch.way.plan?.letter), ['B', 'A']);
  });

  test('real journeys to Leipzig', () {
    final open = tripPlanA();
    final branches = _branches([
      open,
      tripPlanC(),
      tripPlanB(),
    ], open.startTime.subtract(const Duration(minutes: 30)));
    expect(branches.map((branch) => branch.ride.displayName), ['ICE 91']);
    expect(branches.single.way.plan?.letter, 'B');
    expect(branches.single.place.stationName, 'Berlin Hbf');
  });

  test('without other plans there is no branch', () {
    expect(_branches([a], before), isEmpty);
  });
}
