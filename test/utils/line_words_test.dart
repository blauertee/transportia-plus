import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_words.dart';
import 'package:transportia/utils/street_ride.dart';

import '../support/line_fixtures.dart';
import '../support/trip_plans_fixture.dart';

JourneyLine _line(
  Itinerary itinerary, {
  Duration after = const Duration(days: -1),
  bool showsAnyway = false,
}) => JourneyLine(
  itinerary,
  now: itinerary.startTime.add(after),
  showsAnyway: showsAnyway,
  fromName: 'Alexanderplatz',
);

/// Without the spaces that keep a number and its word together.
String? _plain(String? words) => words?.replaceAll(' ', ' ');

String? _words(JourneyLine line, int step) =>
    _plain(stretchWordsOf(line, step)?.whole);

void main() {
  test('a walk says how far it is only where that decides something', () {
    expect(_plain(walkWords(5, metres: 290)), '5m walk');
    expect(
      _plain(walkWords(5, metres: 290, isClose: true)),
      '5m walk (0.29 km)',
    );
    expect(_plain(walkWords(10, metres: 730)), '10m walk (0.73 km)');
    expect(_plain(walkWords(12)), '12m walk');
    expect(_plain(walkWords(5, isGuess: true)), '≈5m walk');
  });

  test('a change says how long there is, and the walk in it', () {
    final line = _line(tripPlanA());
    expect(_words(line, 0), '4m walk');
    expect(_words(line, 3), '3m to change, 1m walk');
    // Its platform isn't known.
    expect(_words(line, 5), '7m to change, ≈5m walk');
    // The station right on its ride has nothing more to say, nor has the end.
    expect(_words(line, 1), isNull);
    expect(_words(line, 8), isNull);
  });

  test('only a walk that is no part of a change is nothing but a walk', () {
    bool isOnlyWalk(JourneyLine line, int step) =>
        stretchWordsOf(line, step)!.isOnlyWalk;
    final line = _line(tripPlanA());
    expect(isOnlyWalk(line, 0), isTrue);
    expect(isOnlyWalk(line, 7), isTrue);
    expect(isOnlyWalk(line, 3), isFalse);
    // Missed, there are other ways to look for.
    final missed = _line(tripPlanALate(9), showsAnyway: true);
    expect(isOnlyWalk(missed, 3), isFalse);
    // The bike is to be returned first.
    final shared = _line(capturedItinerary('refresh_itinerary_rental_swapped'));
    expect(isOnlyWalk(shared, 3), isFalse);
  });

  test('a tight one is said to be, with how far it is', () {
    final words = stretchWordsOf(_line(tripPlanALate(1)), 3)!;
    expect(words.isTight, isTrue);
    expect(_plain(words.whole), '2m to change, 1m walk (0.06 km)');
  });

  group('why a journey breaks', () {
    test('by how much the change is missed', () {
      expect(breakWords(_line(tripPlanALate(9))), '6m too late');
    });

    test('or how much longer the walk is than the time for it', () {
      expect(
        _plain(breakWords(_line(tripPlanALate(3, ride: 3)))),
        '4m for a ≈5m walk (0.29 km)',
      );
    });

    test('and nothing on one that works', () {
      expect(breakWords(_line(tripPlanA())), isNull);
    });

    test('stands at the change once the rest is shown', () {
      final shown = _line(tripPlanALate(9), showsAnyway: true);
      expect(_words(shown, 3), '6m too late, 1m walk');
      // The time that isn't enough has named the walk.
      final short = _line(tripPlanALate(3, ride: 3), showsAnyway: true);
      expect(_words(short, 5), '4m for a ≈5m walk (0.29 km)');
    });
  });

  test('off a bike or a car there is time until the train leaves', () {
    final scooter = _line(capturedItinerary('refresh_itinerary_rental'));
    expect(_words(scooter, 2), startsWith('4m until it leaves, '));
    final shared = _line(capturedItinerary('refresh_itinerary_rental_swapped'));
    expect(_words(shared, 3), startsWith('Return the bike, '));
    // No time between the bike and the train, and nothing to say about it.
    final own = _line(capturedItinerary('refresh_itinerary_bike'));
    expect(_words(own, 2), isNull);
  });

  test('a vehicle is called what it is', () {
    Leg wheels(String file) =>
        capturedItinerary(file).legs.firstWhere((leg) => leg.isOnWheels);
    expect(wheelsName(wheels('refresh_itinerary_bike')), 'Bike');
    expect(wheelsName(wheels('refresh_itinerary_rental')), 'Shared scooter');
    expect(
      wheelsName(wheels('refresh_itinerary_rental_swapped')),
      'Shared bike',
    );
    expect(wheelsInWords(wheels('refresh_itinerary_bike')), '24m · 6.0 km');
  });

  test('words are read out in full', () {
    expect(
      spokenWords('7m to change, ≈5m walk (0.29 km)'),
      '7 min to change, about 5 min walk (0.29 km)',
    );
    expect(spokenWords('1h 15m'), '1 h 15 min');
  });

  test('which platforms a walk joins, as far as the feed knows them', () {
    Leg walk(String? from, String? to) => Leg.fromJson({
      'mode': 'WALK',
      'startTime': '2030-06-01T09:00:00Z',
      'endTime': '2030-06-01T09:05:00Z',
      'duration': 300,
      'from': {'name': 'A', 'lat': 52.5, 'lon': 13.4, 'track': ?from},
      'to': {'name': 'B', 'lat': 52.5, 'lon': 13.4, 'track': ?to},
    });
    expect(platformWords(walk('2', '7')), 'Track 2 to Track 7');
    expect(platformWords(walk('2', '2')), 'Stays on Track 2');
    expect(platformWords(walk(null, '7')), 'To Track 7');
    expect(platformWords(walk('2', ' ')), 'From Track 2');
    expect(platformWords(walk(null, null)), isNull);
  });
}
