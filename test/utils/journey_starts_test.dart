import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/utils/journey_starts.dart';

import '../support/journey_fixtures.dart';

final _at = DateTime.utc(2030, 5, 6, 8);

/// A journey to Ostkreuz on the S-Bahn, from [start] when it is a point on
/// the street, else from [boards] itself.
Itinerary _from(FixturePlace boards, {FixturePlace? start, int minutes = 0}) =>
    journey(
      departure: _at.add(Duration(minutes: minutes)),
      start: start,
      rides: [FixtureRide(boards, ostkreuz, tripId: 's$minutes')],
    );

/// Leaves Alexanderplatz from the U-Bahn's own stop: another id, a few
/// metres away.
const _alexU = FixturePlace(
  'Alexanderplatz (U)',
  52.5216,
  13.4128,
  stopId: 'x',
);

void main() {
  group('journeyStarts', () {
    test('finds none for no journeys', () {
      expect(journeyStarts(const []), isEmpty);
    });

    test('finds one place for journeys from one stop', () {
      final starts = journeyStarts([
        _from(alexanderplatz),
        _from(alexanderplatz, minutes: 10),
      ]);

      expect(starts.single.journeys, [0, 1]);
      expect(starts.single.place.name, 'Alexanderplatz');
    });

    test('counts a stop of the same station nearby as the same place', () {
      final starts = journeyStarts([
        _from(alexanderplatz),
        _from(_alexU, minutes: 10),
      ]);

      expect(starts.single.journeys, [0, 1]);
    });

    test('counts one station from two feeds as one place', () {
      const vbb = FixturePlace('Ostkreuz', 52.5030, 13.4690, stopId: 'a_os');
      const delfi = FixturePlace('Ostkreuz', 52.5130, 13.4690, stopId: 'b_os');
      final starts = journeyStarts([
        journey(
          departure: _at,
          rides: [const FixtureRide(vbb, zoo, tripId: 's1')],
        ),
        journey(
          departure: _at,
          rides: [const FixtureRide(delfi, zoo, tripId: 's2')],
        ),
      ]);

      expect(starts.single.journeys, [0, 1]);
    });

    test('counts points on the street a short walk apart as one place', () {
      final home = alexanderplatz.north(400, 'Home');
      final starts = journeyStarts([
        _from(alexanderplatz, start: home),
        _from(alexanderplatz, start: home.north(150, 'Next door')),
      ]);

      expect(starts.single.journeys, [0, 1]);
    });

    test('tells points on the street further apart', () {
      final home = alexanderplatz.north(400, 'Home');
      final starts = journeyStarts([
        _from(alexanderplatz, start: home),
        _from(alexanderplatz, start: home.north(kSameStartMeters + 50, 'Far')),
      ]);

      expect(starts.map((start) => start.journeys), [
        [0],
        [1],
      ]);
    });

    test('puts the start of [first] first, the rest in order', () {
      final journeys = [
        _from(alexanderplatz),
        _from(hauptbahnhof),
        _from(zoo),
        _from(hauptbahnhof, minutes: 10),
      ];

      final starts = journeyStarts(journeys, first: 3);

      expect(starts.map((start) => start.place.name), [
        'Berlin Hauptbahnhof',
        'Alexanderplatz',
        'Zoologischer Garten',
      ]);
      expect(starts.first.journeys, [1, 3]);
    });

    test('leaves out a journey with no legs', () {
      final empty = Itinerary(
        duration: 0,
        startTime: _at,
        endTime: _at,
        transfers: 0,
        legs: const [],
      );

      final starts = journeyStarts([empty, _from(zoo)]);

      expect(starts.single.journeys, [1]);
    });

    test('searches from a stop by its id, a point by where it is', () {
      final home = alexanderplatz.north(400, 'Home');
      final [byStop, byPoint] = journeyStarts([
        _from(zoo),
        _from(alexanderplatz, start: home),
      ]);

      expect(byStop.plannerPlace, isA<PlannerStop>());
      expect((byStop.plannerPlace as PlannerStop).stopId, 'zoo');
      expect(byPoint.plannerPlace, PlannerPlace.at(home.lat, home.lon));
    });

    test('isAt tells a ride boarded where the journey starts', () {
      final journey = _from(alexanderplatz);
      final start = journeyStarts([journey]).single;

      expect(start.isAt(journey.legs.first.from), isTrue);
      expect(start.isAt(journey.legs.first.to), isFalse);
    });
  });

  group('isAtPlace', () {
    final start = journeyStarts([_from(alexanderplatz)]).single;

    test('is a search from the same station by its id', () {
      expect(start.isAtPlace(const PlannerPlace.stop('alex', 0, 0)), isTrue);
      expect(start.isAtPlace(const PlannerPlace.stop('zoo', 0, 0)), isFalse);
    });

    test('is a search from a point a short walk away', () {
      final near = alexanderplatz.north(kSameStartMeters - 50, 'Near');
      final far = alexanderplatz.north(kSameStartMeters + 50, 'Far');

      expect(start.isAtPlace(PlannerPlace.at(near.lat, near.lon)), isTrue);
      expect(start.isAtPlace(PlannerPlace.at(far.lat, far.lon)), isFalse);
    });
  });

  test('fromPlace says from where, near a station as well', () {
    expect(fromPlace('Berlin Hbf'), 'from Berlin Hbf');
    expect(fromPlace('Near Alexanderplatz'), 'from near Alexanderplatz');
  });

  group('startName', () {
    final home = alexanderplatz.north(400, 'Home');
    final journeys = [_from(hauptbahnhof), _from(alexanderplatz, start: home)];
    final [atStop, atPoint] = journeyStarts(journeys);

    test('is the name the journey was saved from', () {
      expect(startName(atPoint, journeys, savedName: (_) => 'Work'), 'Work');
      expect(
        startName(
          atPoint,
          journeys,
          savedName: (_) => 'Karl-Marx-Allee, Mitte',
        ),
        'Karl-Marx-Allee, Mitte',
      );
    });

    test('is shortened when saved under the station\'s own name', () {
      expect(
        startName(atStop, journeys, savedName: (_) => 'Berlin Hauptbahnhof'),
        'Berlin Hbf',
      );
      // A point on the street, saved by where it first boards.
      expect(
        startName(atPoint, [
          _from(hauptbahnhof),
          _from(hauptbahnhof, start: home),
        ], savedName: (_) => 'Berlin Hauptbahnhof'),
        'Berlin Hbf',
      );
    });

    test("is the stop's, shortened, when not saved", () {
      expect(startName(atStop, journeys), 'Berlin Hbf');
      expect(
        startName(atStop, journeys, savedName: (_) => 'START'),
        'Berlin Hbf',
      );
    });

    test('is near where a point on the street first boards', () {
      expect(startName(atPoint, journeys), 'Near Alexanderplatz');
    });
  });

  group('startNote', () {
    JourneyStart at(List<int> journeys) => JourneyStart(
      const TransitPlace(name: 'Alex', lat: 0, lon: 0),
      journeys,
    );

    test('names the plans starting there', () {
      expect(
        startNote(at([1]), selected: 0, letters: {0: 'A', 1: 'B'}),
        'Where Plan B starts',
      );
      expect(
        startNote(
          at([0, 1, 2]),
          selected: 0,
          letters: {0: 'A', 1: 'B', 2: 'C'},
        ),
        'Where Plans A, B and C start',
      );
    });

    test('names the plans among journeys that are not lettered plans', () {
      expect(
        startNote(at([0, 1]), selected: 0, letters: {0: 'A', 1: ''}),
        'Where Plan A and another start',
      );
      expect(
        startNote(at([0, 1, 2]), selected: 0, letters: {1: 'B'}),
        'Where this journey, Plan B and another start',
      );
      expect(
        startNote(at([1, 2, 3]), selected: 0, letters: {2: 'C', 3: 'D'}),
        'Where Plan C, Plan D and another start',
      );
    });

    test('says which is the focused journey and how many others', () {
      expect(startNote(at([2]), selected: 2), 'Where this journey starts');
      expect(
        startNote(at([1, 2, 3]), selected: 2),
        'Where this journey and 2 others start',
      );
      expect(startNote(at([1]), selected: 0), 'Where another journey starts');
      expect(
        startNote(at([1, 3]), selected: 0),
        'Where 2 other journeys start',
      );
    });
  });
}
