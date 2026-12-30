import 'package:flutter/widgets.dart';

import 'leg_helper.dart';

/// What a vehicle's marker on the map shows: its line's name where that is
/// short enough, or else the icon of its mode.
class VehicleMarkerVisual {
  const VehicleMarkerVisual.text(String this.text) : icon = null;
  const VehicleMarkerVisual.icon(IconData this.icon) : text = null;

  /// For a vehicle of the line called [label], running as [mode].
  factory VehicleMarkerVisual.of({
    required String label,
    required String mode,
  }) {
    final condensed = label.replaceAll(RegExp(r'\s+'), '');
    if (condensed.isNotEmpty && condensed.length <= _kMaxTextLength) {
      return VehicleMarkerVisual.text(condensed);
    }
    return VehicleMarkerVisual.icon(getLegIcon(mode));
  }

  /// A longer name does not fit the marker.
  static const int _kMaxTextLength = 4;

  final String? text;
  final IconData? icon;

  /// The name of the map image this is drawn as in [color].
  ///
  /// The map draws each name once, so it holds everything that is drawn: were
  /// a letter dropped, one line would show another's name.
  String imageId(Color color) {
    final argb = color.toARGB32().toRadixString(16).padLeft(8, '0');
    final face = switch (text) {
      final text? => 'line-${Uri.encodeComponent(text)}',
      null => 'icon-${icon!.codePoint}',
    };
    return 'vehicle-$argb-$face';
  }
}
