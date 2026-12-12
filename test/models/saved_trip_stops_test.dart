import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/saved_trip.dart';

/// The first itinerary of the capture [name].
Itinerary _first(String name) {
  final json =
      jsonDecode(File('test/fixtures/transitous/$name.json').readAsStringSync())
          as Map<String, dynamic>;
  return Itinerary.fromJson(
    (json['itineraries'] as List).first as Map<String, dynamic>,
  );
}

SavedTrip _roundTrip(SavedTrip trip) => SavedTrip.fromJson(
  jsonDecode(jsonEncode(trip.toJson())) as Map<String, dynamic>,
);

void main() {
  group('the stops a trip was searched by', () {
    test('a search between two points has none, though it boards a stop', () {
      final trip = SavedTrip.fromItinerary(itinerary: _first('plan'));

      expect(trip.itinerary.legs.any((leg) => leg.isRide), isTrue);
      expect(trip.fromStopId, isNull);
      expect(trip.toStopId, isNull);
      expect(trip.start, isA<PlannerPoint>());
      expect(trip.end, isA<PlannerPoint>());
    });

    test('a search from a station by its id starts there', () {
      // Kings Cross, searched by its id: the journey walks on to St Pancras
      // to board, and is still searched again from Kings Cross.
      final itinerary = _first('plan_same_departure');
      final trip = SavedTrip.fromItinerary(itinerary: itinerary);

      expect(trip.fromStopId, itinerary.legs.first.fromStopId);
      expect(trip.fromStopId, isNot(itinerary.rideLegs.first.fromStopId));
      expect(
        trip.start,
        PlannerPlace.stop(trip.fromStopId!, trip.fromLat, trip.fromLon),
      );
      // To a point.
      expect(trip.toStopId, isNull);
      expect(trip.end, isA<PlannerPoint>());
    });

    test('a search from a station that boards there starts on the ride', () {
      final itinerary = _first('plan_journey_graph_onward');
      final trip = SavedTrip.fromItinerary(itinerary: itinerary);

      expect(itinerary.legs.first.isRide, isTrue);
      expect(trip.fromStopId, itinerary.legs.first.fromStopId);
    });

    test('survive being stored', () {
      final trip = SavedTrip.fromItinerary(
        itinerary: _first('plan_same_departure'),
      );

      final restored = _roundTrip(trip);

      expect(restored.fromStopId, trip.fromStopId);
      expect(restored.toStopId, isNull);
      expect(restored.start, trip.start);
    });

    test('are none for a journey without legs', () {
      final stops = SavedTrip.stopIdsOf(const []);

      expect(stops.from, isNull);
      expect(stops.to, isNull);
    });
  });

  group('PlannerPlace', () {
    test('asks for a stop by its id and a point by its coordinate', () {
      expect(const PlannerPlace.stop('stop-1', 52.5, 13.4).query, 'stop-1');
      expect(const PlannerPlace.at(52.5, 13.4).query, '52.500000,13.400000');
    });

    test('an empty stop id is a point', () {
      expect(
        PlannerPlace.of('', 52.5, 13.4),
        const PlannerPlace.at(52.5, 13.4),
      );
      expect(
        PlannerPlace.of(null, 52.5, 13.4),
        const PlannerPlace.at(52.5, 13.4),
      );
    });
  });
}
