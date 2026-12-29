import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/plan_tab_widths.dart';

double _sum(List<double> widths) => widths.fold(0, (sum, w) => sum + w);

void main() {
  test('tabs that fit share the row alike', () {
    expect(planTabWidths([90, 100], 360), [180, 180]);
    expect(planTabWidths([90], 360), [360]);
    expect(planTabWidths(const [], 360), isEmpty);
  });

  test('a long one takes more, the others share what is left', () {
    final widths = planTabWidths([60, 60, 180], 360);
    expect(_sum(widths), closeTo(360, 0.01));
    expect(widths[2], greaterThan(widths[0]));
    expect(widths[0], greaterThanOrEqualTo(60));
  });

  test('what does not fit scrolls, and the edge cuts a tab in two', () {
    for (final contents in [
      [100.0, 100.0, 100.0, 100.0],
      [150.0, 110.0, 130.0],
      [90.0, 90.0, 90.0, 90.0, 90.0],
    ]) {
      const room = 330.0;
      final widths = planTabWidths(contents, room);
      expect(_sum(widths), greaterThan(room));
      var left = room;
      for (final width in widths) {
        if (width <= left) {
          left -= width;
          continue;
        }
        // Enough of it to be seen, and enough of it gone.
        expect(left, greaterThanOrEqualTo(20), reason: '$contents');
        expect(width - left, greaterThanOrEqualTo(14), reason: '$contents');
        break;
      }
    }
  });

  test('no tab is narrower than what it says', () {
    for (final room in [80.0, 200.0, 330.0, 700.0]) {
      final widths = planTabWidths([120, 60, 150], room);
      expect(widths[0], greaterThanOrEqualTo(120));
      expect(widths[1], greaterThanOrEqualTo(60));
      expect(widths[2], greaterThanOrEqualTo(150));
    }
  });

  test('a tab that fits only just has less beside its text, not a cut', () {
    // 315 and 8 on either side are 3 too many.
    expect(planTabWidths([315, 290], 328).first, lessThanOrEqualTo(328));
    // With room for that it has all of it.
    expect(planTabWidths([305, 290], 328).first, 321);
  });
}
