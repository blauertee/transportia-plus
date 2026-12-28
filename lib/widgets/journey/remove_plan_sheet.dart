import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../navigation/routes.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../theme/journey_metrics.dart';
import '../../theme/readable_text_scaler.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../../utils/journey_colors.dart';
import '../../utils/line_words.dart';
import '../../utils/reported_time.dart';
import '../../utils/station_names.dart';
import '../../utils/time_utils.dart';
import '../sheet_option.dart';
import '../time_text.dart';
import 'line/clock_text.dart';
import 'line/line_columns.dart';
import 'line/line_layout.dart';
import 'line/line_row.dart';
import 'line/line_strokes.dart';
import 'line/line_taps.dart' show BesideLine, kLineTarget;
import 'line/plan_sign.dart';
import 'line/ride_heading.dart';
import 'line/step_ring.dart';

/// Other rides over a [TripSection], and the plan they belong to.
@immutable
class SectionWay {
  const SectionWay({required this.letter, required this.rides, this.later});

  final String letter;

  /// In the order taken, one or more.
  final List<Leg> rides;

  /// On the last section, how much later than the way that stays it gets
  /// there: "10m later".
  final String? later;
}

/// A stretch of a trip between two places where its plans part or meet: what
/// is ridden there once a plan is removed, and what only that plan rides.
@immutable
class TripSection {
  const TripSection({
    required this.from,
    required this.to,
    required this.stays,
    this.alsoStays = const [],
    this.goes,
  });

  final TransitPlace from;
  final TransitPlace to;

  /// The rides of the plan that takes the other's place there.
  final List<Leg> stays;

  /// What further plans ride there instead.
  final List<SectionWay> alsoStays;

  /// The rides no other plan has; null where the plan rides what stays.
  final SectionWay? goes;
}

/// Asks what of a plan is to go, when it is the only one with a way to a train
/// that others ride too and also the only one with a way on from it.
///
/// Drawn as the itinerary is: what stays is the line, and each way of the plan
/// leaves it where the rider would, and is back where they would be. Tapping
/// one removes that alone.
///
/// It answers with the sections whose [TripSection.goes] is to go.
class RemovePlanSheet extends StatelessWidget with Sheet<Set<TripSection>> {
  const RemovePlanSheet({
    super.key,
    required this.letter,
    required this.sections,
  });

  /// The plan to remove.
  final String letter;

  /// The whole trip, in order.
  final List<TripSection> sections;

  @override
  String get routeLabel => 'Remove a plan';

  @override
  Widget build(BuildContext context) {
    final own = {
      for (final section in sections)
        if (section.goes != null) section,
    };
    return ActionSheetCard(
      title: 'Remove Plan $letter',
      leading: PlanSign(letter),
      options: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: _TripPicture(
            sections: sections,
            onRemove: (section) => answer(context, {section}),
          ),
        ),
      ],
      last: SheetOption.destructive(
        icon: UiIcons.remove,
        // How many, as they may not all be in view.
        title: own.length == 2 ? 'Remove both' : 'Remove all ${own.length}',
        onTap: () => answer(context, own),
      ),
    );
  }
}

class _TripPicture extends StatelessWidget {
  const _TripPicture({required this.sections, required this.onRemove});

  final List<TripSection> sections;
  final ValueChanged<TripSection> onRemove;

  static const double _middle = kLineTarget / 2;

  /// A longer ride is a longer line here too, but on a scale that leaves the
  /// whole trip in view on a sheet. Large text needs that room for itself.
  static const double _scale = 1 / 4;

  static double _minutesOf(TripSection section) =>
      section.stays.last.endTime
          .difference(section.stays.first.startTime)
          .inSeconds /
      Duration.secondsPerMinute;

