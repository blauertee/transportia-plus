import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/reported_time.dart';
import '../../../utils/time_utils.dart';
import '../../gtfs_fields_row.dart';
import 'clock_text.dart';
import 'line_columns.dart';
import 'line_row.dart';
import 'line_taps.dart';
import 'line_time.dart';
import 'platform_plate.dart';

/// A stop a ride calls at on the way, under it once it is open: a dot on the
/// line, as the rider changes nothing there. A tap opens its departures.
class StopRow extends StatelessWidget {
  const StopRow({
    super.key,
    required this.stop,
    required this.ride,
    required this.columns,
    required this.dot,
    required this.onTap,
  });

  final IntermediateStop stop;
  final Leg ride;
  final LineColumns columns;
  final Widget dot;
  final VoidCallback? onTap;

  bool get _isLost => ride.cancelled || stop.cancelled;

  /// When it gets there and when it leaves again; one of them where those are
  /// the same minute.
  List<ReportedTime> get _times {
    final gotHere = ReportedTime.from(
      stop.arrival,
      stop.scheduledArrival,
      isLive: ride.realTime,
      tz: stop.tz,
    );
    final leaves = ReportedTime.from(
      stop.departure,
      stop.scheduledDeparture,
      isLive: ride.realTime,
      tz: stop.tz,
    );
    if (gotHere != null &&
        leaves != null &&
        isSameMinute(gotHere.shown, leaves.shown)) {
      return [leaves];
    }
    return [?gotHere, ?leaves];
  }

  @override
  Widget build(BuildContext context) {
    final times = _times;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: LineRow(
        columns: columns,
        minHeight: math.max(kLineTarget, _clocksHeight(context, times)),
        spoken: [
          for (final time in times) ClockText.spoken(time, isLost: _isLost),
          stop.name,
          if (_track case final track?) 'Track $track',
          if (stop.cancelled) 'skipped',
        ].join(', '),
        spokenTap: onTap == null ? null : const LineTap(LineTapKind.departures),
        spokenHint: 'see departures here',
        onSpokenTap: (_) => onTap?.call(),
        marks: [(x: columns.line, dy: 0, child: dot)],
        time: times.isEmpty ? null : _clocks(times),
        trailing: _track == null ? null : PlatformPlate.quiet(_track),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              stop.name,
              style: TextFormats.subheadline.copyWith(
                color: _isLost ? AppColors.faint : AppColors.black,
              ),
            ),
            if (stop.cancelled)
              Text(
                'CANCELLED',
                style: TextFormats.caption.copyWith(color: AppColors.cancelled),
              ),
            GtfsFieldsRow(fields: {'stop': stop.stopId}),
          ],
        ),
      ),
    );
  }

  String? get _track {
    final track = stop.track?.trim() ?? '';
    return track.isEmpty ? null : track;
  }

  static const double _lineHeight = 1.4;

  double _clocksHeight(BuildContext context, List<ReportedTime> times) {
    if (times.isEmpty) return 0;
    final lines =
        times.length + (LineTime.hasNote(times.last, isLost: _isLost) ? 1 : 0);
    final size = MediaQuery.textScalerOf(
      context,
    ).scale(TextFormats.footnote.fontSize!);
    return lines * size * _lineHeight + ClockZone.heightOf(context, times.last);
  }

  /// Both under each other, and the delay the rider acts on under the last.
  Widget _clocks(List<ReportedTime> times) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      for (final time in times.take(times.length - 1))
        ClockText(
          time,
          isLost: _isLost,
          format: TextFormats.footnote,
          hasZone: false,
        ),
      LineTime(
        times.last,
        width: columns.timesEnd,
        isLost: _isLost,
        format: TextFormats.footnote,
      ),
    ],
  );
}

/// A stop on the line of the ride that calls there. Small and plain on purpose:
/// it must not compete with the rings, which mark places the rider acts at.
class StopDot extends StatelessWidget {
  const StopDot({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: JourneyMetrics.minorDot,
    height: JourneyMetrics.minorDot,
    decoration: BoxDecoration(
      color: AppColors.white,
      shape: BoxShape.circle,
      border: Border.all(color: color, width: JourneyMetrics.stroke),
    ),
  );
}
