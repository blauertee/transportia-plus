import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/time_utils.dart';

import 'support/trip_plans_fixture.dart';

SavedTrip _plan(Itinerary itinerary) =>
    SavedTrip.fromItinerary(itinerary: itinerary);

String _ride(Leg leg) => leg.displayName ?? '';

void main() {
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
    final working = plansThatStillWork(broken.itinerary, [b, c], now: now);

    expect(working.map((w) => w.plan.id), [c.id, b.id]);
    expect(working.first.places.map((p) => _ride(p.ride)), ['ICE 91']);
  });

  test('the arrival still made is the working plan that gets in first', () {
    final working = plansThatStillWork(broken.itinerary, [b, c], now: now);

    expect(
      soonestArriving(working.reversed.toList(), base: broken)?.plan.id,
      c.id,
    );
    expect(soonestArriving(const [], base: broken), isNull);
  });

  test('a plan ending somewhere else makes no arrival instead', () {
    // Plan C, joined on to Potsdam: still boardable, but it gets in there.
    final toPotsdam = SavedTrip.fromItinerary(
      itinerary: tripPlanC(),
      toName: 'Potsdam Hauptbahnhof',
      toLat: 52.3916,
      toLon: 13.0667,
    );
    final working = plansThatStillWork(broken.itinerary, [
      b,
      toPotsdam,
    ], now: now);

    expect(working.map((w) => w.plan.id), contains(toPotsdam.id));
    expect(soonestArriving(working, base: broken)?.plan.id, b.id);
  });

  test('each with every place it can still be boarded, latest first', () {
    final working = plansThatStillWork(broken.itinerary, [b], now: now);

    expect(working.single.places.map((p) => p.stationName), [
      'Berlin Hbf',
      'Alexanderplatz',
    ]);
    // The first leads; the rest go on a quieter line, with their times.
    final s3 = working.single.places[1].ride;
    expect(
      alsoBoardedText(working.single),
      'or from Alexanderplatz ${formatTime(s3.from.departure ?? s3.startTime)}',
    );
  });

  test('a plan boarded in one place says nothing more', () {
    final working = plansThatStillWork(broken.itinerary, [c], now: now);
    expect(alsoBoardedText(working.single), isNull);
  });

  test('a place whose ride has left is no place to board', () {
    // At 10:35 the S3 from Alexanderplatz (10:29) has gone; ICE 373 hasn't.
    final late = tripPlanB().startTime.add(const Duration(minutes: 6));
    final working = plansThatStillWork(broken.itinerary, [b], now: late);

    expect(working.single.places.map((p) => _ride(p.ride)), ['ICE 373']);
  });

  test('a plan that no longer works says why', () {
    // At 10:35 ICE 91 has gone, and Plan C with it.
    final late = tripPlanB().startTime.add(const Duration(minutes: 6));
    final ice91 = c.itinerary.legs.firstWhere((l) => l.displayName == 'ICE 91');
    final left = formatTime(ice91.from.departure ?? ice91.startTime);
    expect(
      whyNoLongerWorks(broken.itinerary, c, now: late),
      'ICE 91 left at $left',
    );
    expect(
      whyNoLongerWorks(broken.itinerary, _plan(tripPlanBCancelled()), now: now),
      'ICE 373 is cancelled',
    );
  });

  test('a plan that is broken itself is not offered', () {
    final cancelled = _plan(tripPlanBCancelled());
    expect(
      PlanBreak.of(cancelled.itinerary)?.cancelled?.displayName,
      'ICE 373',
    );
    expect(
      plansThatStillWork(broken.itinerary, [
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
      'ICE 597 left Berlin Hbf at ${formatTime(iceLeft)}, '
      'S5 got in at ${formatTime(s5In)}.',
    );
    // Before the S5 is in, it is still on its way.
    expect(
      breakMessage(
        PlanBreak.of(broken.itinerary)!,
        now: iceLeft.add(const Duration(seconds: 30)),
      ),
      'ICE 597 left Berlin Hbf at ${formatTime(iceLeft)}, '
      'S5 gets in at ${formatTime(s5In)}.',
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
