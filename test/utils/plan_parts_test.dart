import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/plan_parts.dart';

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/trip_ways_fixture.dart';

String _names(List<Leg> rides) =>
    rides.map((ride) => ride.displayName).join(' ');

/// Each section by what stays there, then "| B: RE1 -> S5 ICE 597 IC 2447" for
/// what only the plan has and what is left without it.
List<String> _said(PlanRemoval removal) => [
  for (final section in removal.sections)
    [
      switch (section) {
        TripSection(:final walkMinutes?) => 'walk $walkMinutes',
        TripSection(stays: []) => 'nothing',
        TripSection(:final stays) => _names(stays),
      },
      for (final way in section.alsoStays)
        '+ ${way.letter} ${_names(way.rides)}',
      if (section.own case OwnPart(:final way, :final left))
        '| ${way.rides.isEmpty ? 'walk ${way.walkMinutes}' : _names(way.rides)}'
            ' -> ${left == null ? 'only with all' : ridesIn(left.itinerary)}',
    ].join(' '),
];

/// Taking plan number [index] out of the trip of [journeys].
PlanRemoval _without(int index, List<Itinerary> journeys) {
  final plans = plansOf(journeys);
  return PlanRemoval.of(plans, plans[index]);
}

const _suedkreuz = FixturePlace(
  'Berlin Südkreuz',
  52.4755,
  13.3655,
  stopId: 'suedkreuz',
);
const _wittenberg = FixturePlace(
  'Lutherstadt Wittenberg Hbf',
  51.8676,
  12.6620,
  stopId: 'wittenberg',
);

