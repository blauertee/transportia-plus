import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/widgets/journey/journey_graph_panel.dart';

import 'support/trip_plans_fixture.dart';

List<String> _rides(Itinerary it) => [
  for (final leg in it.legs)
    if (leg.isRide) leg.displayName ?? '',
];

void main() {
  // Catching ICE 597 of Plan A (Alexanderplatz → Augustusplatz). The ways
  // to it are journeys ending at its platform.
  final journey = tripPlanA();
  final ice597 = journey.legs[3];
  final byS5 = tripPlanSlice(0, 0, 3); // walk, S5, walk to ICE 597
  final byU5 = tripPlanSlice(1, 0, 3); // gets to Berlin Hbf too late

  // An hour before any of them leaves.
  final before = journey.startTime.subtract(const Duration(hours: 1));

  test('joins each way to the ride with it and the rest of the journey', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byS5],
      now: before,
    );

    expect(found.map(_rides), [
      ['S5', 'ICE 597', '4'],
    ]);
    expect(found.single.endTime, journey.endTime);
  });

  test('a way that gets there after the ride leaves is left out', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byU5, byS5],
      now: before,
    );

    expect(found, hasLength(1));
    expect(_rides(found.single).first, 'S5');
  });

  test('a found way taking the journey\'s own rides gives way to it', () {
    // The search finds A's own S5 again; the saved plan keeps its legs, so
    // it is still recognised as saved.
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byS5],
      now: before,
    );

    expect(found, hasLength(1));
    expect(identical(found.single.legs.first, journey.legs.first), isTrue);
  });

  test('without any way to it, the journey\'s own is kept', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: const [],
      now: before,
    );

    expect(found.map(_rides), [
      ['S5', 'ICE 597', '4'],
    ]);
  });

  test('joined journeys keep the planner\'s JSON, so they can be saved', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byS5],
      now: before,
    );

    final legs = found.single.sourceJson?['legs'] as List?;
    expect(legs, hasLength(found.single.legs.length));
  });

  group('catching ICE 91, which the U5 journey takes', () {
    final u5 = tripPlanU5();
    final ice91 = u5.legs.firstWhere((l) => l.displayName == 'ICE 91');

    test('every way to it goes on as the journey does, and no other way', () {
      final found = catchRide(
        journey: u5,
        ride: ice91,
        waysTo: [byU5, byS5],
        now: before,
      );

      expect(found.map((f) => f.endTime).toSet(), {u5.endTime});
      expect(found.map((f) => _rides(f).last).toSet(), {_rides(u5).last});
    });

    test('the default way to it comes first, not the earliest', () {
      // The U5 leaves later but gets there with too little to spare.
      final found = catchRide(
        journey: u5,
        ride: ice91,
        waysTo: [byU5, byS5],
        now: before,
      );

      expect(found.map((f) => _rides(f).first), ['S5', 'U5']);
    });
  });

  group('on the day, catching ICE 91', () {
    final u5 = tripPlanU5();
    final ice91 = u5.legs.firstWhere((l) => l.displayName == 'ICE 91');
    List<String> waysAt(DateTime now) => [
      for (final way in catchRide(
        journey: u5,
        ride: ice91,
        waysTo: [byU5, byS5],
        now: now,
      ))
        _rides(way).first,
    ];

    test('a way still to leave is offered', () {
      final now = byS5.startTime.subtract(const Duration(minutes: 1));
      expect(waysAt(now), ['S5', 'U5']);
    });

    test('a way that has left is not, nor one leaving right now', () {
      expect(waysAt(byS5.startTime), ['U5']);
      // Its S5 hasn't left yet, but the walk to it should have begun.
      final walking = byS5.startTime.add(const Duration(minutes: 1));
      expect(byS5.legs[1].startTime.isAfter(walking), isTrue);
      expect(waysAt(walking), ['U5']);
    });

    test('the journey\'s own way stays: the rider may be on it', () {
      final now = u5.startTime.add(const Duration(minutes: 3));
      expect(waysAt(now), ['U5']);
    });
  });

  group('the last ride', () {
    test('is the one only a walk follows', () {
      expect(isLastRide(journey, journey.legs[5]), isTrue); // tram 4
      expect(isLastRide(journey, ice597), isFalse);
    });

    test('is not a ride the journey doesn\'t take', () {
      final ice91 = tripPlanU5().legs.firstWhere(
        (l) => l.displayName == 'ICE 91',
      );
      expect(isLastRide(journey, ice91), isFalse);
    });
  });

  test('the caption names the change before the ride and the last ride', () {
    expect(catchCaption(journey, ice597), 'S5 › 3 min change › ICE 597 › 4');
  });

  test('the caption marks rides it leaves out', () {
    // ICE 373, then IC 2235 and tram 15 after it.
    final b = tripPlanB();
    final ice373 = b.legs.firstWhere((l) => l.displayName == 'ICE 373');
    expect(
      catchCaption(b, ice373),
      matches(RegExp(r'^S3 › \d+ min change › ICE 373 › … › 15$')),
    );
  });

  test('a ride not on the journey has no caption', () {
    expect(catchCaption(tripPlanB(), ice597), isNull);
  });
}
