import 'package:flutter/painting.dart';

/// The accents the Appearance screen offers, and what each is called.
///
/// Android's launcher icons and start screens are made of them beforehand:
/// run `tool/build_app_icons.py` after a change.
const List<(Color, String)> kAccents = [
  (Color(0xFF007185), 'Teal'),
  (Color(0xFF007AFF), 'Blue'),
  (Color(0xFF34C759), 'Green'),
  (Color(0xFFFF9500), 'Orange'),
  (Color(0xFFFF3B30), 'Red'),
  (Color(0xFFAF52DE), 'Purple'),
  (Color(0xFFFF2D55), 'Pink'),
  (Color(0xFF5856D6), 'Indigo'),
];

final List<Color> kAccentColors = [for (final (color, _) in kAccents) color];
