import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/result_marks.dart';

import '../support/journey_fixtures.dart';
import '../support/trip_plans_fixture.dart';

final _nine = DateTime.utc(2030, 5, 1, 9);
final _before = DateTime.utc(2030, 5, 1, 8);

/// A journey leaving [leaves] minutes past nine and taking [takes], with
/// [changes] changes of a minute each.
Itinerary _journey(int leaves, Duration takes, {int changes = 0}) {
  const change = Duration(minutes: 1);
  final riding = takes - change * changes;
  return journey(
    departure: _nine.add(Duration(minutes: leaves)),
    rides: [
      for (var i = 0; i <= changes; i++)
        FixtureRide(
          i.isEven ? hauptbahnhof : ostkreuz,
          i.isEven ? ostkreuz : hauptbahnhof,
          tripId: 'r$leaves-$i',
          length: riding ~/ (changes + 1),
          changeAfter: change,
        ),
    ],
  );
}

Duration _min(int minutes) => Duration(minutes: minutes);

List<Set<ResultMark>> _marks(List<Itinerary> results, {DateTime? now}) {
  final marks = ResultMarks.of(results, now: now ?? _before);
  return results.map(marks.of).toList();
}

void main() {
  test('marks the shortest, the first to arrive and the fewest changes', () {
    expect(
      _marks([
        _journey(0, _min(60), changes: 2),
        _journey(30, _min(40), changes: 1),
        _journey(40, _min(90)),
      ]),
      [
        {ResultMark.earliest},
        {ResultMark.shortest},
        {ResultMark.fewestChanges},
      ],
    );
  });

  test('one result can be best at everything', () {
    expect(
      _marks([_journey(0, _min(30)), _journey(10, _min(60), changes: 1)]),
      [ResultMark.values.toSet(), isEmpty],
    );
  });

  test('marks all that tie, but not when that is all of them', () {
    // The first two take as long as each other; all three go direct.
    expect(
      _marks([
        _journey(0, _min(30)),
        _journey(10, _min(30)),
        _journey(20, _min(50)),
      ]),
      [
        {ResultMark.shortest, ResultMark.earliest},
        {ResultMark.shortest},
        isEmpty,
      ],
    );
  });

  test('compares the minutes the app prints, not the seconds', () {
    final results = [
      _journey(0, const Duration(minutes: 30, seconds: 40)),
      _journey(0, const Duration(minutes: 30, seconds: 10)),
      _journey(0, const Duration(minutes: 31)),
    ];

    final [first, second, third] = _marks(results);

    expect(first, {ResultMark.shortest, ResultMark.earliest});
    expect(second, first);
    expect(third, isEmpty);
  });

  test('marks nothing with no results or a single one', () {
    expect(_marks([]), isEmpty);
    expect(_marks([_journey(0, _min(30))]), [isEmpty]);
  });

  test('one that has left neither has a mark nor keeps one from another', () {
    final results = [
      _journey(0, _min(20)),
      _journey(10, _min(30)),
      _journey(20, _min(50)),
    ];

    // On the minute it leaves, it has left.
    final marks = _marks(results, now: _nine);

    expect(marks, [
      isEmpty,
      {ResultMark.shortest, ResultMark.earliest},
      isEmpty,
    ]);
  });

  test('one with a cancelled ride is passed over', () {
    final now = tripPlanA().startTime.subtract(const Duration(hours: 1));
    final results = [tripPlanATramCancelled(), tripPlanU5(), tripPlanB()];

    // Cancelled, Plan A would be the first to arrive.
    expect(_marks(results, now: now), [
      isEmpty,
      ResultMark.values.toSet(),
      isEmpty,
    ]);
  });

  test('no marks are none', () {
    expect(ResultMarks.none.of(_journey(0, _min(30))), isEmpty);
  });

  test('says in words that changes are the fewest', () {
    expect(changesLabel(1, {ResultMark.shortest}), '1 change');
    expect(
      changesLabel(0, {ResultMark.fewestChanges}),
      '0 changes, the fewest',
    );
  });
}
