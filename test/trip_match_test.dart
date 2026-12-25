import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/utils/trip_match.dart';

import 'support/journey_fixtures.dart';
import 'support/plan_fixtures.dart';

final _now = DateTime.utc(2030, 6, 1, 6);
final _base = DateTime.utc(2030, 6, 1, 9);

Itinerary _itinerary(String tripId, Duration after) => Itinerary.fromJson(
  planItineraryJson(tripId: tripId, departure: _base.add(after)),
);

SavedTrip _trip(
  String tripId, {
  Duration after = Duration.zero,
  bool reversed = false,
}) {
  final itinerary = _itinerary(tripId, after);
  if (!reversed) return SavedTrip.fromItinerary(itinerary: itinerary);
  // The fixture's ends swapped: the way back.
  return SavedTrip.fromItinerary(
    itinerary: itinerary,
    fromLat: 52.362,
    fromLon: 13.510,
    toLat: 52.520,
    toLon: 13.405,
  );
}

void main() {
  group('looksLikeSameJourney', () {
    test('same ends, two hours apart on one day', () {
      expect(
        looksLikeSameJourney(
          _trip('a'),
          _trip('b', after: const Duration(hours: 2)),
        ),
        isTrue,
      );
    });

    test('same ends, but more than three hours apart', () {
      expect(
        looksLikeSameJourney(
          _trip('a'),
          _trip('b', after: const Duration(hours: 4)),
        ),
        isFalse,
      );
    });

    test('the way back never matches the way there', () {
      expect(
        looksLikeSameJourney(
          _trip('a'),
          _trip('b', after: const Duration(hours: 1), reversed: true),
        ),
        isFalse,
      );
    });

    test('the same ends a day apart are two journeys', () {
      expect(
        looksLikeSameJourney(
          _trip('a'),
          _trip('b', after: const Duration(days: 1)),
        ),
        isFalse,
      );
    });
  });

  group('matchingTrips', () {
    test('lists upcoming trips the save could be a plan of', () {
      final a = _trip('a');
      final other = _trip('other', after: const Duration(days: 2));
      final groups = TripGroup.fromTrips([a, other]);

      final matches = matchingTrips(
        _trip('b', after: const Duration(hours: 1)),
        groups,
        now: _now,
      );

      expect(matches.map((g) => g.id), [a.group]);
    });

    test('a trip already holding the connection is not asked about', () {
      final a = _trip('a');
      expect(matchingTrips(a, TripGroup.fromTrips([a]), now: _now), isEmpty);
    });

    test('a trip that is over is not asked about', () {
      final a = _trip('a');
      expect(
        matchingTrips(
          _trip('b'),
          TripGroup.fromTrips([a]),
          now: _base.add(const Duration(days: 1)),
        ),
        isEmpty,
      );
    });
  });

  group('a trip task', () {
    test('takes the one trip whose plan the results show', () {
      final a = _trip('a');
      final task = PlanTrip()
        ..adoptFromResults(
          [
            _itinerary('a', Duration.zero),
            _itinerary('b', const Duration(hours: 1)),
          ],
          [a],
        );

      expect(task.savesInto.value, a.group);
    });

    test('takes none when the results show plans of two trips', () {
      final a = _trip('a');
      final other = _trip('other', after: const Duration(hours: 1));
      final task = PlanTrip()
        ..adoptFromResults(
          [
            _itinerary('a', Duration.zero),
            _itinerary('other', const Duration(hours: 1)),
          ],
          [a, other],
        );

      expect(task.savesInto.value, isNull);
    });

    test('keeps a trip it already has', () {
      final task = AddPlan.to('chosen')
        ..adoptFromResults([_itinerary('a', Duration.zero)], [_trip('a')]);
      expect(task.savesInto.value, 'chosen');
    });
  });

  test('only a single trip of one plan can be replaced', () {
    final a = _trip('a');
    final b = _trip('b', after: const Duration(hours: 1));
    final alone = TripGroup.fromTrips([a]);
    final apart = TripGroup.fromTrips([a, b]);
    final plans = TripGroup.fromTrips([
      a.asPlan(group: a.group, letter: 'A'),
      b.asPlan(group: a.group, letter: 'B'),
    ]);

    expect(replaceableTrip(alone), same(alone.single));
    expect(replaceableTrip(apart), isNull);
    expect(replaceableTrip(plans), isNull);
    expect(replaceableTrip(const []), isNull);
  });

  group('shareEnd', () {
    SavedTrip plan(FixturePlace from, FixturePlace to, String id) =>
        savedJourney(
          journey(
            departure: _base,
            rides: [FixtureRide(from, to, tripId: id)],
          ),
        );

    test('plans ending at one station share their end, not their start', () {
      final plans = [
        plan(hauptbahnhof, alexanderplatz, 'a'),
        plan(zoo, alexanderplatz, 'b'),
      ];
      expect(shareEnd(plans, TripEnd.destination), isTrue);
      expect(shareEnd(plans, TripEnd.start), isFalse);
    });

    test('stations a few kilometres apart are not one', () {
      final plans = [
        plan(hauptbahnhof, alexanderplatz, 'a'),
        plan(hauptbahnhof, ostkreuz, 'b'),
      ];
      expect(shareEnd(plans, TripEnd.destination), isFalse);
      expect(shareEnd(plans, TripEnd.start), isTrue);
    });

    test('one plan shares its ends with itself', () {
      expect(
        shareEnd([plan(hauptbahnhof, alexanderplatz, 'a')], TripEnd.start),
        isTrue,
      );
    });
  });
}
