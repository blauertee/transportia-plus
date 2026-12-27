import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';

import 'support/evening_plans_fixture.dart' show leipzig;
import 'support/journey_fixtures.dart';
import 'support/trip_ways_fixture.dart';

/// The ways of [plans] with the first one open that still work at [now].
List<WorkingWay> _working(List<Itinerary> plans, DateTime now) {
  return waysThatStillWork(_trip(plans), now: now);
}

TripWays _trip(List<Itinerary> plans) {
  final all = plansOf(plans);
  return TripWays(all, open: plans.first, openAs: all.first);
}

List<String> _rides(List<WorkingWay> working) => [
  for (final option in working) ridesIn(option.way.itinerary),
];

void main() {
  final before = at(7, 30);
  final onTheIce = at(9, 0);
  final a = timed([s5, ice597, re50]);
  final b = timed([re1, ice597, ic2447]);
  final noS5 = timed([s5, ice597, re50], cancelled: {'s5'});
  final noRe50 = timed([s5, ice597, re50], cancelled: {'re50'});

  test('S5 cancelled, RE1 gets to the same ICE: still there at 11:35', () {
    expect(_rides(_working([noS5, b], before)), [
      'RE1 ICE 597 RE50',
      'RE1 ICE 597 IC 2447',
    ]);
    final soonest = soonestArrival(_trip([noS5, b]), now: before)!;
    expect(soonest.arrives, at(11, 35).toUtc());
    expect(soonest.way.plan, isNull);
    expect(soonest.isFromStart, isTrue);
    expect(soonest.keepsArrivalOf(noS5), isTrue);
    expect(
      stillMadeMessage(soonest),
      'With Plan B to ICE 597, then Plan A, you arrive at 11:35.',
    );
    // Alone, Plan B gets in ten minutes later.
    final plans = plansOf([noS5, b]);
    final alone = plansThatStillWork(noS5, plans.skip(1), now: before);
    expect(
      soonestArriving(alone, base: plans.first)?.plan.arrivalTime,
      at(11, 45).toUtc(),
    );
  });

  test('also when no other plan works by itself', () {
    final noIc = timed([re1, ice597, ic2447], cancelled: {'ic 2447'});
    final plans = plansOf([noS5, noIc]);
    expect(plansThatStillWork(noS5, plans.skip(1), now: before), isEmpty);
    expect(_rides(_working([noS5, noIc], before)), ['RE1 ICE 597 RE50']);
  });

  test('once RE1 has left, nothing does', () {
    expect(_working([noS5, b], at(8, 10)), isEmpty);
    // The S5 never took the rider anywhere, so they are still at the start.
    expect(_working([noS5, b], at(8, 9)), hasLength(2));
    expect(soonestArrival(_trip([noS5, b]), now: at(8, 10)), isNull);
    expect(stillMadeMessage(null), isNull);
  });

  test('too late for the shared train, the way to it does not work', () {
    final lateRe1 = timed(
      [re1, ice597, ic2447],
      late: {'re1': const Duration(minutes: 8)},
    );
    expect(_working([noS5, lateRe1], before), isEmpty);
  });

  test('on the way, the ways on from where the rider gets off', () {
    final noRe1 = timed([re1, ice597, ic2447], cancelled: {'re1'});
    final working = _working([noRe50, noRe1], onTheIce);
    // Both that end so: Plan A's way there, and Plan B from Leipzig on.
    expect(working.map((w) => w.arrives).toSet(), {at(11, 45).toUtc()});
    // The saved one says it.
    expect(working.first.way.plan?.letter, 'B');
    expect(working.first.isFromStart, isFalse);
    expect(working.first.leavesFrom(noRe50), noRe50.startTime);
    expect(stillMadeMessage(working.first), isNull);
  });

  test('an unbroken open journey is among them', () {
    final working = _working([a, b], before);
    expect(_rides(working).first, 'S5 ICE 597 RE50');
    expect(working, hasLength(4));
    expect(working.first.keepsArrivalOf(a), isFalse);
  });

  test('a backup is combined past the break', () {
    // ICE 597 cancelled: C's ICE 91, and then B's or C's way on.
    final open = timed([s5, ice597, re50], cancelled: {'ice 597'});
    const re3 = Timed('re3', leipzig, (10, 30), dresden, (12, 20));
    final c = timed([re1, ice91, re3]);
    const ice95 = Timed('ice 95', hauptbahnhof, (9, 30), leipzig, (10, 8));
    final d = timed([s7, ice91, ic2447]);
    final e = timed([re1, ice95, ic2447]);
    // Off the S5 at Berlin Hbf, and on with either plan's ICE.
    final trip = _trip([open, c, d, e]);
    for (final now in [at(8, 4), at(8, 40), at(8, 55), at(9, 29)]) {
      final soonest = soonestArrival(trip, now: now)!;
      expect(soonest.isFromStart, isFalse);
      expect(soonest.arrives, at(11, 45).toUtc());
    }
    expect(soonestArrival(trip, now: at(9, 30)), isNull);
  });

  test('no plan works that is not among the ways, nor any sooner', () {
    for (final late in [0, 5, 9, 14, 30]) {
      for (final cancelled in [
        <String>{},
        for (final id in ['s5', 're1', 'ice 597', 're50', 'ic 2447']) {id},
      ]) {
        final journeys = [
          for (final rides in [
            [s5, ice597, re50],
            [re1, ice597, ic2447],
            [re1, ice91, ic2447],
          ])
            timed(
              rides,
              cancelled: cancelled,
              late: {'ice 597': Duration(minutes: late)},
            ),
        ];
        final saved = plansOf(journeys);
        for (final now in [before, at(8, 5), at(8, 12), onTheIce, at(10, 0)]) {
          final plans = plansThatStillWork(
            journeys.first,
            saved.skip(1),
            now: now,
          );
          final ways = _working(journeys, now);
          final reason = '$late min late, $cancelled cancelled, at $now';
          expect(
            ways.map((w) => w.way.plan?.id).toSet(),
            containsAll(plans.map((option) => option.plan.id)),
            reason: reason,
          );
          final alone = soonestArriving(plans, base: saved.first);
          if (alone == null) continue;
          expect(
            ways.first.arrives.isAfter(alone.plan.arrivalTime),
            isFalse,
            reason: reason,
          );
        }
      }
    }
  });

  test('a way ending somewhere else makes no arrival', () {
    final toLeipzig = timed([re1, ice597]);
    final trip = _trip([noRe50, toLeipzig]);
    expect(soonestArrival(trip, now: before), isNull);
    expect(waysThatStillWork(trip, now: before), isNotEmpty);
  });

  test('a ride both take runs as the open plan has it', () {
    // Plan B was checked before the ICE got late: its IC is lost too.
    final open = timed(
      [s5, ice597, re50],
      late: {'ice 597': const Duration(minutes: 40)},
    );
    final plans = plansOf([open, b]);
    expect(plansThatStillWork(open, plans.skip(1), now: before), isEmpty);
    expect(
      whyNoLongerWorks(open, plans[1], now: before),
      'Its change at Leipzig Hbf will likely be missed',
    );
    expect(_working([open, b], before), isEmpty);
  });
}
