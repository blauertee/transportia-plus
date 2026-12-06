import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/log_span.dart';

String _line(String stamp) => '$stamp  4321  4350 I flutter : I/X: y';

void main() {
  final now = DateTime(2026, 12, 6, 15);

  test('spans the oldest and newest stamped lines, whatever their order', () {
    final span = LogSpan.of([
      _line('12-06 14:20:00.000'),
      '--------- beginning of main',
      _line('12-06 14:02:10.500'),
      'a continuation line without a stamp',
      _line('12-06 14:37:59.999'),
    ], now: now)!;

    expect(span.oldest, DateTime(2026, 12, 6, 14, 2, 10, 500));
    expect(span.newest, DateTime(2026, 12, 6, 14, 37, 59, 999));
    expect(span.describe(now: now), 'Logs from 14:02 to 14:37 today');
  });

  test('names both days when the span starts yesterday', () {
    final span = LogSpan.of([
      _line('12-05 23:50:00.000'),
      _line('12-06 00:20:00.000'),
    ], now: now)!;

    expect(span.describe(now: now), 'Logs from 23:50 yesterday to 00:20 today');
  });

  test('gives a date for older days', () {
    final span = LogSpan.of([
      _line('12-01 09:05:00.000'),
      _line('12-01 09:30:00.000'),
    ], now: now)!;

    expect(span.describe(now: now), 'Logs from 09:05 to 09:30 on 1 Dec');
  });

  test('puts a late-December stamp in last year when read on new year', () {
    final newYear = DateTime(2027, 1, 1, 0, 10);
    final span = LogSpan.of([
      _line('12-31 23:55:00.000'),
      _line('01-01 00:05:00.000'),
    ], now: newYear)!;

    expect(span.oldest, DateTime(2026, 12, 31, 23, 55));
    expect(span.newest, DateTime(2027, 1, 1, 0, 5));
    expect(
      span.describe(now: newYear),
      'Logs from 23:55 yesterday to 00:05 today',
    );
  });

  test('a single line spans no time', () {
    final span = LogSpan.of([_line('12-06 14:02:00.000')], now: now)!;

    expect(span.oldest, span.newest);
  });

  test('has no span without a stamped line', () {
    expect(LogSpan.of(const [], now: now), isNull);
    expect(LogSpan.of(const ['--------- beginning of main'], now: now), isNull);
  });
}
