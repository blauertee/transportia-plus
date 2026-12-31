import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/leg_helper.dart';
import 'package:transportia/utils/vehicle_marker.dart';

const Color _blue = Color(0xFF007AFF);
const Color _red = Color(0xFFFF3B30);

String _id(String label, {String mode = 'BUS', Color color = _blue}) =>
    VehicleMarkerVisual.of(label: label, mode: mode).imageId(color);

void main() {
  test('lines with different names never share a picture', () {
    for (final (one, other) in [
      ('А', 'Б'), // Cyrillic
      ('А', 'A'), // Cyrillic and Latin
      ('Ü1', '1'),
      ('M+1', 'M1'),
      ('1/2', '12'),
      ('%2B', '+'),
      ('東', '西'),
    ]) {
      expect(_id(one), isNot(_id(other)), reason: '$one and $other');
    }
  });

  test('a line has one picture, however its name is spaced', () {
    expect(_id('Ü1'), _id('Ü1'));
    // Both are drawn as "S1".
    expect(_id('S 1'), _id('S1'));
    expect(_id(' S1 '), _id('S1'));
  });

  test('a name in two colours is two pictures', () {
    expect(_id('Б'), isNot(_id('Б', color: _red)));
    expect(_id('', color: _blue), isNot(_id('', color: _red)));
    expect(_id('1', color: _blue.withAlpha(128)), isNot(_id('1')));
  });

  test('without a name that fits, the icon of the mode is the picture', () {
    for (final label in ['', '  ', 'RE 100']) {
      final visual = VehicleMarkerVisual.of(label: label, mode: 'TRAM');
      expect(visual.text, isNull);
      expect(visual.icon, getLegIcon('TRAM'));
      expect(_id(label, mode: 'TRAM'), _id('', mode: 'TRAM'));
    }
    expect(_id('', mode: 'TRAM'), isNot(_id('', mode: 'BUS')));
    expect(_id('', mode: 'TRAM'), isNot(_id('TRAM')));
  });

  test('a name of four characters still fits', () {
    expect(VehicleMarkerVisual.of(label: 'M 100', mode: 'BUS').text, 'M100');
  });

  test('the id holds nothing but plain characters', () {
    for (final label in ['Б', 'M+1', '{1}', '1:2']) {
      expect(_id(label), matches(RegExp(r'^[A-Za-z0-9%_-]+$')));
    }
  });
}
