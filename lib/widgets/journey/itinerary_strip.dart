import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../utils/journey_bars.dart';
import '../../utils/journey_graph.dart' show GraphRide;
import '../../utils/journey_line.dart';
import '../../utils/line_branches.dart';
import '../../utils/strip_lanes.dart';
import 'journey_bars.dart';
import 'line/line_strokes.dart' show paintNow;
import 'strip_lanes_painter.dart';

/// A whole journey on one line of bars, as its card has it: every ride as long
/// as it takes, a mark where it breaks or may, faint what is gone, and a dot
/// where the clock is. Once it breaks, the plan that carries on stands under it
/// in full. The other ways run under that as thin lines, each from where it
/// leaves to where it is back, or there.
class ItineraryStrip extends StatelessWidget {
  const ItineraryStrip(
    this.line, {
    super.key,
    this.branches = const [],
    this.isNarrow = false,
    this.isNamed = true,
  });

  final JourneyLine line;
  final List<LineBranch> branches;

  /// Beside the bar's buttons: the rides alone, without the longer walks.
  final bool isNarrow;

  /// Its rides say their names; not where the tabs above name the plans.
  final bool isNamed;

  static const double _laneHeight = 7;

  /// Between two rows of bars, and to the first lane.
  static const double _rowGap = 4;

