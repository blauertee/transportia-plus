import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/line_scale.dart';

void main() {
  group('one stretch', () {
    test('that takes longer is longer', () {
      final lengths = [
        for (final minutes in [1.0, 2.0, 5.0, 18.0, 75.0, 480.0])
          stretchLength(minutes),
      ];
      for (var i = 1; i < lengths.length; i++) {
        expect(lengths[i], greaterThan(lengths[i - 1]));
      }
    });

    test('of eight hours still fits on a phone', () {
      expect(stretchLength(8 * 60), lessThan(300));
    });

    test('that takes no time, or less, has no length', () {
      expect(stretchLength(0), 0);
      expect(stretchLength(-3), 0);
    });
  });

  group('the stretches of a line', () {
    test('are as long as their time where nothing needs more', () {
      expect(stretchLengths([6, 75, 3], [0, 0, 0]), [
        stretchLength(6),
        stretchLength(75),
        stretchLength(3),
      ]);
    });

    test('one that takes longer is never shorter, whatever the short one '
        'needs', () {
      final lengths = stretchLengths([3, 6, 75], [200, 0, 0]);
      expect(lengths.first, 200);
      expect(lengths[1], greaterThan(lengths[0]));
      expect(lengths[2], greaterThan(lengths[1]));
    });

    test('two that take the same are the same', () {
      final lengths = stretchLengths([4, 30, 4], [90, 0, 0]);
      expect(lengths[0], 90);
      expect(lengths[2], 90);
    });

    test('a long one that needs room leaves the short ones alone', () {
      final lengths = stretchLengths([4, 30], [0, 400]);
      expect(lengths, [stretchLength(4), 400]);
    });

    test('no time at all takes what it needs, and compares with nothing', () {
      final lengths = stretchLengths([0, 5], [150, 0]);
      expect(lengths, [150, stretchLength(5)]);
    });

    test('none at all are none', () {
      expect(stretchLengths(const [], const []), isEmpty);
    });
  });
}
