import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/departures_from.dart';

void main() {
  final now = DateTime(2026, 12, 26, 17, 5);

  test('departures are from the journey\'s time while it is ahead', () {
    final ahead = now.add(const Duration(seconds: 1));
    expect(departuresFrom(ahead, now: now), ahead);
    expect(departuresFrom(now, now: now), isNull);
    expect(
      departuresFrom(now.subtract(const Duration(minutes: 1)), now: now),
      isNull,
    );
    expect(departuresFrom(DateTime(2024), now: now), isNull);
  });

  test('a time in UTC is compared and written on the rider\'s clock', () {
    final ahead = DateTime(2026, 12, 26, 17, 20).toUtc();
    expect(departuresFrom(ahead, now: now), ahead);
    expect(
      departuresFromText(ahead, now: now, tz: null),
      'Departures from 17:20',
    );
  });

  test('the heading gives the day only when it is not today', () {
    expect(departuresFromText(null, now: now, tz: null), 'Departures from now');
    expect(
      departuresFromText(DateTime(2026, 12, 26, 23, 59), now: now, tz: null),
      'Departures from 23:59',
    );
    expect(
      departuresFromText(DateTime(2026, 12, 27), now: now, tz: null),
      'Departures from Sun 27 Dec 00:00',
    );
    expect(
      departuresFromText(DateTime(2026, 12, 27, 9, 27), now: now, tz: null),
      'Departures from Sun 27 Dec 09:27',
    );
  });
}
