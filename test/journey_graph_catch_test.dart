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
  // to it are journeys ending at its platform; the ways on, journeys from
  // Leipzig Hbf.
  final journey = tripPlanA();
  final ice597 = journey.legs[3];
  final byS5 = tripPlanSlice(0, 0, 3); // walk, S5, walk to ICE 597
  final byU5 = tripPlanSlice(1, 0, 3); // gets to Berlin Hbf too late
  final tram4 = tripPlanSlice(0, 4); // walk, tram 4, walk
  final laterTram = tripPlanSlice(1, 4); // the tram half an hour later

  test('joins each way to the ride with it and the first way on', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byS5],
      waysOn: [laterTram, tram4],
    );

    expect(found.map(_rides), [
      ['S5', 'ICE 597', '4'],
      ['S5', 'ICE 597', '4'],
    ]);
    // The first way on is the one arriving first.
    expect(found.first.endTime, journey.endTime);
    expect(found.last.endTime.isAfter(journey.endTime), isTrue);
  });

  test('a way that gets there after the ride leaves is left out', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byU5, byS5],
      waysOn: [tram4],
    );

    expect(found, hasLength(1));
    expect(_rides(found.single).first, 'S5');
  });

  test('without any way to it, the journey\'s own is kept', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: const [],
      waysOn: [tram4],
    );

    expect(found.map(_rides), [
      ['S5', 'ICE 597', '4'],
    ]);
  });

  test('without any way on, the journey\'s own rest is kept', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byS5],
      waysOn: const [],
    );

    expect(found.single.endTime, journey.endTime);
  });

  test('joined journeys keep the planner\'s JSON, so they can be saved', () {
    final found = catchRide(
      journey: journey,
      ride: ice597,
      waysTo: [byS5],
      waysOn: [tram4],
    );

    final legs = found.single.sourceJson?['legs'] as List?;
    expect(legs, hasLength(found.single.legs.length));
  });

  group('catching ICE 91, which the U5 journey takes', () {
    final u5 = tripPlanU5();
    final ice91 = u5.legs.firstWhere((l) => l.displayName == 'ICE 91');

    test('a way on leaving before the ride gets in is no way on', () {
      // A's tram 4 leaves Leipzig before ICE 91 gets there.
      final found = catchRide(
        journey: u5,
        ride: ice91,
        waysTo: [byS5],
        waysOn: [tram4, laterTram],
      );

      expect(found.map((f) => f.endTime), [laterTram.endTime]);
    });

    test('the default way to it comes first, not the earliest', () {
      // The U5 leaves later but gets there with too little to spare.
      final found = catchRide(
        journey: u5,
        ride: ice91,
        waysTo: [byU5, byS5],
        waysOn: [laterTram],
      );

      expect(found.map((f) => _rides(f).first), ['S5', 'U5']);
    });
  });

  test('the caption names the change before the ride and the last ride', () {
    expect(catchCaption(journey, ice597), 'S5 · 3 min change › ICE 597 › 4');
  });

  test('a ride not on the journey has no caption', () {
    expect(catchCaption(tripPlanB(), ice597), isNull);
  });
}
