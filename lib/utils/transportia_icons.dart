import 'package:flutter/widgets.dart';

/// The glyphs Lucide does not have, drawn by its rules so they can stand
/// beside its own.
///
/// The drawings are in `assets/icons/`; `tool/build_icon_font.py` turns them
/// into the font.
abstract final class TransportiaIcons {
  static const String _family = 'TransportiaIcons';

  /// A tram from the front, with the pantograph on its roof that tells it
  /// from a suburban train.
  static const IconData tram = IconData(0xe000, fontFamily: _family);

  /// A train seat struck through: no seat to reserve.
  static const IconData seatOff = IconData(0xe001, fontFamily: _family);

  /// The Mesh: journeys side by side, and one that changes from a line to the
  /// next between its two stops.
  static const IconData mesh = IconData(0xe002, fontFamily: _family);
}
