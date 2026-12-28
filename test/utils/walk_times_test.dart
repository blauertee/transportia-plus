import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/itinerary_refresh_service.dart';
import 'package:transportia/utils/changeover.dart';
import 'package:transportia/utils/itinerary_leg_utils.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_words.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/walk_times.dart';

import '../support/line_fixtures.dart';
import '../support/trip_plans_fixture.dart';

/// Where the S5 gets in, the walk to the ICE 597, and that, among the legs of
/// [tripPlanA]. There are three minutes to change, and a walk of under one.
const _s5 = 1;
const _walk = 2;
const _ice = 3;

Leg _rideOf(Itinerary journey, String tripId) =>
    journey.legs.firstWhere((leg) => leg.tripId == tripId);

/// [tripPlanA] as a refresh leaves it that asks for the rides alone.
Future<Itinerary> _perTrip(int late) async =>
    (await ItineraryRefreshService.refresh(
      tripPlanA(),
      fetchTripDetails: ({required String tripId}) async {
        final ride = _rideOf(tripPlanALate(late), tripId);
        return tripPlanALate(late).withLegs([ride]);
      },
    )).itinerary;

/// The same asked for whole.
Future<Itinerary> _whole(int late) async =>
    (await ItineraryRefreshService.refresh(
      tripPlanA(),
      fetchTripDetails: ({required String tripId}) async =>
          fail('the whole refresh was enough'),
      fetchItinerary: (_) async => tripPlanALate(late),
    )).itinerary;

/// With only the S5's own times moved, as an earlier refresh stored it.
Itinerary _leftBehind(int late) {
  final journey = tripPlanA();
  final legs = [...journey.legs];
  legs[_s5] = legs[_s5].withRealTimeFrom(tripPlanALate(late).legs[_s5]);
  return journey.withLegs(legs);
}

Future<Itinerary> _stored(int late) async => SavedTrip.fromJson({
  ...SavedTrip.fromItinerary(itinerary: tripPlanA()).toJson(),
  'itinerary': _leftBehind(late).sourceJson,
}).itinerary;

/// Plan A as it runs by another journey on the same S5.
Future<Itinerary> _asInAnother(int late) async =>
    withRidesAsIn(tripPlanA(), [tripPlanALate(late)]);

Changeover _change(Itinerary journey) => changeoversOf(
  buildDisplayLegs(journey.legs),
).firstWhere((change) => identical(change.transfer, journey.legs[_walk]));

void main() {
  for (final (path, load) in [
    ('refreshed per trip', _perTrip),
    ('refreshed whole', _whole),
    ('read back from storage', _stored),
    ('as another plan has the ride', _asInAnother),
  ]) {
    group('a walk after a late ride, $path,', () {
      for (final (late, state, words) in [
        (1, ChangeState.atRisk, '2m to change'),
        (3, ChangeState.likelyMissed, '0m for a '),
        (9, ChangeState.likelyMissed, '6m too late'),
      ]) {
        test(
          '$late min: moves with it, and the change is judged by it',
          () async {
            final journey = await load(late);
            final planned = tripPlanA().legs;
            final by = Duration(minutes: late);
            final walk = journey.legs[_walk];
            expect(journey.legs[_s5].endTime, planned[_s5].endTime.add(by));
            expect(walk.from.arrival, journey.legs[_s5].endTime);
            expect(walk.startTime, planned[_walk].startTime.add(by));
            // The ICE leaves when it leaves.
            expect(journey.legs[_ice].startTime, planned[_ice].startTime);

            expect(_change(journey).state, state);
            final line = JourneyLine(journey, now: journey.startTime);
            final said = line.lostFrom == null
                ? stretchWordsOf(line, 3)!.whole
                : breakWords(line)!;
            expect(said, startsWith(words));
            expect(PlanBreak.of(journey) != null, late > 1);
            // Kept as it is shown.
            expect(
              Itinerary.fromJson(journey.sourceJson!).legs[_walk].startTime,
              walk.startTime,
            );
          },
        );
      }
    });
  }

  test('a walk left behind is judged by the ride all the same', () {
    final journey = _leftBehind(9);
    expect(journey.legs[_walk].startTime, tripPlanA().legs[_walk].startTime);
    expect(_change(journey).isMissed, isTrue);
  });

  test('a late last ride moves the walk home, and the arrival with it', () {
    final journey = capturedItinerary('refresh_itinerary_bike');
    final ride = journey.legs.lastIndexWhere((leg) => leg.isRide);
    final json = journey.legs[ride].sourceJson!;
    const late = Duration(minutes: 7);
    final running = Leg.fromJson({
      ...json,
      'realTime': true,
      'endTime': journey.legs[ride].endTime.add(late).toIso8601String(),
      'to': {
        ...json['to'] as Map<String, dynamic>,
        'arrival': journey.legs[ride].endTime.add(late).toIso8601String(),
      },
    });
    final legs = [...journey.legs]..[ride] = running;
    final moved = withWalksAfterRides(journey.withLegs(legs));
    expect(moved.endTime, journey.endTime.add(late));
    // The way there is the rider's own to set off on.
    expect(moved.startTime, journey.startTime);
  });

  test('a train that is early takes the walk along too', () {
    expect(
      withWalksAfterRides(_leftBehind(-2)).legs[_walk].startTime,
      tripPlanA().legs[_walk].startTime.subtract(const Duration(minutes: 2)),
    );
  });

  test('where all agree nothing is touched', () {
    for (final journey in [
      tripPlanA(),
      tripPlanALate(6),
      capturedItinerary('refresh_itinerary_rental'),
      capturedItinerary('plan_same_departure'),
      capturedItinerary('plan'),
    ]) {
      expect(withWalksAfterRides(journey), same(journey));
    }
  });

  test('a walk that waits at a place starts when it was to, or once the rider '
      'is there', () {
    final [_, ride, walk, ...] = tripPlanA().legs;
    Leg after(Duration wait) => Leg(
      mode: 'WALK',
      from: const TransitPlace(name: 'Museum', lat: 52.5, lon: 13.4),
      to: const TransitPlace(name: 'Station', lat: 52.5, lon: 13.4),
      startTime: walk.endTime.add(wait),
      endTime: walk.endTime.add(wait + const Duration(minutes: 5)),
      duration: 300,
    );
    final late = ride.withRealTimeFrom(tripPlanALate(9).legs[_s5]);
    Duration movedBy(Duration wait) {
      final legs = [late, walk, after(wait)];
      return walksAfterRides(
        legs,
      ).last.startTime.difference(legs.last.startTime);
    }

    expect(movedBy(const Duration(hours: 1)), Duration.zero);
    expect(movedBy(const Duration(minutes: 4)), const Duration(minutes: 5));
    expect(movedBy(Duration.zero), const Duration(minutes: 9));
  });
}