  @override
  Widget build(BuildContext context) {
    final size = JourneyBarSize.of(context);
    final own = _barsOf(line.itinerary);
    final wayOn = _barsOnWayOn();
    String? keyOf(int? step) => step == null
        ? null
        : [...own, ...wayOn]
              .where((bar) => identical(bar.leg, line.steps[step].ride))
              .firstOrNull
              ?.key;
    final missed = line.missed == null ? null : keyOf(line.lostRide);
    final atRisk = keyOf(_tightRide);
    final lost = {
      for (final bar in own)
        if (line.isLegLost(bar.leg) && !bar.leg.cancelled) bar.key,
    };
    final lanes = stripLanesOf(line, branches);
    final rows = lanes.fold(0, (most, lane) => math.max(most, lane.row + 1));
    final wayOnTop = size.height + _rowGap;
    final barsBottom = wayOn.isEmpty ? size.height : wayOnTop + size.height;
    final height = barsBottom + (rows == 0 ? 0 : _rowGap + rows * _laneHeight);
    return Semantics(
      label: journeyInWords(line.itinerary),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final placed = layOutToScale(
            [
              [for (final bar in own) isNamed ? bar : bar.unnamed],
              if (wayOn.isNotEmpty)
                [for (final bar in wayOn) isNamed ? bar : bar.unnamed],
              for (final lane in lanes)
                [
                  for (final bar in _barsOf(lane.branch.way.way.itinerary))
                    if (lane.rides.any(
                      (ride) => GraphRide.keyOf(ride) == bar.key,
                    ))
                      bar.unnamed,
                ],
            ],
            constraints.maxWidth,
            size.widthOf,
            marked: {?missed, ?atRisk},
          );
          final bars = placed.first.bars;
          final barsOnWayOn = wayOn.isEmpty
              ? const <PlacedBar>[]
              : placed[1].bars;
          return SizedBox(
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (lanes.isNotEmpty || wayOn.isNotEmpty)
                  Positioned.fill(
                    child: CustomPaint(
                      painter: StripLanesPainter(
                        line: line,
                        lanes: lanes,
                        rows: placed,
                        top: size.height,
                        firstLane: barsBottom + _rowGap + _laneHeight / 2,
                        laneHeight: _laneHeight,
                        wayOn: barsOnWayOn,
                        wayOnMiddle: wayOnTop + size.height / 2,
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: size.height,
                  child: JourneyBarRow.compared(
                    bars: bars,
                    height: size.height,
                    look: JourneyBarLook(
                      lost: lost,
                      missed: missed,
                      atRisk: atRisk,
                    ),
                  ),
                ),
                if (barsOnWayOn.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: wayOnTop,
                    height: size.height,
                    child: JourneyBarRow.compared(
                      bars: barsOnWayOn,
                      height: size.height,
                      look: JourneyBarLook(atRisk: atRisk),
                    ),
                  ),
                Positioned.fill(
                  child: CustomPaint(
                    painter: _ClockPainter(
                      line: line,
                      bars: bars,
                      bottom: size.height,
                      hasRowsUnder: lanes.isNotEmpty || wayOn.isNotEmpty,
                      accent: AppColors.accentOf(context),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<JourneyBar> _barsOf(Itinerary itinerary) => [
    for (final bar in journeyBarsOf(itinerary))
      if (bar.leg.isOnWheels)
        // As long as it takes, as every ride.
        bar.stretched
      else if (!isNarrow || !bar.isWalk || !itinerary.hasTransit)
        bar,
  ];

  /// The first ride the change to got tight.
  int? get _tightRide {
    for (var i = 0; i < line.steps.length; i++) {
      if (line.stretchOf(i)?.isTight ?? false) return line.rideAfter(i);
    }
    return null;
  }

  /// What the plan that carries on rides beside this journey.
  List<JourneyBar> _barsOnWayOn() {
    final way = line.wayOn;
    if (way == null) return const [];
    final rides = [
      for (final (i, step) in line.steps.indexed)
        if (line.partOf(i) == LinePart.wayOn) ?step.ride,
    ];
    return [
      for (final bar in _barsOf(way.itinerary))
        if (rides.any((ride) => identical(ride, bar.leg))) bar,
    ];
  }
}

/// The clock over the bars: what is behind it faint, as the line below is, and
/// a dot at the edge. A rule runs on from there across the other ways, as on
/// the Mesh: they share the axis, and what is right of it is still to come.
/// Past a break the rule stands without its dot: which way the rider went
/// nobody knows.
class _ClockPainter extends CustomPainter {
  const _ClockPainter({
    required this.line,
    required this.bars,
    required this.bottom,
    required this.hasRowsUnder,
    required this.accent,
  });

  final JourneyLine line;
  final List<PlacedBar> bars;

  /// The bars' lower edge.
  final double bottom;
  final bool hasRowsUnder;
  final Color accent;

  /// The wash reaches past the bars' own edges.
  static const double _bleed = 1;

  static const double _ruleWidth = 1.5;

  /// The paper on both sides of the rule, clear of the lanes it crosses.
  static const double _ruleClear = 4;

  bool get _isPastBreak =>
      line.isFolded && line.progress.hasPassed(line.breaksAt!);

  /// As far along the bar of the ride it is in, or between two.
  double _xOf(DateTime now) {
    for (final step in line.ownSteps) {
      if (now.isBefore(step.starts) || !now.isBefore(step.ends)) continue;
      final passed = line.progress.fractionBetween(step.starts, step.ends);
      final own = bars
          .where((bar) => identical(bar.bar.leg, step.ride))
          .firstOrNull;
      if (own != null) return own.left + own.width * passed;
      final next = bars.indexWhere(
        (bar) => !bar.bar.leg.startTime.isBefore(step.ends),
      );
      if (next == 0) return bars.first.left;
      final from = next < 0 ? bars.last.right : bars[next - 1].right;
      final to = next < 0 ? bars.last.right : bars[next].left;
      return from + (to - from) * passed;
    }
    return bars.last.right;
  }

  /// Where the bars end that anybody still gets to.
  double get _reach {
    if (!line.isFolded) return bars.last.right;
    final breaks = line.breaksAt!;
    return bars
        .where((bar) => bar.bar.leg.startTime.isBefore(breaks))
        .fold(0.0, (reach, bar) => math.max(reach, bar.right));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty || line.now.isBefore(line.steps.first.starts)) return;
    final x = _xOf(line.now);
    canvas.drawRect(
      Rect.fromLTRB(
        -_bleed,
        -_bleed,
        math.min(x, _reach + _bleed),
        bottom + _bleed,
      ),
      Paint()..color = AppColors.white.withValues(alpha: 1 - kLostOpacity),
    );
    if (line.isOver) return;
    final head = Offset(x, bottom + _bleed);
    if (hasRowsUnder) _paintRule(canvas, head, size.height);
    if (!_isPastBreak) paintNow(canvas, head, accent);
  }

  void _paintRule(Canvas canvas, Offset head, double to) {
    for (final (color, width) in [
      (AppColors.white, _ruleClear),
      (accent, _ruleWidth),
    ]) {
      canvas.drawLine(
        head,
        Offset(head.dx, to),
        Paint()
          ..color = color
          ..strokeWidth = width,
      );
    }
  }

  @override
  bool shouldRepaint(_ClockPainter old) => true;
}
