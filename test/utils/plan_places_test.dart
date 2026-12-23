import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/plan_places.dart';

/// A plan from and to a point so many kilometres north of others.
SavedTrip _plan(double from, double to) {
  Map<String, dynamic> place(double km) => {
    'name': 'km $km',
    'lat': 52 + km / 111.2,
    'lon': 13.4,
    'level': 0,
  };
  return SavedTrip.fromItinerary(
    itinerary: Itinerary.fromJson({
      'duration': 600,
      'startTime': '2026-05-02T09:00:00Z',
      'endTime': '2026-05-02T09:10:00Z',
      'transfers': 0,
      'legs': [
        {
          'mode': 'BUS',
          'from': place(from),
          'to': place(to),
          'startTime': '2026-05-02T09:00:00Z',
          'endTime': '2026-05-02T09:10:00Z',
          'duration': 600,
          'tripId': '$from-$to',
        },
      ],
    }),
  );
}

List<String> _marks(List<(double, double)> plans) => [
  for (final mark in placeMarksOf([
    for (final (from, to) in plans) _plan(from, to),
  ]))
    '${mark.start ?? '-'}${mark.end ?? '-'}',
];

void main() {
  test('none while every plan goes the same way, or there is none', () {
    expect(_marks([(0, 50), (0, 50)]), ['--', '--']);
    expect(_marks([(0, 50)]), ['--']);
    expect(_marks([]), isEmpty);
  });

  test('on every plan, but only on the side that differs', () {
    expect(_marks([(0, 50), (0, 50), (0, 20)]), ['-a', '-a', '-b']);
    expect(_marks([(0, 50), (5, 50)]), ['1-', '2-']);
  });

  test('Plan A is 1 and a, further places in the order they come', () {
    expect(_marks([(0, 50), (0, 20), (20, 50), (20, 30), (0, 30)]), [
      '1a',
      '1b',
      '2a',
      '2c',
      '1c',
    ]);
  });

  test('places within a kilometre are one', () {
    expect(_marks([(0, 50), (0.9, 50.9)]), ['--', '--']);
    expect(_marks([(0, 50), (1.1, 50)]), ['1-', '2-']);
  });

  test('numbers go on past z', () {
    final marks = _marks([for (var i = 0; i < 28; i++) (0, 50 + i * 2.0)]);
    expect(marks[25], '-z');
    expect(marks[26], '-27');
    expect(marks.toSet(), hasLength(28));
  });
}
