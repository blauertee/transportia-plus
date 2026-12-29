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
import '../../utils/duration_formatter.dart';
import '../../utils/line_branches.dart' show laterInWords;
import '../../utils/line_words.dart';
import '../../utils/plan_parts.dart';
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

/// What of a plan the rider takes out of its trip.
sealed class PlanRemovalAnswer {
  const PlanRemovalAnswer();
}

class WholePlanGoes extends PlanRemovalAnswer {
  const WholePlanGoes();
}

/// Only [part] does.
class PartGoes extends PlanRemovalAnswer {
  const PartGoes(this.part);
  final OwnPart part;
}

/// Asks what of a plan is to go, when it is the only one with a way to a train
/// that others ride too and also the only one with a way on from it.
///
/// Drawn as the itinerary is, with the weight on what the question is about.
/// What stays is the thin line and its small badges. Each way only the plan has
/// stands beside it in full, on a card that is one button: what is on the card
/// goes with a tap, and nothing else. While a finger is on it the trip shows
/// without it. A part that can't go by itself has no card.
class RemovePlanSheet extends StatefulWidget with Sheet<PlanRemovalAnswer> {
  const RemovePlanSheet(this.removal, {super.key});

  final PlanRemoval removal;

  @override
  String get routeLabel => 'Remove a plan';

  @override
  State<RemovePlanSheet> createState() => _RemovePlanSheetState();
}

class _RemovePlanSheetState extends State<RemovePlanSheet> {
  /// What a finger is on.
  Set<OwnPart> _pressed = const {};

  void _press(Set<OwnPart> parts) => setState(() => _pressed = parts);

  @override
  Widget build(BuildContext context) {
    final PlanRemoval(:plan, :parts) = widget.removal;
    final letter = plan.letter ?? '';
    return ActionSheetCard(
      title: 'Remove Plan $letter',
      leading: PlanSign(letter),
      options: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: _TripPicture(
            removal: widget.removal,
            pressed: _pressed,
            onPress: _press,
            onRemove: (part) => widget.answer(context, PartGoes(part)),
          ),
        ),
      ],
      last: Listener(
        onPointerDown: (_) => _press(parts.toSet()),
        onPointerUp: (_) => _press(const {}),
        onPointerCancel: (_) => _press(const {}),
        child: SheetOption.destructive(
          icon: UiIcons.remove,
          // How many, as they may not all be in view.
          title: parts.length == 2
              ? 'Remove both'
              : 'Remove all ${parts.length}',
          onTap: () => widget.answer(context, const WholePlanGoes()),
        ),
      ),
    );
  }
}

class _TripPicture extends StatelessWidget {
  const _TripPicture({
    required this.removal,
    required this.pressed,
    required this.onPress,
    required this.onRemove,
  });

  final PlanRemoval removal;
  final Set<OwnPart> pressed;
  final ValueChanged<Set<OwnPart>> onPress;
  final ValueChanged<OwnPart> onRemove;

  /// Above and below what is ridden from one place to the next: the same for
  /// every ride, however long it takes, as on the itinerary.
  static const double _stepRoom = 6;
  static const _room = SizedBox(height: _stepRoom);

  @override
  Widget build(BuildContext context) {
    final sections = removal.sections;
    final columns = LineColumns.of(context, hasSigns: true);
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
          _room,
          ..._ways(section, columns),
          _room,
        ],
        LineSlot(
          mark: StepMark(sections.length),
          child: _PlaceRow(
            sections.last.to,
            columns: columns,
            icon: UiIcons.destination,
            arrives: removal.arrives,
          ),
        ),
      ],
    );
  }

  /// What stays in [section], and under that what can go.
  Iterable<Widget> _ways(TripSection section, LineColumns columns) sync* {
    if (section.stays.isNotEmpty) {
      yield _StaysRow(section.stays, columns: columns);
    } else if (section.walkMinutes case final minutes?) {
      yield _WalkRow(minutes, columns: columns);
    }
    for (final way in section.alsoStays) {
      yield _StaysRow(way.rides, columns: columns, letter: way.letter);
    }
    final part = section.own;
    if (part == null) return;
    final isPressed = pressed.contains(part);
    if (!part.canGo) {
      yield _TiedRow(part.way, columns: columns, isPressed: isPressed);
      return;
    }
    yield _room;
    yield _GoesCard(
      way: part.way,
      columns: columns,
      isPressed: isPressed,
      onPress: (isDown) => onPress(isDown ? {part} : const {}),
      onRemove: () => onRemove(part),
    );
    yield _room;
  }
}

/// Where the ways part or meet; the last says when the way that stays gets
/// there.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow(
    this.name, {
    required this.columns,
    required this.icon,
    this.arrives,
  });

  final String name;
  final LineColumns columns;
  final IconData icon;
  final ReportedTime? arrives;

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
    time: switch (arrives) {
      final time? => _ColumnTime(time),
      null => null,
    },
    body: PlaceName(name, style: AppText.bodyMuted),
  );
}

/// A time beside the line, its zone under it where that isn't the phone's.
class _ColumnTime extends StatelessWidget {
  const _ColumnTime(this.time);

