import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_branches.dart';
import 'package:transportia/utils/line_words.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/way_on.dart';

import 'support/evening_plans_fixture.dart' show leipzig;
import 'support/journey_fixtures.dart';
import 'support/trip_ways_fixture.dart';

/// A plan is only written off once it surely can't be taken any more.

TripWays _trip(List<SavedTrip> plans) =>
    TripWays(plans, open: plans.first.itinerary, openAs: plans.first);

/// The letters of the plans still open beside the first of [journeys].
Set<String?> _open(List<Itinerary> journeys, DateTime now) => {
  for (final working in waysThatStillWork(_trip(plansOf(journeys)), now: now))
    ?working.way.plan?.letter,
};

/// What Saved trips says of them: "B: ICE 91 from Berlin Hbf".
List<String> _onCard(List<Itinerary> journeys, DateTime now) {
  final plans = plansOf(journeys);
  return [
    for (final option in plansThatStillWork(
      journeys.first,
      plans.skip(1),
      now: now,
    ))
      '${option.plan.letter}: ${option.places.map(boardingText).join(', ')}',
  ];
}

({JourneyLine line, List<LineBranch> branches}) _line(
  List<Itinerary> journeys,
  DateTime now,
) {
  final trip = _trip(plansOf(journeys));
  final line = JourneyLine(
    journeys.first,
    now: now,
    wayOn: wayOnOf(trip, now: now),
  );
  return (line: line, branches: lineBranchesOf(line, trip));
}

void main() {
  group('a station two feeds have by different ids', () {
    const s5 = Timed('s5', alexanderplatz, (8, 0), hbfOfSBahn, (8, 8));
    const s9 = Timed('s9', alexanderplatz, (8, 40), hbfOfSBahn, (8, 48));
    const ice597 = Timed('ice 597', hbfOfTrains, (8, 30), leipzig, (9, 45));
    const ice91 = Timed('ice 91', hbfOfTrains, (8, 55), leipzig, (10, 5));
    // The S5 leaves 08:24 and gets in at 08:32: the ICE 597 has gone.
    final journeys = [
      timed([s5, ice597, ic2447], late: {'s5': const Duration(minutes: 24)}),
      timed([s9, ice91, ic2447]),
    ];
    final onTheS5 = at(8, 26);

    test('is where the other plan is boarded, not the start behind', () {
      expect(_onCard(journeys, onTheS5), ['B: Berlin Hbf 08:55']);
      expect(_open(journeys, onTheS5), {'B'});
    });

    test('is where the itinerary goes on with it', () {
      final (:line, :branches) = _line(journeys, onTheS5);
      expect(line.wayOn?.plan?.letter, 'B');
      expect(line.steps[line.fork!].name, 'S+U Berlin Hauptbahnhof');
      expect(rideLabel(line.steps[line.goesOnAt! + 1].ride!), 'ICE 91');
      // Nothing says the S9 is missed.
      expect(branches, isEmpty);
    });
  });
}
