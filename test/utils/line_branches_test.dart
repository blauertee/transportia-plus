import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_branches.dart';
import 'package:transportia/utils/line_words.dart';
import 'package:transportia/utils/strip_lanes.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/way_on.dart';

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/trip_ways_fixture.dart';

/// Plan A, the first of [plans], on screen at [now], with the other ways.
({JourneyLine line, List<LineBranch> branches}) _open(
  List<Itinerary> plans, {
  required DateTime now,
}) {
  final List<SavedTrip> all = plansOf(plans);
  final trip = TripWays(all, open: plans.first, openAs: all.first);
  final line = JourneyLine(
    plans.first,
    now: now,
    wayOn: wayOnOf(trip, now: now),
  );
  return (line: line, branches: lineBranchesOf(line, trip));
}

/// "3> ICE 91 @4": off step 3, under the ride of step 4; "@<4" stands over it.
List<String> _placed(List<LineBranch> branches) => [
  for (final branch in branches)
    '${branch.from}> ${rideLabel(branch.ride)} '
        '@${branch.isBefore ? '<' : ''}${branch.at}'
        '${branch.boardedAt == null ? '' : ' from ${branch.boardedAt}'}',
];

/// Each step as the line has it: "told RE1", "lost S5", "on Leipzig Hbf".
List<String> _parts(JourneyLine line) => [
  for (final (i, step) in line.steps.indexed)
    '${switch (line.partOf(i)) {
      LinePart.told => 'told',
      LinePart.lost => 'lost',
      LinePart.wayOn => 'on',
    }} ${step.kind == LineStepKind.goOn
        ? 'sign'
        : step.isPlace
        ? step.kind.name
        : rideLabel(step.ride!)}',
];

