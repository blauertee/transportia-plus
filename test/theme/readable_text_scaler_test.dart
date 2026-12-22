import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/theme/readable_text_scaler.dart';

/// Every size the app writes in, and those between and beyond.
final List<double> _sizes = [for (var s = 6.0; s <= 40; s += 0.5) s];

ReadableTextScaler _at(double setting) =>
    ReadableTextScaler(TextScaler.linear(setting));

/// Android 14's own scaling, which grows large text by less than small.
class _NonLinear extends TextScaler {
  const _NonLinear();

  @override
  double scale(double fontSize) => fontSize < 14 ? fontSize * 2 : fontSize + 14;

  @override
  double get textScaleFactor => 2;
}

void main() {
  test('the normal setting changes nothing', () {
    for (final size in _sizes) {
      expect(_at(1).scale(size), size);
    }
  });

  test('a smaller setting shrinks everything alike', () {
    for (final size in _sizes) {
      expect(_at(0.85).scale(size), closeTo(size * 0.85, 1e-9));
    }
  });

  test('larger settings keep the sizes in order, and shrink none', () {
    for (final setting in [1.1, 1.3, 1.5, 2.0, 3.5]) {
      final scaler = _at(setting);
      for (var i = 0; i < _sizes.length; i++) {
        expect(scaler.scale(_sizes[i]), greaterThanOrEqualTo(_sizes[i]));
        if (i == 0) continue;
        expect(
          scaler.scale(_sizes[i]),
          greaterThan(scaler.scale(_sizes[i - 1])),
          reason: '${_sizes[i]} against ${_sizes[i - 1]} at $setting',
        );
      }
    }
  });

  test('the smallest text takes the whole setting, a title none of it', () {
    expect(_at(2).scale(11), 22);
    expect(_at(1.3).scale(11), closeTo(14.3, 1e-9));
    expect(_at(2).scale(28), 28);
    expect(_at(2).scale(34), 34);
  });

  test('body text grows by half and more, a heading by a third at most', () {
    expect(_at(2).scale(14) / 14, greaterThan(1.5));
    expect(_at(2).scale(16) / 16, greaterThanOrEqualTo(1.5));
    expect(_at(2).scale(18) / 18, lessThan(1.37));
    expect(_at(2).scale(20) / 20, lessThanOrEqualTo(1.25));
  });

  test('past the largest setting it stops growing', () {
    for (final size in _sizes) {
      expect(_at(3).scale(size), _at(2).scale(size));
    }
  });

  test('takes the setting from a phone that already scales unevenly', () {
    const scaler = ReadableTextScaler(_NonLinear());
    for (final size in _sizes) {
      expect(scaler.scale(size), _at(2).scale(size));
    }
  });

  testWidgets('is applied once, however deep it is asked for', (tester) async {
    late TextScaler seen;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: ReadableTextScale(
          child: ReadableTextScale(
            child: Builder(
              builder: (context) {
                seen = MediaQuery.textScalerOf(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      ),
    );

    expect(seen, _at(2));
  });
}
