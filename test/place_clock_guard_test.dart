import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The one place that turns a moment into what a clock shows.
const String _kPlaceClock = 'lib/utils/place_clock.dart';

/// [source] with its comments blanked out, so documentation may name what code
/// may not use.
String _code(String source) => source
    .split('\n')
    .map((line) => line.replaceFirst(RegExp(r'//.*$'), ''))
    .join('\n');

void main() {
  final files = {
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart') && file.path != _kPlaceClock)
        file.path: _code(file.readAsStringSync()),
  };

  test('times are read by the clock of their place, not by the phone’s', () {
    expect(
      [
        for (final MapEntry(key: path, value: code) in files.entries)
          if (RegExp(r'\.toLocal\(\)|\.timeZoneOffset\b').hasMatch(code)) path,
      ],
      isEmpty,
      reason: 'Use clockAt, dayAt or formatTime, with the place’s tz',
    );
  });

  test('digits alone never stand without the sign of their zone', () {
    expect(
      [
        for (final MapEntry(key: path, value: code) in files.entries)
          if (code.contains('clockDigits(') &&
              !RegExp(r'[zZ]oneSign\(|ClockZone\(').hasMatch(code))
            path,
      ],
      isEmpty,
      reason: 'Use formatTime or TimeText, which say it',
    );
  });
}
