import 'package:flutter/widgets.dart';

/// Glyphs drawn in an icon's place: not text to be read, so sized by the
/// box or icon they stand in rather than by a `TextFormats` format, and
/// drawn at that size whatever the rider's text size.
abstract final class GlyphStyles {
  /// A letter standing for a thing: the "R" for regional trains, a plan's
  /// letter in its tag. As heavy as the icons beside it.
  static TextStyle letter(double size, {Color? color}) => TextStyle(
    fontSize: size,
    fontWeight: FontWeight.w800,
    height: 1,
    color: color,
  );

  /// [icon] painted on a canvas, where there is no [Icon] widget to do it.
  static TextStyle icon(IconData icon, double size, {required Color color}) =>
      TextStyle(
        fontSize: size,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: color,
      );
}
