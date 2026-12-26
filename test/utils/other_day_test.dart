import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/utils/other_day.dart';

/// A Sunday.
DateTime _sun(int hour, [int minute = 0, int second = 0]) =>
    DateTime(2026, 12, 27, hour, minute, second);
DateTime _mon(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 28, hour, minute);
DateTime _tue(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 29, hour, minute);
DateTime _sat(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 26, hour, minute);

TimeSelection _leaveAt(DateTime time) =>
    TimeSelection(dateTime: time, isArriveBy: false);
TimeSelection _arriveBy(DateTime time) =>
    TimeSelection(dateTime: time, isArriveBy: true);

void main() {
  group('nearestOnOtherDay, leaving', () {
    test('is the first result when all are on later days', () {
      expect(
        nearestOnOtherDay(_leaveAt(_sun(9)), [_mon(6), _mon(5, 12)]),
        _mon(5, 12),
      );
    });

    test('is nothing once one leaves on the day asked for', () {
      expect(
        nearestOnOtherDay(_leaveAt(_sun(9)), [_sun(23, 59), _mon(0)]),
        isNull,
      );
    });

    test('midnight starts the other day', () {
      expect(nearestOnOtherDay(_leaveAt(_sun(23, 59)), [_mon(0)]), _mon(0));
    });

    test('is nothing without results', () {
      expect(nearestOnOtherDay(_leaveAt(_sun(9)), []), isNull);
    });

    test('trips before the time asked for do not count', () {
      // Paged back to: the morning's buses do not help from 18:00 on.
      final asked = _leaveAt(_sun(18));
      expect(nearestOnOtherDay(asked, [_sun(10), _mon(5)]), _mon(5));
      expect(nearestOnOtherDay(asked, [_sat(10), _sun(10)]), isNull);
    });

    test('a trip in the very minute asked for counts', () {
      // "Now" has seconds, and the planner's times do not.
      expect(
        nearestOnOtherDay(_leaveAt(_sun(9, 0, 40)), [_sun(9), _mon(5)]),
        isNull,
      );
    });

    test('compares days on the rider’s clock', () {
      expect(
        nearestOnOtherDay(_leaveAt(_sun(9)), [_sun(23, 30).toUtc()]),
        isNull,
      );
      expect(
        nearestOnOtherDay(_leaveAt(_sun(9).toUtc()), [_mon(0, 30).toUtc()]),
        _mon(0, 30).toUtc(),
      );
    });
  });

  group('nearestOnOtherDay, arriving', () {
    test('is the last result when all are on earlier days', () {
      expect(
        nearestOnOtherDay(_arriveBy(_sun(9)), [_sat(20), _sat(23, 10)]),
        _sat(23, 10),
      );
    });

    test('is nothing once one arrives on the day asked for', () {
      expect(nearestOnOtherDay(_arriveBy(_sun(9)), [_sat(20), _sun(0)]), null);
    });

    test('trips after the time asked for do not count', () {
      expect(
        nearestOnOtherDay(_arriveBy(_sun(9)), [_sat(20), _sun(10)]),
        _sat(20),
      );
    });

    test('by midnight means the evening before', () {
      final asked = _arriveBy(_mon(0));
      expect(nearestOnOtherDay(asked, [_sun(23, 40)]), isNull);
      expect(nearestOnOtherDay(asked, [_sat(23, 40)]), _sat(23, 40));
    });

    test('in the night, trains of the evening before count', () {
      for (final asked in [_mon(0, 30), _mon(3, 59)]) {
        expect(nearestOnOtherDay(_arriveBy(asked), [_sun(23, 57)]), isNull);
        expect(
          nearestOnOtherDay(_arriveBy(asked), [_sat(23, 57)]),
          _sat(23, 57),
        );
      }
      // Read off the rider's clock, whatever zone the time is given in.
      expect(
        nearestOnOtherDay(_arriveBy(_mon(0, 30).toUtc()), [_sun(23, 57)]),
        isNull,
      );
    });

    test('from 04:00 on they are another day', () {
      expect(
        nearestOnOtherDay(_arriveBy(_mon(4)), [_sun(23, 57)]),
        _sun(23, 57),
      );
    });

    test('leaving in the night, the evening before has gone', () {
      expect(
        nearestOnOtherDay(_leaveAt(_mon(0, 30)), [_sun(23, 57), _tue(6)]),
        _tue(6),
      );
    });
  });

  group('nothingOnDayText', () {
    test('says the day and from when on', () {
      expect(
        nothingOnDayText(_leaveAt(_sun(9))),
        'No trips on Sun 27 Dec after 09:00',
      );
    });

    test('from midnight on is the whole day', () {
      expect(nothingOnDayText(_leaveAt(_sun(0))), 'No trips on Sun 27 Dec');
    });

    test('says by when for a search by arrival', () {
      expect(
        nothingOnDayText(_arriveBy(_sun(9))),
        'No trips arrive on Sun 27 Dec by 09:00',
      );
    });

    test('names what was looked for', () {
      expect(
        nothingOnDayText(_leaveAt(_sun(9)), things: 'departures'),
        'No departures on Sun 27 Dec after 09:00',
      );
    });
  });
}
