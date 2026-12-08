import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/ride_columns.dart';

import 'support/trip_plans_fixture.dart';

List<Leg> _rides(Itinerary itinerary) => [
  for (final leg in itinerary.legs)
    if (leg.isRide) leg,
];

/// Each plan's rides by name, in their columns: '' where a plan has none.
List<List<String>> _grid(List<Itinerary> plans) {
  final rides = [for (final plan in plans) _rides(plan)];
  final columns = RideColumns.align(rides);
  return [
    for (final (p, planRides) in rides.indexed)
      [
        for (var c = 0; c < columns.count; c++)
          switch (columns.slots[p].indexOf(c)) {
            -1 => '',
            final r => planRides[r].displayName ?? '?',
          },
      ],
  ];
}

void main() {
  test('the first plan takes a column per ride', () {
    expect(_grid([tripPlanA()]), [
      ['S5', 'ICE 597', '4'],
    ]);
  });

  test('a ride two plans share sits in one column', () {
    // C rides A's S5, then ICE 91 for ICE 597 and a later tram 4.
    expect(_grid([tripPlanA(), tripPlanC()]), [
      ['S5', 'ICE 597', '4'],
      ['S5', 'ICE 91', '4'],
    ]);
  });

  test(
    'a plan with an extra change gets a column for it, where it changes',
    () {
      // B shares no ride, but its S3 and ICE 373 leave where A's S5 and
      // ICE 597 do, and its tram 15 does the tram 4's job: only IC 2235,
      // from Halle, has nothing to line up with.
      expect(_grid([tripPlanA(), tripPlanB()]), [
        ['S5', 'ICE 597', '', '4'],
        ['S3', 'ICE 373', 'IC 2235', '15'],
      ]);
    },
  );

  test('plans line up with each other, not only with the first', () {
    // The U5 plan takes C's ICE 91: one column for both.
    expect(_grid([tripPlanA(), tripPlanC(), tripPlanB(), tripPlanU5()]), [
      ['S5', 'ICE 597', '', '4'],
      ['S5', 'ICE 91', '', '4'],
      ['S3', 'ICE 373', 'IC 2235', '15'],
      ['U5', 'ICE 91', '', '4'],
    ]);
  });

  test('columns stay in order along every plan', () {
    final rides = [
      for (final plan in [tripPlanB(), tripPlanA(), tripPlanC()]) _rides(plan),
    ];
    final columns = RideColumns.align(rides);
    for (final (p, slots) in columns.slots.indexed) {
      expect(slots, hasLength(rides[p].length));
      for (var i = 1; i < slots.length; i++) {
        expect(slots[i], greaterThan(slots[i - 1]));
      }
      expect(slots.every((s) => s >= 0 && s < columns.count), isTrue);
    }
  });

  test('a later plan with more rides than columns adds them at the end', () {
    // A's three rides against B's four, read from B: A fits under it.
    expect(_grid([tripPlanB(), tripPlanA()]), [
      ['S3', 'ICE 373', 'IC 2235', '15'],
      ['S5', 'ICE 597', '', '4'],
    ]);
  });

  test('no plans, and a plan with no rides, take no columns', () {
    expect(RideColumns.align([]).count, 0);
    final walkOnly = RideColumns.align([[]]);
    expect(walkOnly.count, 0);
    expect(walkOnly.slots, [<int>[]]);

    final besideWalk = RideColumns.align([[], _rides(tripPlanA())]);
    expect(besideWalk.count, 3);
    expect(besideWalk.slots, [
      <int>[],
      [0, 1, 2],
    ]);
  });

  group('fitting columns into a row', () {
    double sum(({List<double> widths, double gap}) fit) =>
        fit.widths.fold(0.0, (a, b) => a + b) +
        fit.gap * (fit.widths.length - 1);

    test('columns that fit keep their widths', () {
      final fit = fitColumns([26, 56, 26], 200, gap: 4);
      expect(fit.widths, [26, 56, 26]);
      expect(fit.gap, 4);
    });

    test('columns that don\'t fit come down alike, gaps kept', () {
      // 168 of badges and 12 of gaps into 138: the badges at 3/4.
      final fit = fitColumns([28, 56, 56, 28], 138, gap: 4, minScale: 0.7);
      expect(fit.widths, [21, 42, 42, 21]);
      expect(fit.gap, 4);
    });

    test('past the smallest scale, the widest give the rest', () {
      // At 1/2 each, past the smallest: at 0.75 the badges are 21, 42, 45
      // and 21, and the two wide ones share 112 - 12 - 42 between them.
      final fit = fitColumns([28, 56, 60, 28], 112, gap: 4, minScale: 0.75);
      expect(fit.widths, [21, 29, 29, 21]);
      expect(sum(fit), closeTo(112, 1e-9));
    });

    test('when even the narrow ones must give, all come down evenly', () {
      final fit = fitColumns([28, 56, 28], 38, gap: 4, minScale: 0.75);
      expect(fit.widths, [10, 10, 10]);
      expect(sum(fit), closeTo(38, 1e-9));
    });

    test('with no room for the gaps, everything scales alike', () {
      final fit = fitColumns([20, 40], 3, gap: 4);
      expect(sum(fit), closeTo(3, 1e-9));
      expect(fit.widths[1], closeTo(fit.widths[0] * 2, 1e-9));

      final none = fitColumns([20, 40], 0, gap: 4);
      expect(none.widths, [0, 0]);
      expect(none.gap, 0);
    });

    test('no columns fit anywhere', () {
      final fit = fitColumns([], 0, gap: 4);
      expect(fit.widths, isEmpty);
    });
  });

  group('lineNumberOf', () {
    test('keeps the number of a train', () {
      expect(lineNumberOf('ICE 597'), '597');
      expect(lineNumberOf('IC 2235'), '2235');
      expect(lineNumberOf('RE  1'), '1');
    });

    test('has nothing to keep of a one-word name or one without a number', () {
      expect(lineNumberOf('S5'), isNull);
      expect(lineNumberOf('4'), isNull);
      expect(lineNumberOf(''), isNull);
      expect(lineNumberOf('Bus Express'), isNull);
    });
  });
}
