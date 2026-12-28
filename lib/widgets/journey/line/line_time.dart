import 'package:flutter/widgets.dart';

import '../../../theme/readable_text_scaler.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/reported_time.dart';
import '../../../utils/time_utils.dart';
import 'clock_text.dart';
import 'line_row.dart';

/// A row's time, and under it its zone, where that isn't the phone's, and by
/// how much it moved.
class LineTime extends StatelessWidget {
  const LineTime(
    this.time, {
    super.key,
    required this.width,
    this.isLost = false,
    this.format = TextFormats.body,
    this.insteadOf,
  });

  final ReportedTime time;

  /// The room there is up to where a time ends.
  final double width;
  final bool isLost;
  final TextStyle format;

  /// When the journey that broke would have been here.
  final ReportedTime? insteadOf;

  static bool hasNote(
    ReportedTime? time, {
    required bool isLost,
    ReportedTime? insteadOf,
  }) =>
      time != null &&
      (insteadOf == null
          ? time.delay != null && !isLost
          : !isSameMinute(insteadOf.shown, time.shown));

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      SizedBox(
        height: isTextLarge(context) ? null : kLineNameHeight,
        child: Center(
          widthFactor: 1,
          child: ClockText(
            time,
            isLost: isLost,
            format: format,
            hasZone: false,
          ),
        ),
      ),
      ClockZone(time),
      if (hasNote(time, isLost: isLost, insteadOf: insteadOf))
        Padding(
          padding: const EdgeInsets.only(right: ClockText.dotRoom),
          // "+1h 15m" is wider than a time.
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                switch (insteadOf) {
                  final lost? => clockDigits(lost.shown, tz: lost.tz),
                  null => formatDelay(time.delay!),
                },
                maxLines: 1,
                style: TextFormats.footnote.copyWith(
                  color: delayNoteColor(),
                  decoration: insteadOf == null
                      ? null
                      : TextDecoration.lineThrough,
                  decorationColor: delayNoteColor(),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}