  @override
  Widget build(BuildContext context) {
    final columns = LineColumns.of(context, hasSigns: true);
    final isToScale = !isTextLarge(context);
    return LineLayout(
      painter: _TripPainter(
        sections: sections,
        columns: columns,
        accent: AppColors.accentOf(context),
      ),
      children: [
        for (final (i, section) in sections.indexed) ...[
          LineSlot(
            mark: StepMark(i),
            startsStretch: true,
            minutes: isToScale ? _minutesOf(section) * _scale : null,
            child: _place(
              columns,
              section.from,
              icon: i == 0 ? UiIcons.origin : UiIcons.changes,
            ),
          ),
          LineSlot(
            // By itself it stands halfway down its line.
            share: section.goes == null && section.alsoStays.isEmpty
                ? 1 / 2
                : null,
            child: _stays(columns, section),
          ),
          for (final way in section.alsoStays)
            LineSlot(
              mark: BranchMark(i),
              child: _WayRow(way: way, to: section.to, columns: columns),
            ),
          if (section.goes case final way?)
            LineSlot(
              mark: BranchMark(i),
              child: _WayRow(
                way: way,
                to: section.to,
                columns: columns,
                onRemove: () => onRemove(section),
              ),
            ),
        ],
        LineSlot(
          mark: StepMark(sections.length),
          startsStretch: true,
          child: _place(
            columns,
            sections.last.to,
            icon: UiIcons.destination,
            arriving: sections.last.stays.last,
          ),
        ),
      ],
    );
  }

  /// Where the ways part or meet; the last says when the way that stays gets
  /// there.
  Widget _place(
    LineColumns columns,
    TransitPlace place, {
    required IconData icon,
    Leg? arriving,
  }) => LineRow(
    columns: columns,
    minHeight: JourneyMetrics.ring,
    marks: [
      (
        x: columns.line,
        dy: 0,
        child: StepRing(icon: icon, color: kStreetLegColor),
      ),
    ],
    time: arriving == null
        ? null
        : ClockText(
            ReportedTime.from(
              arriving.endTime,
              arriving.scheduledEndTime,
              isLive: arriving.realTime,
              tz: arriving.to.tz,
            )!,
            hasZone: false,
          ),
    body: PlaceName(
      place.name,
      style: TextFormats.bodyMedium.copyWith(color: AppColors.black),
    ),
  );

  Widget _stays(LineColumns columns, TripSection section) => MergeSemantics(
    child: LineRow(
      columns: columns,
      minHeight: kLineTarget,
      time: ClockText(_leaves(section.stays.first), hasZone: false),
      body: _Badges(section.stays),
    ),
  );
}

ReportedTime _leaves(Leg ride) => ReportedTime.from(
  ride.startTime,
  ride.scheduledStartTime,
  isLive: ride.realTime,
  tz: ride.from.tz,
)!;

/// Rides after each other, by their names.
class _Badges extends StatelessWidget {
  const _Badges(this.rides, {this.isSmall = false, this.leaves});

  final List<Leg> rides;
  final bool isSmall;

  /// When the first leaves, right after it.
  final ReportedTime? leaves;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 6,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      for (final (i, ride) in rides.indexed) ...[
        RideBadge(ride, isSmall: isSmall),
        if (i == 0)
          if (leaves case final leaves?) ClockText(leaves),
      ],
    ],
  );
}

/// A way beside the line; one that can go says so where the itinerary has
/// "Switch".
class _WayRow extends StatelessWidget {
  const _WayRow({
    required this.way,
    required this.to,
    required this.columns,
    this.onRemove,
  });