void main() {
  final a = timed([s5, ice597, re50]);
  final b = timed([re1, ice597, ic2447]);

  group('of its own a plan has', () {
    test('both sides of a shared train', () {
      final removal = _without(1, [a, b]);
      expect(removal.asks, isTrue);
      expect(_said(removal), [
        'S5 | RE1 -> S5 ICE 597 IC 2447',
        'ICE 597',
        'RE50 | IC 2447 -> RE1 ICE 597 RE50',
      ]);
      expect(removal.sections.map((it) => it.from), [
        'Alexanderplatz',
        'Berlin Hauptbahnhof',
        'Leipzig Hbf',
      ]);
      expect(removal.sections.last.to, 'Dresden Hbf');
      expect(removal.arrives!.shown, a.endTime);
      final on = removal.parts.last.way;
      expect(on.arrives!.at, b.endTime);
      expect(on.later, const Duration(minutes: 10));
      expect(removal.parts.first.way.arrives, isNull);
    });

    test('one side, which goes without a question', () {
      final c = timed([re1, ice597, re50]);
      final removal = _without(1, [a, b, c]);
      expect(removal.asks, isFalse);
      expect(removal.parts.single.way.rides.single.displayName, 'IC 2447');
      expect(_without(0, [a, b, c]).asks, isFalse);
    });

    test('nothing, being put together from others', () {
      final all = [
        a,
        b,
        timed([s5, ice597, ic2447]),
        timed([re1, ice597, re50]),
      ];
      for (var i = 0; i < all.length; i++) {
        final removal = _without(i, all);
        expect(removal.parts, isEmpty);
        expect(removal.asks, isFalse);
      }
    });

    test('all of it, sharing no train', () {
      const re2 = Timed('re2', hauptbahnhof, (8, 40), leipzig, (10, 0));
      final removal = _without(1, [
        a,
        timed([re1, re2, ic2447]),
      ]);
      expect(removal.sections, isEmpty);
      expect(removal.asks, isFalse);
    });

    test('three parts around two shared trains', () {
      const ice12 = Timed('ice 12', dresden, (12, 0), erfurt, (13, 55));
      const rb3 = Timed('rb3', erfurt, (14, 10), leipzig, (15, 40));
      const re7 = Timed('re7', erfurt, (14, 20), leipzig, (15, 45));
      final removal = _without(1, [
        timed([s5, ice597, re50, ice12, rb3]),
        timed([re1, ice597, ic2447, ice12, re7]),
      ]);
      expect(_said(removal), [
        'S5 | RE1 -> S5 ICE 597 IC 2447 ICE 12 RE7',
        'ICE 597',
        'RE50 | IC 2447 -> RE1 ICE 597 RE50 ICE 12 RE7',
        'ICE 12',
        'RB3 | RE7 -> RE1 ICE 597 IC 2447 ICE 12 RB3',
      ]);
    });

    test('a part of several rides, which go together', () {
      const u5 = Timed('u5', alexanderplatz, (7, 50), ostkreuz, (7, 57));
      const m41 = Timed('m41', ostkreuz, (8, 2), hauptbahnhof, (8, 21));
      final removal = _without(1, [
        a,
        timed([u5, m41, ice597, ic2447]),
      ]);
      expect(_said(removal).first, 'S5 | U5 M41 -> S5 ICE 597 IC 2447');
    });
  });

  test('Plan A has parts of its own as any other', () {
    expect(_said(_without(0, [a, b])), [
      'RE1 | S5 -> RE1 ICE 597 RE50',
      'ICE 597',
      'IC 2447 | RE50 -> S5 ICE 597 IC 2447',
    ]);
  });

  group('with a third plan', () {
    test('the first other one that has a side takes its place', () {
      final c = timed([s7, ice597, re50]);
      expect(_said(_without(1, [a, b, c])), [
        'S5 + C S7 | RE1 -> S5 ICE 597 IC 2447',
        'ICE 597',
        'RE50 | IC 2447 -> RE1 ICE 597 RE50',
      ]);
      // In the order of the letters, whichever was taken out.
      expect(
        _said(_without(0, [c, a, b])).first,
        startsWith('S5 + C RE1 | S7'),
      );
    });

    test('each side can come from another', () {
      const re2 = Timed('re2', hauptbahnhof, (8, 40), leipzig, (10, 0));
      const ice12 = Timed('ice 12', leipzig, (10, 10), erfurt, (10, 55));
      const rb3 = Timed('rb3', erfurt, (11, 10), dresden, (12, 40));
      const re7 = Timed('re7', erfurt, (11, 20), dresden, (12, 45));
      final removal = _without(1, [
        a,
        timed([re1, ice597, ice12, rb3]),
        timed([s7, re2, ice12, re7]),
      ]);
      // The ICE 597 and the ICE 12 are shared, and only Plan B changes from one
      // to the other: that is no ride, and not to be taken away by itself.
      expect(removal.parts.map((part) => part.canGo), [true, false, true]);
      expect(
        [
          for (final part in removal.parts) ?part.left,
        ].map((way) => ridesIn(way.itinerary)),
        ['S5 ICE 597 ICE 12 RB3', 'RE1 ICE 597 ICE 12 RE7'],
      );
    });

    test('one that shares nothing stays out of it', () {
      const re2 = Timed('re2', alexanderplatz, (8, 40), dresden, (12, 0));
      final removal = _without(1, [
        timed([re2]),
        b,
        a,
      ]);
      expect(_said(removal).first, 'S5 | RE1 -> S5 ICE 597 IC 2447');
    });
  });

  group('a walk', () {
    final onFoot = timed([ice597, ic2447], start: alexanderplatz);

    test('is no part to take away by itself', () {
      final removal = _without(1, [a, onFoot]);
      expect(removal.asks, isTrue);
      expect(_said(removal), [
        'S5 | walk 5 -> only with all',
        'ICE 597',
        'RE50 | IC 2447 -> ICE 597 RE50',
      ]);
    });

    test('stays where a ride beside it goes', () {
      final removal = _without(0, [a, onFoot]);
      expect(_said(removal).first, 'walk 5 | S5 -> ICE 597 RE50');
    });

    test('alone is a plan without parts', () {
      final walk = underOwnSteam(
        alexanderplatz,
        hauptbahnhof,
        leaves: at(8, 0),
        minutes: 40,
      );
      expect(_without(1, [a, walk]).asks, isFalse);
      expect(_without(0, [a, walk]).asks, isFalse);
    });
  });

  group('ends that are not the same', () {
    // Plan A gets to Leipzig and is there.
    final toLeipzig = timed([s5, ice597]);

    test('the way on goes, and the plan ends where the other does', () {
      final removal = _without(1, [toLeipzig, b]);
      expect(_said(removal), [
        'S5 | RE1 -> S5 ICE 597 IC 2447',
        'ICE 597',
        'nothing | IC 2447 -> RE1 ICE 597',
      ]);
      expect(removal.sections.last.to, 'Dresden Hbf');
      expect(removal.arrives, isNull);
      expect(removal.parts.last.way.later, isNull);
      final left = removal.parts.last;
      final saved = planWithout(left, removal.plan, left.left!.itinerary);
      expect((saved.fromName, saved.toName), ('Alexanderplatz', 'Leipzig Hbf'));
    });

    test('a plan that ends sooner has its end to itself', () {
      final removal = _without(0, [toLeipzig, b]);
      expect(removal.parts.map((part) => part.canGo), [true, false]);
      expect(removal.asks, isTrue);
    });

    test('another plan going to the same place is taken first', () {
      final removal = _without(1, [toLeipzig, b, a]);
      expect(_said(removal).last, 'RE50 | IC 2447 -> RE1 ICE 597 RE50');
    });
  });

  group('the shared train left at another station', () {
    const _toWittenberg = Timed(
      'ice 597',
      hauptbahnhof,
      (8, 30),
      _wittenberg,
      (9, 5),
    );
    const _all = Timed(
      'ice 597',
      hauptbahnhof,
      (8, 30),
      leipzig,
      (9, 45),
      calls: {_wittenberg: (9, 5)},
    );
    const re4 = Timed('re4', _wittenberg, (9, 20), dresden, (11, 50));

    test('is gone on with there', () {
      final removal = _without(1, [
        timed([s5, _toWittenberg, re4]),
        timed([re1, _all, ic2447]),
      ]);
      expect(_said(removal), [
        'S5 | RE1 -> S5 ICE 597 IC 2447',
        'ICE 597',
        'RE4 | IC 2447 -> RE1 ICE 597 RE4',
      ]);
      expect(removal.sections.last.from, 'Lutherstadt Wittenberg Hbf');
      expect(removal.parts.last.way.from, 'Leipzig Hbf');
      final left = removal.parts.last.left!.itinerary;
      expect(
        left.legs.where((leg) => leg.isRide).elementAt(1).toName,
        'Lutherstadt Wittenberg Hbf',
      );
    });

    test('is not offered where its stops there are not known', () {
      final removal = _without(0, [
        timed([s5, _toWittenberg, re4]),
        timed([
          re1,
          const Timed('ice 597', _wittenberg, (9, 5), leipzig, (9, 45)),
          ic2447,
        ]),
      ]);
      // They are never on that train at one time: nothing is shared.
      expect(removal.sections, isEmpty);
    });
  });

  test('boarded somewhere else, the way that stays says where', () {
    final removal = _without(1, [
      timed([
        const Timed('s25', alexanderplatz, (8, 0), _suedkreuz, (8, 20)),
        const Timed('ice 597', _suedkreuz, (8, 37), leipzig, (9, 45)),
        re50,
      ]),
      b,
    ]);
    expect(removal.sections.first.to, 'Berlin Südkreuz');
    expect(removal.parts.first.way.to, 'Berlin Hauptbahnhof');
    expect(_said(removal).first, 'S25 | RE1 -> S25 ICE 597 IC 2447');
  });

  test('what leaves a change with no time is not offered', () {
    // Plan A gets to the station after the ICE has left it, and boards it
    // further on.
    const s9 = Timed('s9', alexanderplatz, (8, 20), _suedkreuz, (8, 36));
    final removal = _without(1, [
      timed([
        s9,
        const Timed('ice 597', _suedkreuz, (8, 37), leipzig, (9, 45)),
        re50,
      ], walk: Duration.zero),
      timed([
        re1,
        ice597,
        const Timed('ic 2447', leipzig, (9, 46), dresden, (11, 10)),
      ], walk: Duration.zero),
    ]);
    expect(removal.parts.map((part) => part.canGo), [true, true]);

    final tight = _without(0, [
      timed([s5, ice597, re50]),
      timed([
        re1,
        ice597,
        const Timed('ic 2447', leipzig, (9, 47), dresden, (11, 10)),
      ], walk: const Duration(minutes: 3)),
    ]);
    // The IC leaves two minutes after the ICE gets in, a walk of three.
    expect(tight.parts.map((part) => part.canGo), [true, false]);
    expect(tight.asks, isTrue);
  });

  test('two feeds have one station by other ids and names', () {
    const s5Vbb = Timed('s5', alexanderplatz, (8, 0), hbfOfSBahn, (8, 8));
    const re1Delfi = Timed(
      're1',
      alexanderplatz,
      (8, 10),
      hbfOfTrains,
      (8, 20),
    );
    const iceVbb = Timed('ice 597', hbfOfSBahn, (8, 30), leipzig, (9, 45));
    const iceDelfi = Timed('ice 597', hbfOfTrains, (8, 30), leipzig, (9, 45));
    expect(
      _said(
        _without(1, [
          timed([s5Vbb, iceVbb, re50]),
          timed([re1Delfi, iceDelfi, ic2447]),
        ]),
      ),
      [
        'S5 | RE1 -> S5 ICE 597 IC 2447',
        'ICE 597',
        'RE50 | IC 2447 -> RE1 ICE 597 RE50',
      ],
    );
    // Starting right with that train, both go to it the same way.
    expect(
      _without(1, [
        timed([iceVbb, re50]),
        timed([iceDelfi, ic2447]),
      ]).parts,
      hasLength(1),
    );
  });

  test('one train by the ids of two feeds is two, as on the itinerary', () {
    const other = Timed('597 delfi', hauptbahnhof, (8, 30), leipzig, (9, 45));
    final removal = _without(1, [
      a,
      timed([re1, other, ic2447]),
    ]);
    expect(removal.sections, isEmpty);
    expect(removal.asks, isFalse);
  });

  test('over midnight', () {
    const night = Timed('nj 40421', hauptbahnhof, (23, 30), leipzig, (24, 50));
    const s1 = Timed('s1', alexanderplatz, (23, 0), hauptbahnhof, (23, 8));
    const s2 = Timed('s2', alexanderplatz, (23, 5), hauptbahnhof, (23, 13));
    const re8 = Timed('re8', leipzig, (25, 5), dresden, (26, 40));
    const re9 = Timed('re9', leipzig, (25, 20), dresden, (26, 55));
    final removal = _without(1, [
      timed([s1, night, re8]),
      timed([s2, night, re9]),
    ]);
    expect(_said(removal), [
      'S1 | S2 -> S1 NJ 40421 RE9',
      'NJ 40421',
      'RE8 | RE9 -> S2 NJ 40421 RE8',
    ]);
    expect(removal.parts.last.way.later, const Duration(minutes: 15));
  });

  group('the plan without a part', () {
    test('keeps what was joined on to it and is still in it', () {
      final plans = plansOf([a, b]);
      final early = SavedTrip.idOf(timed([re1, ice597]))!;
      final late = SavedTrip.idOf(timed([ice597, ic2447]))!;
      final joined = SavedTrip.fromItinerary(
        itinerary: b,
        parts: [early, late],
      ).asPlan(group: 'trip', letter: 'B').takingAnyway('ic 2447');
      final removal = PlanRemoval.of([plans.first, joined], joined);
      SavedTrip without(OwnPart part) =>
          planWithout(part, joined, part.left!.itinerary);

      final withoutRe1 = without(removal.parts.first);
      expect(ridesIn(withoutRe1.itinerary), 'S5 ICE 597 IC 2447');
      expect(withoutRe1.parts, [late]);
      expect(withoutRe1.takenAnyway, 'ic 2447');
      final withoutIc = without(removal.parts.last);
      expect(withoutIc.parts, [early]);
      expect(withoutIc.takenAnyway, isNull);
    });
  });
}
