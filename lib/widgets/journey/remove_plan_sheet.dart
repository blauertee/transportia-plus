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
import 'journey_bars.dart' show kLostOpacity;
import 'line/clock_text.dart';
import 'line/line_columns.dart';
import 'line/line_layout.dart';
import 'line/line_row.dart';
import 'line/line_strokes.dart';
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
/// Drawn as the itinerary is, with the weight on what the question is about.
/// What stays is the thin line and its small badges. Each way only the plan has
/// stands beside it in full, on a card that is one button: what is on the card
/// goes with a tap, and nothing else. While a finger is on it the trip shows
/// without it.
///
/// It answers with the sections whose [TripSection.goes] is to go.
class RemovePlanSheet extends StatefulWidget with Sheet<Set<TripSection>> {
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
  State<RemovePlanSheet> createState() => _RemovePlanSheetState();
}

class _RemovePlanSheetState extends State<RemovePlanSheet> {
  /// What a finger is on.
  Set<TripSection> _pressed = const {};

  void _press(Set<TripSection> sections) => setState(() => _pressed = sections);

  @override
  Widget build(BuildContext context) {
    final own = {
      for (final section in widget.sections)
        if (section.goes != null) section,
    };
    return ActionSheetCard(
      title: 'Remove Plan ${widget.letter}',
      leading: PlanSign(widget.letter),
      options: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: _TripPicture(
            sections: widget.sections,
            pressed: _pressed,
            onPress: _press,
            onRemove: (section) => widget.answer(context, {section}),
          ),
        ),
      ],
      last: Listener(
        onPointerDown: (_) => _press(own),
        onPointerUp: (_) => _press(const {}),
        onPointerCancel: (_) => _press(const {}),
        child: SheetOption.destructive(
          icon: UiIcons.remove,
          // How many, as they may not all be in view.
          title: own.length == 2 ? 'Remove both' : 'Remove all ${own.length}',
          onTap: () => widget.answer(context, own),
        ),
      ),
    );
  }
}

class _TripPicture extends StatelessWidget {
  const _TripPicture({
    required this.sections,
    required this.pressed,
    required this.onPress,
    required this.onRemove,
  });

  final List<TripSection> sections;
  final Set<TripSection> pressed;
  final ValueChanged<Set<TripSection>> onPress;
  final ValueChanged<TripSection> onRemove;

  /// Above and below what is ridden from one place to the next: the same for
  /// every ride, however long it takes, as on the itinerary.
  static const double _stepRoom = 6;

  @override
  Widget build(BuildContext context) {
    final columns = LineColumns.of(context, hasSigns: true);
    const room = SizedBox(height: _stepRoom);
    return LineLayout(
      painter: _TripPainter(
        sections: sections,
        pressed: pressed,
        columns: columns,
        accent: AppColors.accentOf(context),
      ),
      children: [
        for (final (i, section) in sections.indexed) ...[
          LineSlot(
            mark: StepMark(i),
            child: _PlaceRow(
              section.from,
              columns: columns,
              icon: i == 0 ? UiIcons.origin : UiIcons.changes,
            ),
          ),
          room,
          _StaysRow(section.stays, columns: columns),
          for (final way in section.alsoStays)
            _StaysRow(way.rides, columns: columns, letter: way.letter),
          if (section.goes case final way?) ...[
            room,
            _GoesCard(
              way: way,
              to: section.to,
              columns: columns,
              isPressed: pressed.contains(section),
              onPress: (isDown) => onPress(isDown ? {section} : const {}),
              onRemove: () => onRemove(section),
            ),
            room,
          ],
          room,
        ],
        LineSlot(
          mark: StepMark(sections.length),
          child: _PlaceRow(
            sections.last.to,
            columns: columns,
            icon: UiIcons.destination,
            arriving: sections.last.stays.last,
          ),
        ),
      ],
    );
  }
}

/// Where the ways part or meet; the last says when the way that stays gets
/// there.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow(
    this.place, {
    required this.columns,
    required this.icon,
    this.arriving,
  });

  final TransitPlace place;
  final LineColumns columns;
  final IconData icon;
  final Leg? arriving;

  @override
  Widget build(BuildContext context) => LineRow(
    columns: columns,
    minHeight: JourneyMetrics.ring,
    marks: [
      (
        x: columns.line,
        dy: 0,
        child: StepRing(icon: icon, color: kStreetLegColor),
      ),
    ],
    time: switch (arriving) {
      final ride? => ClockText(
        ReportedTime.from(
          ride.endTime,
          ride.scheduledEndTime,
          isLive: ride.realTime,
          tz: ride.to.tz,
        )!,
        hasZone: false,
      ),
      null => null,
    },
    body: PlaceName(place.name, style: AppText.bodyMuted),
  );
}

/// What stays whatever is tapped: on the line, or for a further plan beside it.
class _StaysRow extends StatelessWidget {
  const _StaysRow(this.rides, {required this.columns, this.letter});

  final List<Leg> rides;
  final LineColumns columns;

  /// The further plan's; null for the way the line is.
  final String? letter;

  static const double _height = 32;

  @override
  Widget build(BuildContext context) {
    final leaves = _leaves(rides.first);
    final letter = this.letter;
    return MergeSemantics(
      child: LineRow(
        columns: columns,
        minHeight: _height,
        time: letter == null ? ClockText(leaves, hasZone: false) : null,
        marks: [
          if (letter != null)
            (x: columns.signs, dy: 0, child: PlanSign(letter)),
        ],
        body: _Badges(
          rides,
          isSmall: true,
          leaves: letter == null ? null : leaves,
        ),
      ),
    );
  }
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

/// A way that can go, in full, and all of it one button.
class _GoesCard extends StatelessWidget {
  const _GoesCard({
    required this.way,
    required this.to,
    required this.columns,
    required this.isPressed,
    required this.onPress,
    required this.onRemove,
  });

