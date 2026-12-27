import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/api/transitous_api_exception.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/trip_ways.dart';

import '../support/fake_planner.dart';
import '../support/trip_ways_fixture.dart';

void main() {
  final a = timed([s5, ice597, re50]);
  final b = timed([re1, ice597, ic2447]);
  final ways = TripWays(plansOf([a, b])).all;
  final way = ways.last;
  JoinedJourneyFetcher failing(Object error) =>
      (_, _) async => throw error;

  test('a way nobody saved gets an id from the planner', () async {
    final (:journey, :problem) = await JourneyGraphService.wayToKeep(
      way,
      fetch: plannerOf([a, b]),
    );
    expect(problem, isNull);
    expect(journey!.id, 'planned');
    expect(ridesIn(journey), 'RE1 ICE 597 RE50');
    // Saved, it keeps the id, and is the connection that was shown.
    final saved = SavedTrip.fromItinerary(itinerary: journey);
    expect(saved.itinerary.id, 'planned');
    expect(saved.id, SavedTrip.idOf(way.itinerary));
  });

  test('a plan is kept as it is, and nobody asked', () async {
    final kept = await JourneyGraphService.wayToKeep(
      ways.first,
      fetch: failing(StateError('asked')),
    );
    expect(kept.journey, same(ways.first.itinerary));
    expect(kept.problem, isNull);
  });

  test('without a connection it is kept, and gets its id later', () async {
    final (:journey, :problem) = await JourneyGraphService.wayToKeep(
      way,
      fetch: failing(Exception('offline')),
    );
    expect(problem, NotPlanned.unreachable);
    expect(journey, same(way.itinerary));
    expect(journey!.id, isNull);
    final saved = SavedTrip.fromItinerary(itinerary: journey);
    // At share time, once there is one.
    expect(
      await JourneyGraphService.shareableId(
        saved.itinerary,
        fetch: plannerOf([a, b]),
      ),
      'planned',
    );
  });

  test('turned down, it is not to be kept', () async {
    final refused = await JourneyGraphService.wayToKeep(
      way,
      fetch: failing(TransitousApiException('no such leg', statusCode: 400)),
    );
    expect(refused.journey, isNull);
    expect(refused.problem, NotPlanned.refused);

    final other = await JourneyGraphService.wayToKeep(
      way,
      fetch: (_, _) async => Itinerary.fromJson({...a.sourceJson!, 'id': 'a'}),
    );
    expect(other.journey, isNull);
    expect(other.problem, NotPlanned.otherRides);
  });

  test('asked for on the day, a delay does not make it another', () async {
    const late = {'re1': Duration(minutes: 4)};
    final delayed = timed([re1, ice597, ic2447], late: late);
    final onTheDay = TripWays(
      plansOf([a, b]),
      open: b.withLegs(delayed.legs),
    ).all.singleWhere((way) => ridesIn(way.itinerary) == 'RE1 ICE 597 RE50');
    expect(onTheDay.itinerary.startTime, at(8, 14).toUtc());

    final kept = await JourneyGraphService.wayToKeep(
      onTheDay,
      fetch: (_, journey) async => Itinerary.fromJson(
        {...journey.sourceJson!, 'id': 'planned'}..remove('plannedStartTime'),
      ),
    );
    expect(kept.journey!.id, 'planned');
    expect(SavedTrip.idOf(kept.journey!), SavedTrip.idOf(way.itinerary));
  });
}
