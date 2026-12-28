import 'package:flutter/widgets.dart';

import '../../../theme/journey_metrics.dart';

/// Where the itinerary's columns stand: times, the line, a sign beside it, and
/// what is said. The same on every row.
@immutable
class LineColumns {
  /// With [hasSigns], the words leave room for a sign beside the line; with
  /// [hasWayOn] for a second line too.
  factory LineColumns.of(
    BuildContext context, {
    bool hasSigns = false,
    bool hasWayOn = false,
  }) {
    final line =
        JourneyMetrics.screenPadding +
        JourneyMetrics.timeColumnOf(context) +
        JourneyMetrics.gutter / 2;
    final wayOn = line + _beside;
    final signs = hasWayOn ? wayOn + _besideWayOn : wayOn;
    return LineColumns._(
      timesEnd: line - JourneyMetrics.gutter / 2 - JourneyMetrics.timeGap,
      line: line,
      wayOn: wayOn,
      signs: signs,
      text: hasSigns
          ? signs + _signReach
          : (hasWayOn ? wayOn : line) +
                JourneyMetrics.gutter / 2 +
                JourneyMetrics.gap,
    );
  }

  const LineColumns._({
    required this.timesEnd,
    required this.line,
    required this.wayOn,
    required this.signs,
    required this.text,
  });

  static const double _beside = 28;
  static const double _besideWayOn = 27;

  /// Half a sign, and a gap to the words.
  static const double _signReach = 18;

  /// Where a time ends; what says it is live comes after that.
  final double timesEnd;

  /// The middle of the line.
  final double line;

  /// The middle of the line of another way, which carries on where this one
  /// breaks.
  final double wayOn;

  /// The middle of the signs beside them.
  final double signs;
  final double text;
}