void main() {
  final before = at(7, 30);
  final a = timed([s5, ice597, re50]);

  group('another way', () {
    test('stands under the ride it could take the place of', () {
      final (:line, :branches) = _open([
        a,
        timed([s5, ice91, re50]),
      ], now: before);
      expect(line.steps[2].kind, LineStepKind.change);
      expect(_placed(branches), ['2> ICE 91 @3']);
    });

    test('leaving the start later stands under the first ride', () {
      final (line: _, :branches) = _open([
        a,
        timed([re1, ice597, re50]),
      ], now: before);
      expect(_placed(branches), ['0> RE1 @1']);
      expect(branches.single.isEarlier, isFalse);
      expect(rideLabel(branches.single.way.backOn!), 'ICE 597');
    });

    test('leaving the start sooner stands above it', () {
      final (line: _, :branches) = _open([
        timed([re1, ice597, re50]),
        a,
      ], now: before);
      expect(_placed(branches), ['0> S5 @<0']);
      expect(branches.single.isEarlier, isTrue);
    });

    test('leaving a change sooner stands above the ride there', () {
      final (line: _, :branches) = _open([
        timed([s5, ice91, ic2447]),
        a,
      ], now: before);
      expect(_placed(branches), contains('2> ICE 597 @<3'));
    });

    test('nobody saved and nobody can take is left out', () {
      final now = at(9, 0);
      final (line: _, :branches) = _open([
        a,
        timed([re1, ice597, ic2447]),
      ], now: now);
      // RE1 has left: with it goes the way it makes with Plan A's RE50.
      expect(branches.every((b) => b.isWorking || b.plan != null), isTrue);
      expect(_placed(branches), contains('4> IC 2447 @5'));
    });

    test('says how much later it is there, and why it is lost', () {
      final (line: _, :branches) = _open([
        a,
        timed([s5, ice597, ic2447]),
      ], now: before);
      expect(laterWords(branches.single.way), '10m later');
      final late = _open([
        a,
        timed([s5, ice91, re50]),
      ], now: at(9, 0));
      expect(
        lostWayWords(late.branches.single.way, now: at(9, 0)),
        'left 08:55',
      );
    });

    test('says from where, when that is another station', () {
      final toOstkreuz = Timed('s3', ostkreuz, (8, 40), leipzig, (9, 50));
      final (line: _, :branches) = _open([
        a,
        timed([s5, toOstkreuz, re50]),
      ], now: before);
      expect(_placed(branches).single, endsWith('from Ostkreuz'));
    });
  });

  group('once the journey breaks', () {
    test('another plan carries on, and the rest is gone', () {
      final noIce = timed([s5, ice597, re50], cancelled: {'ice 597'});
      final (:line, :branches) = _open([
        noIce,
        timed([s5, ice91, ic2447]),
      ], now: before);
      expect(_parts(line), [
        'told setOff',
        'told S5',
        'told change',
        'lost ICE 597',
        'on sign',
        'on ICE 91',
        'on change',
        'on IC 2447',
        'on finish',
      ]);
      expect(line.fork, 2);
      expect(line.isOff, isTrue);
      expect(line.nextRide, 1);
      expect(branches, isEmpty);
    });

    test('it stands at the places both get to, with when that was', () {
      final noIce = timed([s5, ice597, re50], cancelled: {'ice 597'});
      final line = _open([
        noIce,
        timed([s5, ice91, ic2447]),
      ], now: before).line;
      expect(line.steps[6].insteadOf?.starts, at(9, 45).toUtc());
      expect(line.steps[8].insteadOf?.starts, at(11, 35).toUtc());
    });

    test('and gets back on to a later train of this one', () {
      final noS5 = timed([s5, ice597, re50], cancelled: {'s5'});
      final (:line, :branches) = _open([
        noS5,
        timed([re1, ice597, ic2447]),
      ], now: before);
      expect(_parts(line), [
        'told setOff',
        'lost S5',
        'on sign',
        'on RE1',
        'on change',
        'told ICE 597',
        'told change',
        'told RE50',
        'told finish',
      ]);
      // It holds again from there: nobody is late for it.
      expect(line.isOff, isFalse);
      expect(line.isLegLost(noS5.legs.last), isFalse);
      expect(line.isLegLost(noS5.legs.first), isTrue);
      // The other ways are those off the way there is now.
      expect(_placed(branches), ['6> IC 2447 @7']);
    });

    test('the break is named where the way on leaves before it', () {
      final halle = FixturePlace(
        'Halle(Saale)Hbf',
        51.4774,
        11.9871,
        stopId: 'halle',
      );
      final toHalle = Timed('ice 1', hauptbahnhof, (8, 30), halle, (9, 30));
      final onward = Timed('re 8', halle, (9, 40), dresden, (11, 30));
      final broken = timed([s5, toHalle, onward], cancelled: {'re 8'});
      final line = _open([
        broken,
        timed([s5, ice91, ic2447]),
      ], now: before).line;
      expect(line.fork, 2);
      expect(rideLabel(line.steps[line.lostRide!].ride!), 'RE 8');
      expect(breakWords(line), startsWith('Cancelled at Halle'));
    });

    test('nothing carries on from a place the clock is past', () {
      final broken = timed([s5, ice597, re50], cancelled: {'re50'});
      final line = _open([
        broken,
        timed([s5, ice91, ic2447]),
      ], now: at(8, 40)).line;
      // On the ICE 597 the ICE 91 is no way on, though it has yet to leave.
      expect(line.wayOn, isNull);
      expect(line.isFolded, isTrue);
    });

    test('nothing does when no plan works', () {
      final noIce = timed([s5, ice597, re50], cancelled: {'ice 597'});
      final (:line, :branches) = _open([
        noIce,
        timed([s5, ice91, ic2447]),
      ], now: at(9, 0));
      expect(line.wayOn, isNull);
      expect(_parts(line).where((part) => part.startsWith('on')), isEmpty);
      expect(branches.single.isWorking, isFalse);
    });
  });

  test('ways at one time run under each other, others share a lane', () {
    final (:line, :branches) = _open([
      a,
      timed([re1, ice597, re50]),
      timed([s5, ice597, ic2447]),
      timed([s5, ice91, ic2447]),
    ], now: before);
    final lanes = stripLanesOf(line, branches);
    final rows = {
      for (final lane in lanes) rideLabel(lane.branch.ride): lane.row,
    };
    expect(rows['RE1'], rows['IC 2447']);
    expect(rows['ICE 91'], isNot(rows['IC 2447']));
    // Only what is its own: the ICE 597 it gets back on is not.
    expect(
      lanes.firstWhere((it) => rideLabel(it.branch.ride) == 'RE1').rides.length,
      1,
    );
  });
}
