import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/duration_formatter.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/place_clock.dart';
import '../../../utils/reported_time.dart';
import '../../../utils/time_utils.dart';
import '../../time_text.dart';

/// Text in [color] that reads on the background, in either theme: the app's
/// green, red and orange are made for fills.
Color readableInk(Color color) =>
    ensureContrast(color, AppColors.white, minRatio: 4.5);

/// A clock time in the colours the app gives it, with a dot after it while the
/// operator reports it, so that live never hangs on a colour alone.
class ClockText extends StatelessWidget {
  const ClockText(
    this.time, {
    super.key,
    this.isLost = false,
    this.format = TextFormats.body,
    this.hasZone = true,
  });

  final ReportedTime time;

  /// Struck through: nobody gets there.
  final bool isLost;
  final TextStyle format;

  /// Whether its zone stands after it, where that isn't the phone's; not in a
  /// column of times, which has that under them: [ClockZone].
  final bool hasZone;

  /// What the dot takes after the time.
  static const double dotRoom = 9;
  static const double _dot = 5;
  static const double _lostAlpha = 0.45;

  Color get _color {
    if (isLost) return AppColors.black.withValues(alpha: _lostAlpha);
    final color = spineTimeColor(
      isLive: time.isLive,
      delay: time.delay,
      isArrival: false,
    );
    return time.isLive ? readableInk(color) : color;
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    // Half a clock reading would be worse than a small one.
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            clockDigits(time.shown, tz: time.tz),
            semanticsLabel: spoken(time, isLost: isLost),
            maxLines: 1,
            style: format.copyWith(
              color: color,
              decoration: isLost ? TextDecoration.lineThrough : null,
              decorationColor: color,
            ),
          ),
          if (hasZone)
            if (zoneSign(time.shown, tz: time.tz) case final sign?)
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: ZoneSign(sign),
                ),
              ),
          SizedBox(
            width: dotRoom,
            child: !time.isLive || isLost
                ? null
                : Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      width: _dot,
                      height: _dot,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// "09:31, live, 4m late", "11:31 GMT, live, on time".
  static String spoken(ReportedTime time, {bool isLost = false}) {
    final clock = formatTime(time.shown, tz: time.tz);
    if (isLost) return '$clock, out of reach';
    if (!time.isLive) return clock;
    final delay = time.delay;
    if (delay == null) return '$clock, live, on time';
    final by = formatDuration(delay.inSeconds.abs());
    return '$clock, live, $by ${delay.isNegative ? 'early' : 'late'}';
  }
}

/// The zone of [time] under it in a column of times, clear of the room the dot
/// takes; nothing where it is the phone's.
class ClockZone extends StatelessWidget {
  const ClockZone(this.time, {super.key});

  final ReportedTime time;

  /// What it takes, nothing included.
  static double heightOf(BuildContext context, ReportedTime? time) =>
      time == null || zoneSign(time.shown, tz: time.tz) == null
      ? 0
      : ZoneSign.heightIn(context);

  @override
  Widget build(BuildContext context) =>
      switch (zoneSign(time.shown, tz: time.tz)) {
        final sign? => ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(right: ClockText.dotRoom),
            // "GMT+5:30" is wider than a time.
            child: FittedBox(fit: BoxFit.scaleDown, child: ZoneSign(sign)),
          ),
        ),
        null => const SizedBox.shrink(),
      };
}