  final SectionWay way;
  final TransitPlace to;
  final LineColumns columns;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final isStacked = isTextLarge(context);
    final onRemove = this.onRemove;
    final remove = onRemove == null ? null : const _RemoveWord();
    final leaves = _leaves(way.rides.first);
    final later = way.later;
    return Semantics(
      container: true,
      button: onRemove != null,
      label: spokenWords(_spoken(leaves)),
      onTap: onRemove,
      excludeSemantics: true,
      child: BesideLine(
        columns,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onRemove,
          child: LineRow(
            columns: columns,
            minHeight: kLineTarget,
            middle: _TripPicture._middle,
            bodyTop: isStacked ? 6 : 11,
            marks: [(x: columns.signs, dy: 0, child: PlanSign(way.letter))],
            trailing: isStacked ? null : remove,
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                _Badges(way.rides, isSmall: true, leaves: leaves),
                if (later != null) _arrival(later),
                if (isStacked) ?remove,
                const SizedBox(height: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// As the itinerary has it on the row of another way.
  Widget _arrival(String later) => Text.rich(
    TextSpan(
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Icon(UiIcons.destination, size: 14, color: AppColors.muted),
          ),
        ),
        timeSpan(way.rides.last.endTime, tz: way.rides.last.to.tz),
        TextSpan(text: ', $later', style: AppText.bodyMuted),
      ],
    ),
    style: AppText.body,
  );

  String _spoken(ReportedTime leaves) => [
    '${onRemove == null ? '' : 'Remove '}'
        '${way.rides.map(rideLabel).join(' and ')}',
    ClockText.spoken(leaves),
    'to ${shortStationName(to.name)}',
    if (way.later case final later?)
      'there at '
          '${formatTime(way.rides.last.endTime, tz: way.rides.last.to.tz)}, '
          '$later',
    'Plan ${way.letter}',
  ].join(', ');
}

class _RemoveWord extends StatelessWidget {
  const _RemoveWord();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 5,
    children: [
      Icon(UiIcons.remove, size: 16, color: AppColors.destructive),
      Text(
        'Remove',
        style: TextFormats.footnote.copyWith(color: AppColors.destructive),
      ),
    ],
  );
}

/// The way that stays, as the line of its rides, and the others as dashes off
/// it and back on.
class _TripPainter extends LinePainter {
  const _TripPainter({
    required this.sections,
    required this.columns,
    required this.accent,
  });

  final List<TripSection> sections;
  final LineColumns columns;
  final Color accent;

  static const double _radius = JourneyMetrics.ring / 2;

  /// Where a way leaves a ring and gets back to one, as on the itinerary.
  static const Offset _shoulder = Offset(11, 12);

  static const double _bend = 26;

  @override
  void paint(Canvas canvas, Size size, Map<LineMark, Rect> rows) {
    double ring(int place) => rows[StepMark(place)]!.center.dy;
    for (final (i, section) in sections.indexed) {
      final (from, to) = (ring(i), ring(i + 1));
      _paintRides(canvas, section.stays, from + _radius, to - _radius);
      if (section.goes == null && section.alsoStays.isEmpty) continue;
      paintDashes(canvas, _loop(from, to), kStreetLegColor);
    }
  }

  /// Each in its colour, for as much of the line as it takes of the time.
  void _paintRides(Canvas canvas, List<Leg> rides, double from, double to) {
    int secondsOf(Leg ride) =>
        math.max(1, ride.endTime.difference(ride.startTime).inSeconds);
    final all = rides.fold(0, (sum, ride) => sum + secondsOf(ride));
    var top = from;
    for (final ride in rides) {
      final bottom = top + (to - from) * secondsOf(ride) / all;
      paintSolid(
        canvas,
        columns.line,
        top,
        bottom,
        rideInk(ride, accent),
        kLineWidth,
      );
      top = bottom;
    }
  }

  Path _loop(double from, double to) {
    final leaves = Offset(columns.line, from) + _shoulder;
    final returns = Offset(columns.line, to) + _shoulder.scale(1, -1);
    final (down, up) = (leaves.dy + _bend, returns.dy - _bend);
    final x = columns.signs;
    return Path()
      ..moveTo(leaves.dx, leaves.dy)
      ..cubicTo(
        leaves.dx,
        leaves.dy + _bend / 2,
        x,
        leaves.dy + _bend / 2,
        x,
        down,
      )
      ..lineTo(x, up)
      ..cubicTo(
        x,
        up + _bend / 2,
        returns.dx,
        up + _bend / 2,
        returns.dx,
        returns.dy,
      );
  }
}
