import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/utils/journey_graph.dart';

import 'support/journey_fixtures.dart';

final _nine = DateTime.utc(2030, 6, 1, 9);

/// Hauptbahnhof → a café near Alexanderplatz, then on from the café to
/// Potsdam an hour later: kept with every leg, a stopover between.
Itinerary _viaCafe() {
  final cafe = alexanderplatz.north(600, 'Café');
  final first = journey(
    departure: _nine,
    rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
    end: cafe,
  );
  final then = journey(
    departure: _nine.add(const Duration(hours: 1)),
    rides: const [FixtureRide(alexanderplatz, potsdam, tripId: 's7')],
    start: cafe,
  );
  return appendJourney(first, then, placeName: 'Café').journey;
}

/// [journey] as the planner gives it back: its own legs, with [id].
Itinerary _withId(Itinerary journey, String id) =>
    Itinerary.fromJson({...journey.sourceJson!, 'id': id});

void main() {
  group('plannerItineraryId', () {
    test('makes the walks to the place and back one walk between the '
        'stations', () {
      final journey = _viaCafe();
      expect(journey.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'WALK',
        'REGIONAL_RAIL',
      ]);

      final id = plannerItineraryId(journey)!;

      expect(id.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'REGIONAL_RAIL',
      ]);
      final walk = id.legs[1];
      final off = LegId.fromLeg(journey.legs.first);
      final on = LegId.fromLeg(journey.legs.last);
      expect(walk.fromId, off.toId);
      expect(walk.toId, on.fromId);
      expect(walk.scheduledStart, off.scheduledEnd);
      expect(walk.scheduledEnd, on.scheduledStart);
    });

    test('a journey taken further at both ends is asked for with a walk '
        'between every two rides', () {
      final to = journey(
        departure: _nine.subtract(const Duration(minutes: 40)),
        rides: const [FixtureRide(zoo, hauptbahnhof, tripId: 's0')],
      );
      final middle = journey(
        departure: _nine,
        rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
      );
      final on = journey(
        departure: _nine.add(const Duration(hours: 1)),
        rides: const [FixtureRide(alexanderplatz, potsdam, tripId: 's7')],
      );
      final whole = appendJourney(
        to,
        appendJourney(middle, on).journey,
      ).journey;

      expect(plannerItineraryId(whole)!.legs.map((l) => l.mode), [
        'REGIONAL_RAIL',
        'WALK',
        'REGIONAL_RAIL',
        'WALK',
        'REGIONAL_RAIL',
      ]);
    });

    test('a change straight from one ride to another gets a walk', () {
      final changes = journey(
        departure: _nine,
        rides: const [
          FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
          FixtureRide(alexanderplatz, potsdam, tripId: 's7'),
        ],
      );
      final modes = plannerItineraryId(changes)!.legs.map((l) => l.mode);
      // Never two rides in a row (read as staying seated), nor two walks.
      final list = modes.toList();
      for (var i = 1; i < list.length; i++) {
        expect(list[i - 1] == 'WALK' && list[i] == 'WALK', isFalse);
        expect(list[i - 1] != 'WALK' && list[i] != 'WALK', isFalse);
      }
      expect(list.where((m) => m != 'WALK'), hasLength(2));
    });
  });

  group('JourneyGraphService.shareableId', () {
    test(
      'a journey with an id of its own shares by it, asking nothing',
      () async {
        final own = _withId(_viaCafe(), 'own');
        final id = await JourneyGraphService.shareableId(
          own,
          fetch: (_, _) => throw StateError('not asked'),
        );
        expect(id, 'own');
      },
    );

    test(
      'a stopover journey shares as its rides joined at the stations',
      () async {
        final journey = _viaCafe();
        ItineraryId? asked;
        final id = await JourneyGraphService.shareableId(
          journey,
          fetch: (legs, _) async {
            asked = legs;
            return _withId(journey, 'joined');
          },
        );

        expect(id, 'joined');
        // Never two walks in a row: the planner refuses them.
        expect(asked!.legs.map((l) => l.mode), [
          'REGIONAL_RAIL',
          'WALK',
          'REGIONAL_RAIL',
        ]);
      },
    );

    test(
      'a journey stitched without the planner is asked for by its legs',
      () async {
        final plain = journey(
          departure: _nine,
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, potsdam, tripId: 's7'),
          ],
        );
        ItineraryId? asked;
        final id = await JourneyGraphService.shareableId(
          plain,
          fetch: (legs, _) async {
            asked = legs;
            return _withId(plain, 'planned');
          },
        );

        expect(id, 'planned');
        expect(asked!.legs, hasLength(plain.legs.length));
      },
    );

    test(
      'other rides back from the planner are no id for this journey',
      () async {
        final other = journey(
          departure: _nine,
          rides: const [FixtureRide(hauptbahnhof, potsdam, tripId: 'x')],
        );
        final id = await JourneyGraphService.shareableId(
          _viaCafe(),
          fetch: (_, _) async => _withId(other, 'other'),
        );
        expect(id, isNull);
      },
    );

    test('with the planner out of reach, there is none', () async {
      final id = await JourneyGraphService.shareableId(
        _viaCafe(),
        fetch: (_, _) => throw StateError('offline'),
      );
      expect(id, isNull);
    });
  });
}
