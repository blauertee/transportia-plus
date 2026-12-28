import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/plan_names.dart';
import 'package:transportia/utils/time_utils.dart';

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/phone_zone.dart';
import '../support/trip_plans_fixture.dart';
import '../support/trip_ways_fixture.dart';

List<String?> _names(List<Itinerary> plans) => [
  for (final name in planNames(plans)) name?.text,
];

List<Itinerary> _found(String fixture) => [
  for (final json
      in (jsonDecode(
                File(
                  'test/fixtures/transitous/$fixture.json',
                ).readAsStringSync(),
              )
              as Map<String, dynamic>)['itineraries']
          as List)
    Itinerary.fromJson(json as Map<String, dynamic>),
];

/// The ride called [name], as a plan is named by it: with its planned
/// departure on the clock here.
String _timed(Itinerary plan, String name) {
  final ride = plan.legs.firstWhere((leg) => leg.displayName == name);
  return '$name ${formatTime(ride.scheduledStartTime, tz: ride.from.tz)}';
}

void main() {
  usePhoneZoneHere('Europe/Berlin');

  final a = timed([s5, ice597, re50]);
  final b = timed([re1, ice597, ic2447]);

  test('the longest ride only that plan has, when it leaves', () {
    expect(_names([a, b]), ['RE50 09:55', 'IC 2447 10:15']);
    final (first, second, third) = (tripPlanA(), tripPlanB(), tripPlanC());
    expect(_names([first, second, third]), [
      _timed(first, 'ICE 597'),
      _timed(second, 'ICE 373'),
      _timed(third, 'ICE 91'),
    ]);
  });

  test('only a name that says no more than a line needs its icon', () {
    for (final (line, isUnclear) in [
      ('4', true),
      ('12e', true),
      ('d', true),
      ('s3', false),
      ('m10', false),
      ('ice 91', false),
    ]) {
      final other = Timed(line, hauptbahnhof, (8, 55), leipzig, (10, 5));
      final name = planNames([
        a,
        timed([s5, other, re50]),
      ]).last!;
      expect(name.rides.single.tripId, line);
      expect(name.unclearRide != null, isUnclear, reason: line);
    }
    // Two of them tell enough.
    expect(
      planNames([
        a,
        b,
        timed([re1, ice597, re50]),
      ]).last!.unclearRide,
      isNull,
    );
  });

  test('a trip with one plan has none', () {
    expect(_names([a]), [null]);
    expect(_names(const []), isEmpty);
  });

  test('with no ride of its own, the two only it puts together', () {
    expect(
      _names([
        a,
        b,
        timed([s5, ice597, ic2447]),
        timed([re1, ice597, re50]),
      ]),
      ['S5 + RE50', 'RE1 + IC 2447', 'S5 + IC 2447', 'RE1 + RE50'],
    );
    final names = planNames([
      a,
      b,
      timed([s5, ice597, ic2447]),
    ]);
    expect(names.map((name) => name!.text), [
      'RE50 09:55',
      'RE1 08:10',
      'S5 + IC 2447',
    ]);
    expect(names.last!.rides.map((ride) => ride.tripId), ['s5', 'ic 2447']);
  });

  test('two trains of one line are told apart by their times', () {
    // RE50 an hour later goes by the same name.
    const later = Timed('re50 b', leipzig, (10, 55), dresden, (12, 35));
    Itinerary named(List<Timed> rides) {
      final json = timed(rides).sourceJson!;
      for (final leg in json['legs'] as List) {
        if ((leg as Map)['tripId'] == 're50 b') leg['displayName'] = 'RE50';
      }
      return Itinerary.fromJson(json);
    }

    expect(
      _names([
        a,
        named([s5, ice597, later]),
        timed([re1, ice597, re50]),
        named([re1, ice597, later]),
      ]),
      [
        'S5 08:00 + RE50 09:55',
        'S5 08:00 + RE50 10:55',
        'RE1 08:10 + RE50 09:55',
        'RE1 08:10 + RE50 10:55',
      ],
    );
  });

  group('a very short ride of its own', () {
    test('gives way to its two longest', () {
      // Paris: one plan takes the metro for a minute, the others don't.
      final plans = _found('plan_same_departure');
      expect(_names(plans), [
        _timed(plans[0], 'EST 9036'),
        _timed(plans[1], 'FlixBus N1309'),
        'EST 9040 + FlixBus N872',
      ]);
    });

    test('stays where another plan takes those two as well', () {
      final plans = _found('plan_one_train');
      expect(_names(plans), [_timed(plans[0], 'S7'), _timed(plans[1], 'U5')]);
    });

    test('is one below a 30th of the trip', () {
      // Of 300 minutes, 10 still say it and 9 don't.
      Itinerary trip(String tripId, int minutes) => timed([
        Timed(tripId, alexanderplatz, (8, 0), hauptbahnhof, (8, minutes)),
        const Timed('ice 1', hauptbahnhof, (8, 30), leipzig, (10, 30)),
        const Timed('ice 2', leipzig, (11, 0), dresden, (13, 0)),
      ]);
      // Each long train is another plan's too, but only here both are.
      final others = [
        timed([
          const Timed('ice 1', hauptbahnhof, (8, 30), leipzig, (10, 30)),
          const Timed('re5', leipzig, (10, 50), dresden, (12, 50)),
        ]),
        timed([
          const Timed('re3', hauptbahnhof, (8, 20), leipzig, (10, 40)),
          const Timed('ice 2', leipzig, (11, 0), dresden, (13, 0)),
        ]),
      ];
      expect(_names([trip('s5', 10), ...others]).first, 'S5 08:00');
      expect(_names([trip('s5', 9), ...others]).first, 'ICE 1 + ICE 2');
      expect(kTellingShareOfTrip, 1 / 30);
    });
  });

  test('a delay or a cancellation renames nothing', () {
    expect(
      _names([
        timed(
          [s5, ice597, re50],
          late: {'re50': const Duration(minutes: 90)},
          cancelled: {'s5'},
        ),
        b,
      ]),
      _names([a, b]),
    );
    expect(
      _names([tripPlanALate(20), tripPlanB()]).first,
      _names([tripPlanA(), tripPlanB()]).first,
    );
  });

  test('the train number a feed puts in brackets is left out', () {
    final json = timed([s7, ice597, re50]).sourceJson!;
    (json['legs'] as List).last['displayName'] = 'RE50 (73808)';
    (json['legs'] as List).last['tripId'] = 'other';
    (json['legs'] as List).last['scheduledStartTime'] = at(
      9,
      50,
    ).toUtc().toIso8601String();
    expect(_names([a, Itinerary.fromJson(json)]).last, 'RE50 09:50');
  });

  group('a plan whose rides are all in another', () {
    const square = FixturePlace('Augustusplatz', 51.3392, 12.3808);
    const tramStop = FixturePlace(
      'Leipzig, Augustusplatz',
      51.3389,
      12.3817,
      stopId: 'augustusplatz',
    );
    const tram = Timed('11', leipzig, (9, 55), tramStop, (9, 57));
    final byTram = timed([s5, ice597, tram], end: square);
    final walks = timed([s5, ice597], end: square);
    final otherWalks = timed([re1, ice597], end: square);

    test('is told by the walk it has instead', () {
      // The ICE 597 all three take is no name for any of them.
      expect(_names([byTram, otherWalks, walks]), [
        '11 09:55',
        'RE1 08:10',
        'S5 + walk',
      ]);
      // With no other walking there the train is enough beside it.
      expect(_names([byTram, walks]), ['11 09:55', 'ICE 597 + walk']);
    });

    test('is named by where it goes, when no other goes there', () {
      expect(
        _names([
          a,
          timed([s5, ice597]),
        ]).last,
        'to Leipzig Hbf',
      );
      expect(
        _names([
          a,
          timed([ice597, re50]),
        ]).last,
        'from Berlin Hbf',
      );
    });

    test('has the same name whatever the delays', () {
      final late = timed(
        [s5, ice597],
        end: square,
        late: {'ice 597': const Duration(minutes: 20)},
      );
      expect(_names([byTram, otherWalks, late]).last, 'S5 + walk');
    });
  });

  test('all differ, whatever the plans', () {
    final all = [
      timed([ice597]),
      timed([s5, ice597]),
      timed([ice597]),
      a,
      timed([s5, ice597]),
      a,
    ];
    final names = _names(all);
    expect(names.toSet(), hasLength(all.length));
    for (final fixture in [
      'plan_journey_graph',
      'plan_one_train',
      'plan_same_departure',
      'plan_split_ride',
      'plan_shared_after_first_mile',
      'plan',
    ]) {
      final names = _names(_found(fixture));
      expect(names.toSet(), hasLength(names.length), reason: fixture);
      // ignore: avoid_print
      print('$fixture: $names');
    }
  });

  test('a way nobody saved is named beside the plans, which keep theirs', () {
    final way = timed([s5, ice597, ic2447]);
    expect(nameOfWay(way, beside: [a, b]).text, 'S5 + IC 2447');
    expect(_names([a, b]), ['RE50 09:55', 'IC 2447 10:15']);
  });
}
