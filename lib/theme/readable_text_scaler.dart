import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'text_formats.dart';

/// The rider's text size, spent where it helps.
///
/// Larger text is for reading what is small: a caption, a track number, a
/// note. A heading reads well as it is, and growing it only takes the room
/// the small text needs. So the smallest text grows by the whole setting,
/// the largest not at all, and what is between by less the larger it is,
/// never so little that a larger text ends up smaller than a lesser one.
///
/// Set once, above every screen, by [ReadableTextScale]; screens do no
/// scaling of their own.
@immutable
class ReadableTextScaler extends TextScaler {
  const ReadableTextScaler(this.system);

  /// What the phone's own setting asks for.
  final TextScaler system;

  /// Text this small and smaller grows by the whole setting, so scaling it
  /// also tells what the setting is.
  static const double _kSmallest = 11;

  /// Android's largest setting. Past it the order of the sizes could no
  /// longer be kept.
  static const double _kMaxSetting = 2;

  /// How much a size grows at [_kMaxSetting], in logical pixels. Straight
  /// lines between these; falling by less than a pixel for each pixel of
  /// size, which is what keeps the sizes in order at every setting.
  static const List<(double size, double growth)> _kGrowth = [
    (_kSmallest, _kSmallest),
    (13, 10),
    (16, 8),
    (20, 5),
    (28, 0),
  ];

  static double _growthOf(double size) {
    if (size <= _kSmallest) return size;
    for (var i = 1; i < _kGrowth.length; i++) {
      final (fromSize, fromGrowth) = _kGrowth[i - 1];
      final (toSize, toGrowth) = _kGrowth[i];
      if (size > toSize) continue;
      final along = (size - fromSize) / (toSize - fromSize);
      return fromGrowth + (toGrowth - fromGrowth) * along;
    }
    return 0;
  }

  @override
  double scale(double fontSize) {
    final setting = system.scale(_kSmallest) / _kSmallest;
    // A rider who wants less text on screen wants it everywhere.
    if (setting <= 1) return system.scale(fontSize);
    final share = (math.min(setting, _kMaxSetting) - 1) / (_kMaxSetting - 1);
    return fontSize + share * _growthOf(fontSize);
  }

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor;

  @override
  bool operator ==(Object other) =>
      other is ReadableTextScaler && other.system == system;

  @override
  int get hashCode => Object.hash(ReadableTextScaler, system);

  @override
  String toString() => 'readable $system';
}

/// Body text grown past this counts as large; see [isTextLarge].
const double _kLargeGrowth = 1.35;

/// How many times its usual size text in [format] is drawn at here, for a
/// layout that has to change once its text has grown too much.
double textGrowthOf(BuildContext context, TextStyle format) {
  final size = format.fontSize!;
  return MediaQuery.textScalerOf(context).scale(size) / size;
}

/// Whether text is drawn so large here that what normally sits side by side
/// in a row needs a line each.
bool isTextLarge(BuildContext context) =>
    textGrowthOf(context, TextFormats.body) > _kLargeGrowth;

/// Everything under this follows the phone's text size through
/// [ReadableTextScaler].
class ReadableTextScale extends StatelessWidget {
  const ReadableTextScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final system = MediaQuery.textScalerOf(context);
    if (system is ReadableTextScaler) return child;
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: ReadableTextScaler(system)),
      child: child,
    );
  }
}
