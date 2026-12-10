import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/plan_segments.dart';

/// The plans keeping their times, by letter, in a switcher of [width].
String _full(int count, {required double width, int selected = 0}) {
  final full = plansWithTimes(
    count: count,
    selected: selected,
    width: width,
    fullWidth: 100,
    letterWidth: 40,
  );
  expect(full, hasLength(count));
  return [
    for (final (i, shown) in full.indexed)
      if (shown) String.fromCharCode('A'.codeUnitAt(0) + i),
  ].join();
}

void main() {
  test('every plan keeps its times while they fit', () {
    expect(_full(3, width: 300), 'ABC');
    expect(_full(1, width: 300), 'A');
    expect(_full(0, width: 300), '');
  });

  test('the last plans give theirs up first, and only as many as needed', () {
    expect(_full(3, width: 299), 'AB');
    expect(_full(4, width: 340), 'ABC');
    expect(_full(4, width: 339), 'AB');
  });

  test('the open plan keeps its times wherever it stands', () {
    expect(_full(4, width: 339, selected: 3), 'AD');
    expect(_full(4, width: 279, selected: 2), 'C');
  });

  test('with no room at all the open plan is the one left', () {
    expect(_full(6, width: 50, selected: 1), 'B');
  });

  group('the open plan in a row that scrolls', () {
    double? open(int count, double width) => scrollingOpenWidth(
      count: count,
      width: width,
      fullWidth: 100,
      letterWidth: 40,
    );

    test('only once the letters beside it no longer fit', () {
      expect(open(4, 220), isNull);
      expect(open(4, 219), isNotNull);
      expect(open(1, 100), isNull);
    });

    test('leaves the last letter in view cut in half', () {
      // 2.5 letters beside it, then 1.5 where 2.5 would squeeze it.
      expect(open(9, 200), 100);
      expect(open(9, 199), 139);
      expect(open(4, 219), 119);
    });

    test('gives way to half a letter where there is no room', () {
      expect(open(9, 100), 80);
      expect(open(2, 110), 90);
    });
  });
}