  final SectionWay way;
  final TransitPlace to;
  final LineColumns columns;
  final bool isPressed;
  final ValueChanged<bool> onPress;
  final VoidCallback onRemove;

  /// From its edge to the middle of its line.
  static const double _toLine = 17;
  static const double _right = 12;
  static const double _radius = 12;
  static const double _padding = 11;
  static const double _least = 52;

  @override
  Widget build(BuildContext context) {
    final isStacked = isTextLarge(context);
    final leaves = _leaves(way.rides.first);
    final left = columns.signs - _toLine;
    final later = way.later;
    return Semantics(
      container: true,
      button: true,
      label: spokenWords(_spoken(leaves)),
      onTap: onRemove,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => onPress(true),
        onTapUp: (_) => onPress(false),
        onTapCancel: () => onPress(false),
        onTap: onRemove,
        child: Padding(
          padding: EdgeInsets.only(left: left, right: _right),
          // The dashes behind don't show through what is fading.
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(_radius),
            ),
            child: Opacity(
              opacity: isPressed ? kLostOpacity : 1,
              child: CustomPaint(
                painter: _CardPainter(
                  rides: way.rides,
                  line: _toLine,
                  radius: _radius,
                  accent: AppColors.accentOf(context),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: _least),
                  child: Row(
                    children: [
                      SizedBox(
                        width: _toLine * 2,
                        child: Center(child: PlanSign(way.letter)),
                      ),
                      SizedBox(width: columns.text - columns.signs - _toLine),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: _padding,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 5,
                            children: [
                              _Badges(way.rides, leaves: leaves),
                              if (later != null) _arrival(later),
                              if (isStacked) const _RemoveWord(),
                            ],
                          ),
                        ),
                      ),
                      if (!isStacked) ...[
                        const SizedBox(width: 6),
                        const _RemoveWord(),
                      ],
                      const SizedBox(width: _padding),
                    ],
                  ),
                ),
              ),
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
    'Remove ${way.rides.map(rideLabel).join(' and ')}',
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

/// Each of [rides] in its colour, for as much of the line as it takes of the
/// time they take together.
void _paintRides(
  Canvas canvas,
  List<Leg> rides, {
  required double x,
  required double from,
  required double to,
  required double width,
  required Color accent,
}) {
  int secondsOf(Leg ride) =>
      math.max(1, ride.endTime.difference(ride.startTime).inSeconds);
  final all = rides.fold(0, (sum, ride) => sum + secondsOf(ride));
  var top = from;
  for (final ride in rides) {
    final bottom = top + (to - from) * secondsOf(ride) / all;
    paintSolid(canvas, x, top, bottom, rideInk(ride, accent), width);
    top = bottom;
  }
}

/// The card of a way that can go, and its line across it.
class _CardPainter extends CustomPainter {
  const _CardPainter({
    required this.rides,
    required this.line,
    required this.radius,
    required this.accent,
  });

  final List<Leg> rides;

  /// Where across the card the line runs.
  final double line;
  final double radius;
  final Color accent;

  static const double _fill = 0.05;
  static const double _edge = 0.28;
  static const double _stroke = 1.3;

  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(_stroke / 2),
      Radius.circular(radius),
    );
    canvas
      ..drawRRect(
        card,
        Paint()..color = AppColors.black.withValues(alpha: _fill),
      )
      ..drawRRect(
        card,
        Paint()
          ..color = AppColors.black.withValues(alpha: _edge)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _stroke,
      );
    _paintRides(
      canvas,
      rides,
      x: line,
      from: 0,
      to: size.height,
      width: kLineWidth,
      accent: accent,
    );
  }

  // Its colours follow the theme.
  @override
  bool shouldRepaint(_CardPainter old) => true;
}

/// The way that stays, as the line of its rides, and the others as dashes off
/// it and back on.
class _TripPainter extends LinePainter {
  const _TripPainter({
    required this.sections,
    required this.pressed,
    required this.columns,
    required this.accent,
  });

  final List<TripSection> sections;
  final Set<TripSection> pressed;
  final LineColumns columns;
  final Color accent;

  static const double _radius = JourneyMetrics.ring / 2;

  /// The line of what stays, beside one that can go.
  static const double _thin = 2.5;

  /// Where a way leaves a ring and gets back to one, as on the itinerary.
  static const Offset _shoulder = Offset(11, 12);

  static const double _bend = 26;

  @override
  void paint(Canvas canvas, Size size, Map<LineMark, Rect> rows) {
    double ring(int place) => rows[StepMark(place)]!.center.dy;
    for (final (i, section) in sections.indexed) {
      final (from, to) = (ring(i), ring(i + 1));
      _paintRides(
        canvas,
        section.stays,
        x: columns.line,
        from: from + _radius,
        to: to - _radius,
        width: pressed.contains(section) ? kLineWidth : _thin,
        accent: accent,
      );
      if (section.goes == null && section.alsoStays.isEmpty) continue;
      final isLeaving = pressed.contains(section) && section.alsoStays.isEmpty;
      paintDashes(
        canvas,
        _loop(from, to),
        kStreetLegColor.withValues(alpha: isLeaving ? kLostOpacity : 1),
      );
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
