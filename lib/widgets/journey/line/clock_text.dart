import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/duration_formatter.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/reported_time.dart';
import '../../../utils/time_utils.dart';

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
  });

  final ReportedTime time;

  /// Struck through: nobody gets there.
  final bool isLost;
  final TextStyle format;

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
            formatTime(time.shown),
            semanticsLabel: spoken(time, isLost: isLost),
            maxLines: 1,
            style: format.copyWith(
              color: color,
              decoration: isLost ? TextDecoration.lineThrough : null,
              decorationColor: color,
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

  /// "09:31, live, 4m late".
  static String spoken(ReportedTime time, {bool isLost = false}) {
    final clock = formatTime(time.shown);
    if (isLost) return '$clock, out of reach';
    if (!time.isLive) return clock;
    final delay = time.delay;
    if (delay == null) return '$clock, live, on time';
    final by = formatDuration(delay.inSeconds.abs());
    return '$clock, live, $by ${delay.isNegative ? 'early' : 'late'}';
  }
}
