import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';
import '../utils/place_clock.dart';
import '../utils/time_utils.dart';

/// How the zone of a place looks beside or under its time, everywhere: small
/// and grey, and there only where that clock isn't the phone's.
TextStyle zoneSignStyle() => TextFormats.tiny.copyWith(
  color: AppColors.muted,
  decoration: TextDecoration.none,
);

/// [time] by the clock at [tz], in [style], with its zone small after it where
/// that isn't the phone's: see [formatTime].
TextSpan timeSpan(DateTime time, {required String? tz, TextStyle? style}) =>
    TextSpan(
      children: [
        TextSpan(
          text: clockDigits(time, tz: tz),
          style: style,
        ),
        if (zoneSign(time, tz: tz) case final sign?)
          TextSpan(text: ' $sign', style: zoneSignStyle()),
      ],
    );

/// A time by the clock of its place, on one line; see [timeSpan].
class TimeText extends StatelessWidget {
  const TimeText(this.time, {super.key, required this.tz, required this.style});

  final DateTime time;

  /// The place's time zone, null where it isn't known.
  final String? tz;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Text.rich(
    timeSpan(time, tz: tz, style: style),
    maxLines: 1,
    softWrap: false,
  );
}

/// The zone alone, for under a time in a column that has no room beside it.
class ZoneSign extends StatelessWidget {
  const ZoneSign(this.sign, {super.key});

  /// From [zoneSign].
  final String sign;

  /// What a line of it takes, with the text at the size it has here.
  static double heightIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(TextFormats.tiny.fontSize!) *
      _lineHeight;
  static const double _lineHeight = 1.2;

  @override
  Widget build(BuildContext context) => Text(
    sign,
    maxLines: 1,
    softWrap: false,
    style: zoneSignStyle().copyWith(height: _lineHeight),
  );
}
