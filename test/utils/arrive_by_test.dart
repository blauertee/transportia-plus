import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/arrive_by.dart';

import '../support/plan_fixtures.dart';

DateTime _at(int hour, [int minute = 0, int second = 0]) =>
    DateTime(2026, 12, 29, hour, minute, second);

/// A trip from [leaves] to [arrives].
Itinerary _trip(DateTime leaves, DateTime arrives) => Itinerary.fromJson(
  planItineraryJson(
    departure: leaves,
    rideLength: arrives.difference(leaves),
    withEdgeWalks: false,
  ),
);

void main() {
  final by = _at(9);

  group('isTooLate', () {
    test('counts the minute asked for as in time, to its last second', () {
      expect(isTooLate(_trip(_at(8), _at(8, 59)), by: by), isFalse);
      expect(isTooLate(_trip(_at(8), _at(9)), by: by), isFalse);
      expect(isTooLate(_trip(_at(8), _at(9, 0, 59)), by: by), isFalse);
      expect(isTooLate(_trip(_at(8), _at(9, 1)), by: by), isTrue);
    });

    test('goes by the moment, whichever clock the time is given on', () {
      expect(isTooLate(_trip(_at(8), _at(9)), by: by.toUtc()), isFalse);
      expect(isTooLate(_trip(_at(8), _at(9, 1)), by: by.toUtc()), isTrue);
    });

    test('does not stop at midnight', () {
      final late = _trip(_at(23, 40), _at(24, 10));
      expect(isTooLate(late, by: _at(23, 59)), isTrue);
      expect(isTooLate(late, by: _at(24, 30)), isFalse);
    });
  });

  group('byArrival', () {
    final slowLate = _trip(_at(8, 31), _at(9, 14));
    final fast = _trip(_at(8, 33), _at(8, 58));
    final early = _trip(_at(7, 30), _at(8, 30));

    test('orders by arrival, with the late ones last', () {
      final (:results, :firstTooLate) = byArrival([
        early,
        slowLate,
        fast,
      ], by: by);
      expect(results, [early, fast, slowLate]);
      expect(firstTooLate, 2);
    });

    test('puts the late ones at the end when there are none', () {
      expect(byArrival([early, fast], by: by).firstTooLate, 2);
      expect(byArrival([], by: by).firstTooLate, 0);
    });

    test('starts with them when all are late', () {
      expect(byArrival([slowLate], by: by).firstTooLate, 0);
    });

    test('leaves those arriving together as they came', () {
      final other = _trip(_at(8), _at(8, 58));
      expect(byArrival([fast, other], by: by).results, [fast, other]);
      expect(byArrival([other, fast], by: by).results, [other, fast]);
    });

    test('leaves the list it was given alone', () {
      final given = [slowLate, early];
      byArrival(given, by: by);
      expect(given, [slowLate, early]);
    });
  });

  group('bestFit', () {
    test('is the last to leave of those in time', () {
      final best = _trip(_at(8, 20), _at(8, 50));
      expect(
        bestFit([
          _trip(_at(7), _at(8, 55)),
          best,
          _trip(_at(8, 30), _at(9, 5)),
        ], by: by),
        best,
      );
    });

    test('is the first to arrive of those leaving together', () {
      final first = _trip(_at(8), _at(8, 40));
      final second = _trip(_at(8), _at(8, 50));
      expect(bestFit([first, second], by: by), first);
      expect(bestFit([second, first], by: by), first);
    });

    test('is the first to arrive when none is in time', () {
      final first = _trip(_at(8, 20), _at(9, 10));
      expect(bestFit([_trip(_at(8, 50), _at(9, 40)), first], by: by), first);
    });

    test('is nothing of nothing', () {
      expect(bestFit([], by: by), isNull);
    });
  });

  group('openingSpan', () {
    final best = _trip(_at(8), _at(8, 45));

    test('is from the next best leaving to the time asked for', () {
      expect(
        openingSpan(best, [
          _trip(_at(7, 20), _at(8, 10)),
          _trip(_at(7, 40), _at(8, 30)),
          best,
        ], by: by),
        (from: _trip(_at(7, 40), by).startTime, until: by),
      );
    });

    test('is the best alone when that is all there is', () {
      expect(openingSpan(best, [best], by: by), (
        from: best.startTime,
        until: by,
      ));
    });

    test('leaves out what is further off than the best takes', () {
      expect(
        openingSpan(best, [
          _trip(_at(7, 14), _at(8, 10)),
          best,
        ], by: _at(9, 31)),
        (from: best.startTime, until: best.endTime),
      );
    });

    test('is the first to arrive itself when none is in time', () {
      final late = _trip(_at(8, 30), _at(9, 10));
      expect(openingSpan(late, [_trip(_at(8, 10), _at(9, 20)), late], by: by), (
        from: late.startTime,
        until: late.endTime,
      ));
    });
  });
}
