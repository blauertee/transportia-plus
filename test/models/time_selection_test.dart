import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/time_selection.dart';

final DateTime _now = DateTime(2026, 9, 27, 12);

void main() {
  group('toSearchLabel', () {
    test('the default reads as leaving now', () {
      expect(TimeSelection.now().toSearchLabel(now: _now), 'Leave now');
    });

    test('today goes unsaid', () {
      final leave = TimeSelection(
        dateTime: DateTime(2026, 9, 27, 14, 5),
        isArriveBy: false,
      );
      final arrive = TimeSelection(
        dateTime: DateTime(2026, 9, 27, 14, 5),
        isArriveBy: true,
      );

      expect(leave.toSearchLabel(now: _now), 'Leave 14:05');
      expect(arrive.toSearchLabel(now: _now), 'Arrive 14:05');
    });

    test('another day is named', () {
      final tomorrow = TimeSelection(
        dateTime: DateTime(2026, 9, 28, 8, 15),
        isArriveBy: false,
      );
      final later = TimeSelection(
        dateTime: DateTime(2026, 10, 3, 9, 0),
        isArriveBy: true,
      );

      expect(tomorrow.toSearchLabel(now: _now), 'Leave Tomorrow 8:15');
      expect(later.toSearchLabel(now: _now), 'Arrive Sat 3 Oct 9:00');
    });

    test('a journey’s time, in UTC, reads on the rider’s clock', () {
      final local = DateTime(2026, 9, 27, 14, 5);
      final selection = TimeSelection(
        dateTime: local.toUtc(),
        isArriveBy: false,
      );

      expect(selection.toSearchLabel(now: _now), 'Leave 14:05');
      expect(selection.toApiTimeFormat(), '14:05:00');
      expect(selection.toApiDateFormat(), '20260927');
      // Late in the evening, the UTC day can be another one.
      final lateEvening = TimeSelection(
        dateTime: DateTime(2026, 9, 28, 0, 30).toUtc(),
        isArriveBy: false,
      );
      expect(lateEvening.toSearchLabel(now: _now), 'Leave Tomorrow 0:30');
    });

    test('just before midnight, tomorrow is still named', () {
      final lateNight = DateTime(2026, 9, 27, 23, 59);
      final justAfter = TimeSelection(
        dateTime: DateTime(2026, 9, 28, 0, 1),
        isArriveBy: false,
      );

      expect(justAfter.toSearchLabel(now: lateNight), 'Leave Tomorrow 0:01');
    });
  });
}
