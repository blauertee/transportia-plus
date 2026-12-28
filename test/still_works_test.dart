import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/utils/trip_ways.dart';

import 'support/evening_plans_fixture.dart';
import 'support/journey_fixtures.dart';
import 'support/phone_zone.dart';
import 'support/still_works_support.dart';
import 'support/trip_plans_fixture.dart';

SavedTrip _plan(Itinerary itinerary) =>
    SavedTrip.fromItinerary(itinerary: itinerary);

String _ride(Leg leg) => leg.displayName ?? '';

/// The plan that is there first once [plans].first, the open one, breaks.
String? _soonest(List<SavedTrip> plans, DateTime now) => soonestArrival(
  TripWays(plans, open: plans.first.itinerary, openAs: plans.first),
  now: now,
)?.way.plan?.id;

void main() {
  usePhoneZoneHere('Europe/Berlin');

  final broken = _plan(tripPlanALate(6));
  final c = _plan(tripPlanC());
  final b = _plan(tripPlanB());
  // On the S5, before it gets to Berlin Hbf.
  final now = tripPlanA().startTime.add(const Duration(minutes: 8));

  test('six minutes late, the change at Berlin Hbf is the break', () {
    final at = PlanBreak.of(broken.itinerary);
    expect(at?.change?.placeName, contains('Berlin Hauptbahnhof'));
    expect(PlanBreak.of(tripPlanALate(1)), isNull);
  });

  test('names every plan that still works, the soonest first', () {
    final working = stillWorkingBeside(broken.itinerary, [b, c], now: now);

    expect(working.map((w) => w.plan.id), [c.id, b.id]);
    expect(working.first.places.map((p) => _ride(p.ride)), ['ICE 91']);
  });

  test('the arrival still made is the working plan that gets in first', () {
    expect(_soonest([broken, b, c], now), c.id);
    expect(_soonest([broken], now), isNull);
  });

  test('a plan ending somewhere else makes no arrival instead', () {
    // Plan C, joined on to Potsdam: still boardable, but it gets in there.
    final toPotsdam = SavedTrip.fromItinerary(
      itinerary: tripPlanC(),
      toName: 'Potsdam Hauptbahnhof',
      toLat: 52.3916,
      toLon: 13.0667,
    );
    final working = stillWorkingBeside(broken.itinerary, [
      b,
      toPotsdam,
    ], now: now);

    expect(working.map((w) => w.plan.id), contains(toPotsdam.id));
    expect(_soonest([broken, b, toPotsdam], now), b.id);
  });

  test('each with every place it can still be boarded, latest first', () {
    final working = stillWorkingBeside(
      broken.itinerary,
      [b],
      now: broken.departureTime.subtract(const Duration(minutes: 1)),
    );

    expect(working.single.places.map((p) => p.stationName), [
      'Berlin Hbf',
      'Alexanderplatz',
    ]);
    // The first leads; the rest go on a quieter line, with their times.
    final s3 = working.single.places[1].ride;
    expect(
      alsoBoardedText(working.single),
      'or from Alexanderplatz ${formatTime(s3.from.departure ?? s3.startTime, tz: null)}',
    );
  });

  test('the start is none any more once the open plan has left it', () {
    List<String> placesAt(DateTime now) => [
      for (final place in stillWorkingBeside(broken.itinerary, [
        b,
      ], now: now).single.places)
        place.stationName,
    ];
    final s5 = broken.itinerary.legs.firstWhere((leg) => leg.isRide);
    final leaves = s5.from.departure ?? s5.startTime;
    expect(placesAt(leaves), ['Berlin Hbf']);
    expect(placesAt(leaves.subtract(const Duration(seconds: 1))), hasLength(2));
  });

  test('a plan boarded in one place says nothing more', () {
    final working = stillWorkingBeside(broken.itinerary, [c], now: now);
    expect(alsoBoardedText(working.single), isNull);
  });

  test('a place whose ride has left is no place to board', () {
    // At 10:35 the S3 from Alexanderplatz (10:29) has gone; ICE 373 hasn't.
    final late = tripPlanB().startTime.add(const Duration(minutes: 6));
    final working = stillWorkingBeside(broken.itinerary, [b], now: late);

    expect(working.single.places.map((p) => _ride(p.ride)), ['ICE 373']);
  });

  test('a plan that no longer works says why', () {
    // At 10:35 ICE 91 has gone, and Plan C with it.
    final late = tripPlanB().startTime.add(const Duration(minutes: 6));
    final ice91 = c.itinerary.legs.firstWhere((l) => l.displayName == 'ICE 91');
    final left = formatTime(ice91.from.departure ?? ice91.startTime, tz: null);
    expect(
      whyLostBeside(broken.itinerary, c, now: late),
      'ICE 91 left at $left',
    );
    expect(
      whyLostBeside(broken.itinerary, _plan(tripPlanBCancelled()), now: now),
      'ICE 373 is cancelled',
    );
  });

  group('a plan walking to another stop for its next ride', () {
    // Both ride the ICE 597 to Leipzig Hbf (10:42); the plan walks 290 m
    // from there to a stop of its own, for a tram at 11:09.
    final other = _plan(
      tripPlanATramFromAnotherStop(stopName: 'Leipzig, Goerdelerring'),
    );
    final tram = other.itinerary.legs.lastWhere((l) => l.isRide);
    final leaves = formatTime(tram.startTime, tz: null);
    final onTheIce = tripPlanA().legs[3].startTime.add(
      const Duration(minutes: 30),
    );
    final iceLeg = tripPlanA().legs.indexWhere(
      (l) => l.displayName == 'ICE 597',
    );

    test('is boarded at the stop its ride leaves from', () {
      final late = tripPlanALate(20, ride: iceLeg);
      final place = stillWorkingBeside(late, [
        other,
      ], now: onTheIce).single.places.single;

      expect(place.stationName, 'Leipzig Hbf');
      expect(place.boardingName, 'Goerdelerring');
      expect(boardingText(place), startsWith('Goerdelerring $leaves'));
      expect(
        alsoBoardedText(WorkingPlan(other, [place, place])),
        'or from Goerdelerring $leaves',
      );
    });

    test('works only while the walk can still be done', () {
      // 25 min late, the tram leaves 2 min after the ICE gets in.
      final tooLate = tripPlanALate(25, ride: iceLeg);

      expect(stillWorkingBeside(tooLate, [other], now: onTheIce), isEmpty);
      expect(
        whyLostBeside(tooLate, other, now: onTheIce),
        'You won’t get to Goerdelerring in time',
      );
    });

    test('takes over a missed change only while the walk can be done', () {
      WorkingPlan? ifMissed(int minutesLate) => planIfMissed(
        tripPlanALate(minutesLate, ride: iceLeg),
        [other],
        iceLeg,
      );

      expect(ifMissed(2)?.plan.id, other.id);
      expect(ifMissed(20)?.plan.id, other.id);
      expect(ifMissed(25), isNull);
    });

    test('names a stop both plans walk to once', () {
      final sameStop = _plan(tripPlanATramFromAnotherStop(stop: '04'));
      final working = stillWorkingBeside(tripPlanATramCancelled(), [
        sameStop,
      ], now: onTheIce);

      expect(working.single.places.map((p) => p.ride.tripId), ['later-tram']);
      expect(alsoBoardedText(working.single), isNull);
    });
  });

  group('a plan leaving before Plan A', () {
    final a = _plan(eveningPlanA());
    final c = _plan(eveningPlanC());
    final e = _plan(eveningPlanE());
    final now = evening(22, 20);

    List<String> idsAt(DateTime now, List<SavedTrip> others, {SavedTrip? on}) =>
        [
          for (final option in stillWorkingBeside(
            (on ?? a).itinerary,
            others,
            now: now,
          ))
            option.plan.id,
        ];

    test('still works while neither has left, and gets in first', () {
      final working = stillWorkingBeside(a.itinerary, [e, c], now: now);

      expect(working.map((w) => w.plan.id), [c.id, e.id]);
      expect(_soonest([a, e, c], now), c.id);
      // Boarded at its own start, on its first ride.
      final place = working.first.places.single;
      expect(_ride(place.ride), 'S7');
      expect(boardingText(place), 'Alexanderplatz 22:55');
    });

    test('no longer works once it has left, and says so', () {
      final late = evening(23, 0);
      expect(idsAt(late, [c, e]), [e.id]);
      expect(whyLostBeside(a.itinerary, c, now: late), 'S7 left at 22:55');
    });

    test('has left at the very minute it leaves', () {
      final leaving = evening(22, 55);
      expect(idsAt(leaving, [c]), isEmpty);
      expect(whyLostBeside(a.itinerary, c, now: leaving), 'S7 left at 22:55');
      expect(idsAt(leaving.subtract(const Duration(seconds: 1)), [c]), [c.id]);
    });

    test('says it left once Plan A has left too', () {
      final onTheWay = evening(23, 12);
      expect(idsAt(onTheWay, [c]), isEmpty);
      expect(whyLostBeside(a.itinerary, c, now: onTheWay), 'S7 left at 22:55');
    });

    test('from another starting place, is not reached from here', () {
      final fromZoo = _plan(eveningPlanC(station: zoo));
      expect(idsAt(now, [fromZoo]), isEmpty);
      expect(
        whyLostBeside(a.itinerary, fromZoo, now: now),
        'It can’t be reached from this plan',
      );
    });

    test('cancelled itself, does not work', () {
      final cancelled = _plan(eveningPlanC(cancelled: true));
      expect(idsAt(now, [cancelled]), isEmpty);
      expect(
        whyLostBeside(a.itinerary, cancelled, now: now),
        'ICE 507 is cancelled',
      );
    });

    test('starting with a walk, is lost once that takes too long', () {
      // Five minutes on foot, for the S7 at 22:55.
      final walking = _plan(
        eveningPlanC(start: alexanderplatz.north(300, 'Berlin Weltzeituhr')),
      );
      final place = stillWorkingBeside(a.itinerary, [
        walking,
      ], now: evening(22, 49)).single.places.single;
      expect(boardingText(place), 'Alexanderplatz 22:55');

      // In the minute the clock shows, not a second later.
      final last = evening(22, 50).add(const Duration(seconds: 59));
      expect(idsAt(last, [walking]), [walking.id]);
      expect(idsAt(evening(22, 51), [walking]), isEmpty);
      expect(
        whyLostBeside(a.itinerary, walking, now: evening(22, 52)),
        'You won’t get to Alexanderplatz in time',
      );
      expect(
        whyLostBeside(a.itinerary, walking, now: evening(22, 56)),
        'S7 left at 22:55',
      );
    });

    test('can be boarded at a change of Plan A as well', () {
      // Its ICE leaves Berlin Hbf 23:20; Plan A's RE1 gets in at 23:16.
      final meeting = _plan(
        journey(
          departure: evening(22, 50),
          rides: const [
            FixtureRide(
              alexanderplatz,
              hauptbahnhof,
              tripId: 's3',
              length: Duration(minutes: 6),
              changeAfter: Duration(minutes: 24),
            ),
            FixtureRide(hauptbahnhof, leipzig, tripId: 'ice 91'),
          ],
        ),
      );
      List<String> boardedAt(DateTime now) => [
        for (final place in stillWorkingBeside(a.itinerary, [
          meeting,
        ], now: now).single.places)
          _ride(place.ride),
      ];

      expect(boardedAt(now), ['ICE 91', 'S3']);
      expect(boardedAt(evening(22, 50)), ['ICE 91']);
    });
  });

  group('until Plan A leaves', () {
    // From the underground's own stop at Alexanderplatz, at 23:18, where Plan
    // A's RE1 leaves at 23:10 as planned.
    const underground = FixturePlace(
      'U Alexanderplatz',
      52.5215,
      13.4136,
      stopId: 'alex-u',
    );
    final byU5 = _plan(
      journey(
        departure: evening(23, 18),
        rides: const [FixtureRide(underground, leipzig, tripId: 'u5')],
      ),
    );
    final now = evening(23, 15);

    test('a delay leaves the rider at the start for longer', () {
      final late = eveningPlanA(late: const Duration(minutes: 15));
      final working = stillWorkingBeside(late, [byU5], now: now);

      expect(working.single.places.map((p) => _ride(p.ride)), ['U5']);
      expect(stillWorkingBeside(eveningPlanA(), [byU5], now: now), isEmpty);
    });

    test('once it has left, a plan from the start is out of reach', () {
      final late = eveningPlanA(late: const Duration(minutes: 5));
      expect(stillWorkingBeside(late, [byU5], now: now), isEmpty);
      expect(
        whyLostBeside(late, byU5, now: now),
        'RE1 left Alexanderplatz at 23:15',
      );
    });

    test('a ride both take is not named where the other parts from it', () {
      // Plan A's RE1, then an ICE of its own from Berlin Hbf.
      final parting = _plan(
        journey(
          departure: evening(23, 10),
          rides: const [
            FixtureRide(
              alexanderplatz,
              hauptbahnhof,
              tripId: 're1',
              length: Duration(minutes: 6),
              changeAfter: Duration(minutes: 30),
            ),
            FixtureRide(hauptbahnhof, leipzig, tripId: 'ice 91'),
          ],
        ),
      );
      final working = stillWorkingBeside(eveningPlanA(), [
        parting,
      ], now: evening(22, 20));

      expect(working.single.places.map((p) => _ride(p.ride)), ['ICE 91']);
    });
  });

  test('a plan that is broken itself is not offered', () {
    final cancelled = _plan(tripPlanBCancelled());
    expect(
      PlanBreak.of(cancelled.itinerary)?.cancelled?.displayName,
      'ICE 373',
    );
    expect(
      stillWorkingBeside(broken.itinerary, [
        cancelled,
        c,
      ], now: now).map((w) => w.plan.id),
      [c.id],
    );
  });

  test('the break says what is late and what is lost', () {
    expect(
      breakMessage(PlanBreak.of(broken.itinerary)!, now: now),
      'S5 is 6 min late: you’ll likely miss ICE 597 at Berlin Hbf.',
    );
    expect(
      breakMessage(PlanBreak.of(tripPlanBCancelled())!, now: now),
      'ICE 373 is cancelled.',
    );
  });

  test('once the train has left, it gives both times', () {
    final change = PlanBreak.of(broken.itinerary)!.change!;
    // Six minutes late, the S5 gets in after the ICE has left.
    final s5In = change.arrivesAt!;
    final iceLeft = change.departsAt!;
    expect(iceLeft.isBefore(s5In), isTrue);
    expect(
      breakMessage(
        PlanBreak.of(broken.itinerary)!,
        now: s5In.add(const Duration(minutes: 1)),
      ),
      'ICE 597 left Berlin Hbf at ${formatTime(iceLeft, tz: null)}, '
      'S5 got in at ${formatTime(s5In, tz: null)}.',
    );
    // Before the S5 is in, it is still on its way.
    expect(
      breakMessage(
        PlanBreak.of(broken.itinerary)!,
        now: iceLeft.add(const Duration(seconds: 30)),
      ),
      'ICE 597 left Berlin Hbf at ${formatTime(iceLeft, tz: null)}, '
      'S5 gets in at ${formatTime(s5In, tz: null)}.',
    );
  });

  test('the way out follows the clock', () {
    final leaves = tripPlanA().startTime;
    expect(
      recoversFromHere(leaves, leaves.subtract(const Duration(hours: 12))),
      isFalse,
    );
    expect(
      recoversFromHere(leaves, leaves.subtract(const Duration(minutes: 30))),
      isTrue,
    );
  });
}
