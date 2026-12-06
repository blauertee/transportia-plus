import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/location_fix_log.dart';

void main() {
  final now = DateTime.utc(2026, 12, 6, 12);

  String line(double accuracy, Duration age) => locationFixLogLine(
    accuracyMetres: accuracy,
    timestamp: now.subtract(age),
    now: now,
  );

  test('gives accuracy and age, rounded', () {
    expect(line(12.4, const Duration(seconds: 3)), 'accuracy 12 m, 3 s old');
  });

  test('counts minutes, then hours, at their boundaries', () {
    expect(line(5, const Duration(seconds: 59)), 'accuracy 5 m, 59 s old');
    expect(line(5, const Duration(seconds: 60)), 'accuracy 5 m, 1 min old');
    expect(line(5, const Duration(minutes: 59)), 'accuracy 5 m, 59 min old');
    expect(line(5, const Duration(minutes: 60)), 'accuracy 5 m, 1 h old');
  });

  test('a fix stamped ahead of the clock counts as fresh', () {
    expect(line(8, const Duration(seconds: -5)), 'accuracy 8 m, 0 s old');
  });
}
