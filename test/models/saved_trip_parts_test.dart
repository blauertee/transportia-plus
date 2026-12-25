import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';

import '../support/plan_fixtures.dart';

SavedTrip _trip({List<String> parts = const []}) => SavedTrip.fromItinerary(
  itinerary: Itinerary.fromJson(
    planItineraryJson(departure: DateTime.utc(2030, 6, 1, 9)),
  ),
  parts: parts,
);

void main() {
  test('covers itself and the journeys joined on to it', () {
    final trip = _trip(parts: ['on-to-potsdam']);

    expect(trip.covers(trip.id), isTrue);
    expect(trip.covers('on-to-potsdam'), isTrue);
    expect(trip.covers('something-else'), isFalse);
  });

  test('a journey goes by the trip it is, before one it is part of', () {
    final part = _trip();
    final whole = SavedTrip.fromItinerary(
      itinerary: Itinerary.fromJson(
        planItineraryJson(
          departure: DateTime.utc(2030, 6, 1, 8),
          tripId: 'trip-whole',
        ),
      ),
      parts: [part.id],
    );

    expect(SavedTrip.covering([whole, part], part.id), same(part));
    expect(SavedTrip.covering([whole], part.id), same(whole));
    expect(SavedTrip.covering([part], whole.id), isNull);
    expect(SavedTrip.covering(const [], part.id), isNull);
  });

  test('its parts are stored and read back, through every copy', () {
    final trip = _trip(
      parts: ['a', 'b'],
    ).withLabel('Holiday').asPlan(group: 'g', letter: 'B');

    final read = SavedTrip.fromJson(trip.toJson());

    expect(read.parts, ['a', 'b']);
    expect(
      read.withLiveItinerary(read.itinerary, at: DateTime.utc(2030)).parts,
      ['a', 'b'],
    );
  });

  test('a trip stored before parts has none, and stores none', () {
    final json = _trip().toJson();

    expect(json.containsKey('parts'), isFalse);
    expect(SavedTrip.fromJson(json).parts, isEmpty);
  });
}
