import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_trouble.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';

import '../support/journey_fixtures.dart';
import '../support/trip_ways_fixture.dart';

const _rides = [s5, ice597, re50];

List<String?> _named(Iterable<Leg> legs) => [
  for (final leg in legs)
    if (leg.isRide) leg.displayName,
];

JourneyTrouble _of(
  Itinerary journey, {
  DateTime? now,
  Set<String> takenAnyway = const {},
  WorkingWay? instead,
}) => JourneyTrouble.of(
  journey,
  now: now ?? at(7, 0),
  takenAnyway: takenAnyway,
  instead: instead,
);

void main() {
  test('is none where all is well, or there is no ride', () {
    for (final journey in [
      timed(_rides),
      underOwnSteam(augustusplatz, dresden, leaves: at(8, 0), minutes: 12),
    ]) {
      final trouble = _of(journey);
      expect(trouble.broken, isNull);
      expect(trouble.tight, isEmpty);
      expect(trouble.missed, isNull);
      expect(trouble.lost, isEmpty);
      expect(trouble.isArrivalLost, isFalse);
      expect(trouble.inWords(now: at(7, 0)), isNull);
    }
  });

  test('loses what comes after a cancelled ride, not that ride', () {
    final trouble = _of(timed(_rides, cancelled: {'ice 597'}));
    expect(_named(trouble.lost), ['RE50']);
    expect(trouble.missed, isNull);
    expect(trouble.isArrivalLost, isTrue);
    expect(trouble.inWords(now: at(7, 0)), 'ICE 597 is cancelled.');
  });

  test('loses the ride a missed change is to, and all after it', () {
    final trouble = _of(
      timed(_rides, late: {'s5': const Duration(minutes: 24)}),
    );
    expect(trouble.missed?.displayName, 'ICE 597');
    expect(_named(trouble.lost), ['ICE 597', 'RE50']);
    expect(trouble.isArrivalLost, isTrue);
  });

  test('loses nothing by a change the rider makes all the same', () {
    final trouble = _of(
      timed(_rides, late: {'s5': const Duration(minutes: 24)}),
      takenAnyway: {'ice 597'},
    );
    expect(trouble.missed?.displayName, 'ICE 597');
    expect(trouble.lost, isEmpty);
    expect(trouble.isArrivalLost, isFalse);
    expect(trouble.inWords(now: at(7, 0)), isNull);
  });

  test('is missed at the last of several, those before it caught', () {
    // Off the S5 at 08:56 for the ICE at 08:42, and off that at 09:57 for the
    // RE50 at 09:55.
    final journey = timed(
      _rides,
      late: {
        's5': const Duration(minutes: 48),
        'ice 597': const Duration(minutes: 12),
      },
    );
    final first = _of(journey);
    expect(first.missed?.displayName, 'ICE 597');
    expect(first.caught, isEmpty);

    final onTheIce = _of(journey, takenAnyway: {'ice 597'});
    expect(onTheIce.missed?.displayName, 'RE50');
    expect(_named(onTheIce.caught), ['ICE 597']);
    expect(_named(onTheIce.lost), ['RE50']);
    expect(onTheIce.tight, isEmpty);

    final onBoth = _of(journey, takenAnyway: {'re50'});
    expect(onBoth.missed?.displayName, 'RE50');
    expect(_named(onBoth.caught), ['ICE 597']);
    expect(onBoth.lost, isEmpty);
  });

  test('says which changes are tight, up to where it breaks', () {
    final tight = _of(timed(_rides, late: {'s5': const Duration(minutes: 18)}));
    expect(tight.tight.map((change) => change.departing?.displayName), [
      'ICE 597',
    ]);
    expect(tight.isArrivalLost, isFalse);
    expect(tight.inWords(now: at(7, 0)), contains('4 min left to change'));

    // Nobody makes the change after the train that doesn't run.
    final after = _of(
      timed(
        _rides,
        cancelled: {'ice 597'},
        late: {'ice 597': const Duration(minutes: 6)},
      ),
    );
    expect(after.tight, isEmpty);
  });

  group('on the way to the first ride', () {
    Itinerary leaving({required Duration early}) => timed(
      _rides,
      start: const FixturePlace('Home', 52.5245, 13.4132),
      late: {'s5': -early},
    );

    test('says that it will likely be missed, and that it was', () {
      final early = leaving(early: const Duration(minutes: 3));
      final trouble = _of(early, now: at(7, 56));
      expect(trouble.missed?.displayName, 'S5');
      expect(_named(trouble.lost), ['S5', 'ICE 597', 'RE50']);
      expect(
        trouble.inWords(now: at(7, 56)),
        'You’ll likely miss S5 at Alexanderplatz.',
      );
      expect(
        trouble.inWords(now: at(7, 58)),
        'You most likely missed S5 at Alexanderplatz.',
      );
      expect(_of(early, now: at(7, 54)).broken, isNull);
    });

    test('says how long is left where that is only just enough', () {
      final trouble = _of(
        leaving(early: const Duration(seconds: 30)),
        now: at(7, 56),
      );
      expect(trouble.broken, isNull);
      expect(
        trouble.inWords(now: at(7, 56)),
        '4 min left to get to Alexanderplatz.',
      );
    });

    test('has it caught where the rider gets it, or a later one', () {
      final early = leaving(early: const Duration(minutes: 3));
      final got = _of(early, now: at(7, 56), takenAnyway: {'s5'});
      expect(got.missed?.displayName, 'S5');
      expect(got.lost, isEmpty);
      expect(got.inWords(now: at(7, 56)), isNull);
      final later = _of(early, now: at(7, 56), takenAnyway: {'ice 597'});
      expect(later.lost, isEmpty);
    });
  });

  test('keeps what another way of the trip comes back on to', () {
    final journeys = [
      timed(_rides, cancelled: {'s5'}),
      timed(const [re1, ice597, ic2447]),
    ];
    final plans = plansOf(journeys);
    final instead = soonestArrival(
      TripWays(plans, open: journeys.first, openAs: plans.first),
      now: at(7, 0),
    );
    final trouble = _of(journeys.first, instead: instead);
    expect(trouble.broken, isNotNull);
    expect(_named(trouble.lost), isEmpty);
    expect(trouble.isArrivalLost, isFalse);
  });
}