  final ReportedTime time;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [ClockText(time, hasZone: false), ClockZone(time)],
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
    return LineRow(
      columns: columns,
      minHeight: _height,
      spoken: [
        rides.map(rideLabel).join(' and '),
        ClockText.spoken(leaves),
        if (letter != null) 'Plan $letter',
      ].join(', '),
      time: letter == null ? _ColumnTime(leaves) : null,
      marks: [
        if (letter != null) (x: columns.signs, dy: 0, child: PlanSign(letter)),
      ],
      body: _Badges(
        rides,
        isSmall: true,
        leaves: letter == null ? null : leaves,
      ),
    );
  }
}

/// A walk that stays, on the line.
class _WalkRow extends StatelessWidget {
  const _WalkRow(this.minutes, {required this.columns});

  final int minutes;
  final LineColumns columns;

  @override
  Widget build(BuildContext context) => LineRow(
    columns: columns,
    minHeight: _StaysRow._height,
    body: _walkText(minutes),
  );
}

Text _walkText(int minutes) {
  final text = '${formatDuration(minutes * Duration.secondsPerMinute)} walk';
  return Text(
    text,
    semanticsLabel: spokenWords(text),
    style: AppText.bodyMuted,
  );
}

/// A part of the plan that goes only with all of it: beside the line as another
/// plan's way is, with nothing to tap.
class _TiedRow extends StatelessWidget {
  const _TiedRow(this.way, {required this.columns, required this.isPressed});

  final SideWay way;
  final LineColumns columns;
  final bool isPressed;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: isPressed ? kLostOpacity : 1,
    child: LineRow(
      columns: columns,
      minHeight: _StaysRow._height,
      marks: [(x: columns.signs, dy: 0, child: PlanSign(way.letter))],
      spoken: _sideWayInWords(way),
      body: way.rides.isEmpty
          ? _walkText(way.walkMinutes)
          : _Badges(way.rides, isSmall: true, leaves: _leaves(way.rides.first)),
    ),
  );
}

/// "RE1, 08:10, Plan B", "IC 2447, 10:15, there at 11:45, 10m later, Plan B".
String _sideWayInWords(SideWay way) {
  final arrives = way.arrives;
  return [
    if (way.rides.firstOrNull case final first?) ...[
      way.rides.map(rideLabel).join(' and '),
      ClockText.spoken(_leaves(first)),
    ] else
      '${formatDuration(way.walkMinutes * Duration.secondsPerMinute)} walk',
    if (way.from case final from?) 'from ${shortStationName(from)}',
    if (way.to case final to?) 'to ${shortStationName(to)}',
    if (arrives != null) 'there at ${formatTime(arrives.at, tz: arrives.tz)}',
    ?laterInWords(way.later),
    'Plan ${way.letter}',
  ].join(', ');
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
    required this.columns,
    required this.isPressed,
    required this.onPress,
    required this.onRemove,
  });

  final SideWay way;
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
    final elsewhere = _elsewhere;
    return Semantics(
      container: true,
      button: true,
      label: spokenWords('Remove ${_sideWayInWords(way)}'),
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
                              if (elsewhere != null)
                                Text(elsewhere, style: AppText.bodyMuted),
                              if (way.arrives case final arrives?)
                                _arrival(arrives),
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

  /// Where it leaves the line, or is back on it, somewhere the line isn't.
  String? get _elsewhere {
    final words = [
      if (way.from case final from?) 'from ${shortStationName(from)}',
      if (way.arrives == null)
        if (way.to case final to?) 'to ${shortStationName(to)}',
    ];
    return words.isEmpty ? null : words.join(' ');
  }

  /// As the itinerary has it on the row of another way.
  Widget _arrival(PlaceTime arrives) => Text.rich(
    TextSpan(
      children: [
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Icon(UiIcons.destination, size: 14, color: AppColors.muted),
          ),
        ),
        if (way.to case final to?) TextSpan(text: '${shortStationName(to)} '),
        timeSpan(arrives.at, tz: arrives.tz),
        if (laterInWords(way.later) case final later?)
          TextSpan(text: ', $later', style: AppText.bodyMuted),
      ],
    ),
    style: AppText.body,
  );
}

class _RemoveWord extends StatelessWidget {
  const _RemoveWord();

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 5,
    children: [
      Icon(UiIcons.remove, size: 16, color: AppColors.destructive),
      Flexible(
        child: Text(
          'Remove',
          style: TextFormats.footnote.copyWith(color: AppColors.destructive),
        ),
      ),
    ],
  );
}

/// [rides] in their colours, each as long as the others.
void _paintRides(
  Canvas canvas,
  List<Leg> rides, {
  required double x,
  required double from,
  required double to,
  required double width,
  required Color accent,
}) {
  final length = (to - from) / rides.length;
  for (final (i, ride) in rides.indexed) {
    final top = from + length * i;
    paintSolid(canvas, x, top, top + length, rideInk(ride, accent), width);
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
  final Set<OwnPart> pressed;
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
      final isPressed = pressed.contains(section.own);
      if (section.stays.isNotEmpty) {
        _paintRides(
          canvas,
          section.stays,
          x: columns.line,
          from: from + _radius,
          to: to - _radius,
          width: isPressed ? kLineWidth : _thin,
          accent: accent,
        );
      } else if (section.walkMinutes case final minutes?) {
        paintOnFoot(
          canvas,
          columns.line,
          from + _radius,
          to - _radius,
          minutes,
          kStreetLegColor,
        );
      }
      if (section.own == null && section.alsoStays.isEmpty) continue;
      final isLeaving = isPressed && section.alsoStays.isEmpty;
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
