import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/trip_plans_fixture.dart';
import '../support/trip_ways_fixture.dart';

List<String> _rides(TripWays trip) => [
  for (final way in trip.all) ridesIn(way.itinerary),
];

TripWay _way(TripWays trip, String rides) =>
    trip.all.singleWhere((way) => ridesIn(way.itinerary) == rides);

void main() {
  final a = timed([s5, ice597, re50]);
  final b = timed([re1, ice597, ic2447]);

  test('two plans on one train make four ways', () {
    final plans = plansOf([a, b]);
    final trip = TripWays(plans);

    expect(_rides(trip), [
      'S5 ICE 597 RE50',
      'RE1 ICE 597 IC 2447',
      'S5 ICE 597 IC 2447',
      'RE1 ICE 597 RE50',
    ]);
    expect(trip.all.map((way) => way.plan?.id), [
      plans[0].id,
      plans[1].id,
      null,
      null,
    ]);
    expect(trip.all.map(wayInWords), [
      null,
      null,
      'Plan A to ICE 597, then Plan B',
      'Plan B to ICE 597, then Plan A',
    ]);
  });

  test('a way is a whole journey, with the walks its plans had', () {
    final way = _way(TripWays(plansOf([a, b])), 'RE1 ICE 597 RE50').itinerary;

    expect(way.startTime, b.startTime);
    expect(way.endTime, a.endTime);
    expect(way.duration, const Duration(minutes: 205).inSeconds);
    expect(way.transfers, 2);
    expect(way.id, isNull);
    expect(way.hasBareChange, isFalse);
    expect(everyChangeFits(way), isTrue);
    // It can be saved, and is read back as it is shown.
    final saved = SavedTrip.fromItinerary(itinerary: way);
    expect(ridesIn(saved.itinerary), 'RE1 ICE 597 RE50');
    expect(saved.itinerary.endTime, a.endTime);
  });

  test('a way already saved is that plan, not another', () {
    final plans = plansOf([
      a,
      b,
      timed([re1, ice597, re50]),
    ]);
    final trip = TripWays(plans);

    expect(trip.all, hasLength(4));
    expect(_way(trip, 'RE1 ICE 597 RE50').plan?.letter, 'C');
    expect(trip.all.where((way) => !way.isSaved), hasLength(1));
  });

  test('with two shared trains the choices multiply', () {
    const ice12 = Timed('ice 12', leipzig, (10, 10), erfurt, (10, 55));
    const rb3 = Timed('rb3', erfurt, (11, 10), dresden, (12, 40));
    const re7 = Timed('re7', erfurt, (11, 20), dresden, (12, 45));
    const re2 = Timed('re2', hauptbahnhof, (8, 40), leipzig, (10, 0));
    // Two ways to the S-Bahn's train, two trains to Leipzig, two on.
    final trip = TripWays(
      plansOf([
        timed([s5, ice597, ice12, rb3]),
        timed([re1, ice597, ice12, re7]),
        timed([re1, re2, ice12, rb3]),
      ]),
    );

    expect(_rides(trip).toSet(), {
      for (final to in ['S5 ICE 597', 'RE1 ICE 597', 'RE1 RE2'])
        for (final on in ['RB3', 'RE7']) '$to ICE 12 $on',
    });
    expect(_rides(trip), hasLength(6));
    expect(
      wayInWords(_way(trip, 'RE1 RE2 ICE 12 RE7')),
      'Plan C to ICE 12, then Plan B',
    );
  });

  test('a way can change plan twice', () {
    const ice12 = Timed('ice 12', leipzig, (10, 10), erfurt, (10, 55));
    const re2 = Timed('re2', hauptbahnhof, (8, 40), leipzig, (10, 0));
    const rb3 = Timed('rb3', erfurt, (11, 10), dresden, (12, 40));
    const re7 = Timed('re7', erfurt, (11, 20), dresden, (12, 45));
    // A shares a train with B only, and B another with C.
    final trip = TripWays(
      plansOf([
        a,
        timed([re1, ice597, ice12, rb3]),
        timed([s7, re2, ice12, re7]),
      ]),
    );

    // Three ways to the ICE 12 and two on; two to the RE50.
    expect(trip.all, hasLength(8));
    final way = _way(trip, 'S5 ICE 597 ICE 12 RE7');
    expect(way.parts.map((part) => part.plan?.letter), ['A', 'B', 'C']);
    expect(
      wayInWords(way),
      'Plan A to ICE 597, then Plan B to ICE 12, then Plan C',
    );
    expect(way.itinerary.endTime, at(12, 45).toUtc());
    expect(everyChangeFits(way.itinerary), isTrue);
  });

  test('of very many, the plans and the simplest ways are kept', () {
    // Five ways to each of three trains in a row, all on one another's.
    final hops = [
      (alexanderplatz, hauptbahnhof, 8),
      (hauptbahnhof, leipzig, 10),
      (leipzig, erfurt, 12),
      (erfurt, dresden, 14),
    ];
    Itinerary plan(int n) => timed([
      for (final (i, (from, to, hour)) in hops.indexed) ...[
        Timed('own $n $i', from, (hour, n), to, (hour, 20 + n)),
        if (i + 1 < hops.length)
          Timed('all $i', to, (hour, 40), hops[i + 1].$1, (hour, 41)),
      ],
    ]);
    final plans = plansOf([for (var n = 0; n < 6; n++) plan(n)]);
    final clock = Stopwatch()..start();
    final trip = TripWays(plans);
    // ignore: avoid_print
    print('${trip.all.length} ways in ${clock.elapsedMilliseconds} ms');

    // 6^4 = 1296 would be all.
    expect(trip.all.length, greaterThanOrEqualTo(kMaxTripWays));
    expect(trip.all.length, lessThan(kMaxTripWays * 2));
    expect(trip.all.take(6).map((way) => way.plan?.letter), [
      ...'ABCDEF'.split(''),
    ]);
    // Changing plan once comes before changing twice: 3 trains, 6 × 5 pairs.
    expect(
      trip.all.skip(6).take(90).every((way) => way.parts.length == 2),
      isTrue,
    );
  });

  test('plans with no train in common only make themselves', () {
    final trip = TripWays(
      plansOf([
        a,
        timed([s7, ice91, ic2447]),
      ]),
    );
    expect(trip.all.every((way) => way.isSaved), isTrue);
  });

  test('one plan, or none, or a walk, is no more than it is', () {
    expect(TripWays(plansOf([a])).all.single.plan?.letter, 'A');
    expect(TripWays(const []).all, isEmpty);
    final walk = Itinerary.fromJson({
      ...a.sourceJson!,
      'legs': [(a.sourceJson!['legs'] as List)[1]],
    });
    expect(TripWays(plansOf([a, walk])).all, hasLength(2));
  });

  test('the shared train is boarded where that way gets to it', () {
    const suedkreuz = FixturePlace(
      'Berlin Südkreuz',
      52.4757,
      13.3656,
      stopId: 'suedkreuz',
    );
    const s2 = Timed('s2', alexanderplatz, (8, 12), suedkreuz, (8, 30));
    const fromHbf = Timed(
      'ice 597',
      hauptbahnhof,
      (8, 30),
      leipzig,
      (9, 45),
      calls: {suedkreuz: (8, 37)},
    );
    const fromSuedkreuz = Timed(
      'ice 597',
      suedkreuz,
      (8, 37),
      leipzig,
      (9, 45),
    );
    final trip = TripWays(
      plansOf([
        timed([s5, fromHbf, re50]),
        timed([s2, fromSuedkreuz, ic2447]),
      ]),
    );

    expect(_rides(trip).skip(2), ['S5 ICE 597 IC 2447', 'S2 ICE 597 RE50']);
    Leg ice(String rides) => _way(trip, rides).rides[1];
    expect(ice('S5 ICE 597 IC 2447').from.name, 'Berlin Hauptbahnhof');
    expect(ice('S2 ICE 597 RE50').from.name, 'Berlin Südkreuz');
  });

  group('a plan getting off the shared train sooner', () {
    const past = Timed(
      'ice 597',
      hauptbahnhof,
      (8, 30),
      erfurt,
      (10, 30),
      calls: {leipzig: (9, 45)},
    );
    const rb3 = Timed('rb3', erfurt, (10, 50), dresden, (12, 40));
    final far = timed([re1, past, rb3]);

    test('is gone on with at its own stop, and the other past it', () {
      final trip = TripWays(plansOf([a, far]));

      expect(_rides(trip).skip(2), ['S5 ICE 597 RB3', 'RE1 ICE 597 RE50']);
      final on = _way(trip, 'S5 ICE 597 RB3').rides[1];
      expect(on.from.name, 'Berlin Hauptbahnhof');
      expect(on.to.name, 'Erfurt Hbf');
      final off = _way(trip, 'RE1 ICE 597 RE50');
      expect(off.rides[1].to.name, 'Leipzig Hbf');
      expect(off.itinerary.sourceJson, isNotNull);
      expect(off.itinerary.endTime, a.endTime);
    });

    test('has no way on for one that boards after it', () {
      const halle = FixturePlace('Halle', 51.4775, 11.9871, stopId: 'halle');
      const later = Timed('ice 597', halle, (10, 0), erfurt, (10, 30));
      const re8 = Timed('re8', alexanderplatz, (7, 30), halle, (9, 50));
      final trip = TripWays(
        plansOf([
          a,
          timed([re8, later, rb3]),
        ]),
      );
      expect(trip.all, hasLength(2));
    });
  });

  test('ways start and end where their plans do', () {
    final home = alexanderplatz.north(400, 'Home');
    final trip = TripWays(
      plansOf([
        timed([s5, ice597], start: home),
        b,
      ]),
    );

    // From home on to Dresden, and by the RE1 only as far as Leipzig.
    final further = _way(trip, 'S5 ICE 597 IC 2447');
    expect(further.itinerary.legs.first.fromName, 'START');
    expect(further.endsWith(trip.all[1]), isTrue);
    expect(further.endsWith(trip.all[0]), isFalse);
    expect(_way(trip, 'RE1 ICE 597').endsWith(trip.all[0]), isTrue);
  });

  group('one train runs one way:', () {
    const late = {'ice 597': Duration(minutes: 12)};

    test('as the open journey has it, before the plan checked last', () {
      final plans = plansOf([a, b]);
      final open = timed([s5, ice597, re50], late: late);
      final trip = TripWays(plans, open: open, openAs: plans[0]);

      expect(trip.open!.itinerary, same(open));
      expect(trip.all.first, same(trip.open));
      final way = _way(trip, 'S5 ICE 597 IC 2447').itinerary;
      final ice = way.legs.indexWhere((leg) => leg.tripId == 'ice 597');
      expect(way.legs[ice].endTime, at(9, 57).toUtc());
      // The walk after it moves with it, and so does what is said of the
      // change.
      expect(way.legs[ice + 1].startTime, at(9, 57).toUtc());
      expect(way.legs[ice + 1].from.arrival, at(9, 57).toUtc());
      expect(way.legs[ice + 1].endTime, at(10, 0).toUtc());
      expect(PlanBreak.of(way), isNull);
    });

    test('else as the plan checked last has it', () {
      final [first, second] = plansOf([a, b]);
      final checked = second.withLiveItinerary(
        timed([re1, ice597, ic2447], late: late),
        at: DateTime.utc(2030, 6, 1, 5),
      );
      final trip = TripWays([first, checked]);
      for (final way in trip.all) {
        expect(way.rides[1].endTime, at(9, 57).toUtc());
      }
      // Which is a missed change for the plan not checked since.
      expect(PlanBreak.of(trip.all.first.itinerary)?.along, 5);
    });
  });

  test('a delay is offered all the same, and saved as it was planned', () {
    // RE1 leaves late, and the change to the train is lost.
    final late = timed(
      [re1, ice597, ic2447],
      late: {'re1': const Duration(minutes: 10)},
    );
    final trip = TripWays(plansOf([a, late]));
    final way = _way(trip, 'RE1 ICE 597 RE50').itinerary;
    expect(PlanBreak.of(way), isNotNull);

    // The id a saved connection is known by goes by the planned departure.
    // A plan saved before the delay keeps it across refreshes.
    final planned = b.withLegs(late.legs);
    final onTime = TripWays(plansOf([a, planned]));
    expect(
      SavedTrip.idOf(_way(onTime, 'RE1 ICE 597 RE50').itinerary),
      SavedTrip.idOf(
        _way(TripWays(plansOf([a, b])), 'RE1 ICE 597 RE50').itinerary,
      ),
    );
  });

  test('a way nobody saved is found again once it is open', () {
    final plans = plansOf([a, b]);
    final shown = _way(TripWays(plans), 'S5 ICE 597 IC 2447').itinerary;
    final trip = TripWays(plans, open: shown);

    expect(trip.all, hasLength(4));
    expect(trip.open!.itinerary, same(shown));
    expect(trip.open!.plan, isNull);
    expect(trip.open!.parts.map((part) => part.plan?.letter), ['A', 'B']);
  });

  test('a journey of no plan can be open too', () {
    final trip = TripWays(plansOf([a, b]), open: timed([s7, ice597, re50]));
    expect(trip.open!.plan, isNull);
    expect(_rides(trip), contains('S7 ICE 597 IC 2447'));
    expect(wayInWords(_way(trip, 'S7 ICE 597 IC 2447')), isNull);
  });

  test('real journeys to Leipzig', () {
    final trip = TripWays(
      plansOf([tripPlanA(), tripPlanB(), tripPlanC(), tripPlanU5()]),
    );
    // C is A's S5 with the U5 plan's ICE 91: all they make is there.
    expect(trip.all, hasLength(4));
  });

  test('a break after which nothing is left has no parting', () {
    final trip = TripWays(plansOf([a, b]));
    final [first, second, third, fourth] = trip.all;
    expect(partingOf(first, third)?.ride.tripId, 'ic 2447');
    expect(partingOf(first, second), isNull);
    expect(partingOf(first, fourth), isNull);
    expect(partingOf(first, first), isNull);
  });
}
