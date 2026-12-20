import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/trip_repair.dart';

import '../support/trip_plans_fixture.dart';

/// A real response from `test/fixtures/transitous/`.
Itinerary _fixture(String name) => Itinerary.fromJson(
  jsonDecode(File('test/fixtures/transitous/$name').readAsStringSync())
      as Map<String, dynamic>,
);

Leg _named(Itinerary itinerary, String name) =>
    itinerary.legs.firstWhere((leg) => leg.displayName == name);

void main() {
  // Plan A as planned on 3 December, and as the server answered for it
  // after DELFI had renumbered its trips: ICE 597 and tram 4 under new ids,
  // and the S5 not found at all.
  final planned = tripPlanA();
  final refreshed = _fixture('refresh_itinerary_renumbered.json');
  // ICE 597 asked for on its own, by its old id.
  final rideAnswer = _fixture('refresh_itinerary_ride.json');

  final ice = _named(planned, 'ICE 597');
  final tram = _named(planned, '4');

  test('the captures really are a renumbering', () {
    final notFound = File(
      'test/fixtures/transitous/trip_not_found.json',
    ).readAsStringSync();
    expect(notFound, contains('trip not found'));
    expect(notFound, contains(ice.tripId));
    expect(_named(refreshed, 'ICE 597').tripId, isNot(ice.tripId));
    expect(_named(refreshed, '4').tripId, isNot(tram.tripId));
    expect(_named(refreshed, 'S5').cancelled, isTrue);
    expect(_named(refreshed, 'S5').isRide, isFalse);
  });

  group('isRenumberedRide', () {
    test('the same ride under another trip id is renumbered', () {
      expect(isRenumberedRide(ice, _named(refreshed, 'ICE 597')), isTrue);
      expect(isRenumberedRide(tram, _named(refreshed, '4')), isTrue);
    });

    test('the same trip id is no renumbering', () {
      expect(isRenumberedRide(ice, ice), isFalse);
    });

    test('another line is another ride', () {
      expect(isRenumberedRide(ice, _named(refreshed, '4')), isFalse);
    });

    test('the same line leaving at another planned time is another ride', () {
      final json = Map<String, dynamic>.of(
        _named(refreshed, 'ICE 597').sourceJson!,
      )..['scheduledStartTime'] = '2026-12-05T10:27:00Z';
      expect(isRenumberedRide(ice, Leg.fromJson(json)), isFalse);
    });

    test('the stand-in for a ride not found is no ride', () {
      final s5 = _named(planned, 'S5');
      expect(isRenumberedRide(s5, _named(refreshed, 'S5')), isFalse);
    });

    test('a walk is never renumbered', () {
      final walk = planned.legs.firstWhere((leg) => leg.mode == 'WALK');
      expect(isRenumberedRide(walk, walk), isFalse);
      expect(canFindAgain(walk), isFalse);
    });
  });

  test('a ride is asked for alone, by its old id, name and times', () {
    final legs = rideIdOf(ice).toJson()['legs'] as List;

    expect(legs, hasLength(1));
    final leg = legs.single as Map<String, dynamic>;
    expect(leg['tripId'], ice.tripId);
    expect(leg['displayName'], 'ICE 597');
    expect(
      leg['schedStart'],
      ice.scheduledStartTime!.millisecondsSinceEpoch ~/ 1000,
    );
  });

  group('refoundRide', () {
    test('picks the ride out of the answer', () {
      final found = refoundRide(ice, rideAnswer);

      expect(found?.tripId, '20261205_09:27_de-DELFI_3517781135');
    });

    test('is null when the server sent a stand-in', () {
      expect(refoundRide(_named(planned, 'S5'), refreshed), isNull);
    });
  });

  test('renumberedRides pairs the rides, old id to new', () {
    expect(renumberedRides(planned.rideLegs, refreshed.rideLegs), {
      ice.tripId: _named(refreshed, 'ICE 597').tripId,
      tram.tripId: _named(refreshed, '4').tripId,
    });
    expect(renumberedRides(planned.rideLegs, planned.rideLegs), isEmpty);
    expect(renumberedRides(planned.rideLegs, const []), isEmpty);
  });
}
