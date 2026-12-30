import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../utils/journey_bars.dart';
import '../../utils/journey_colors.dart';
import '../../utils/journey_graph.dart' show GraphRide;
import '../../utils/journey_line.dart';
import '../../utils/journey_progress.dart';
import '../../utils/strip_lanes.dart';

/// The other ways under the strip's bars: a thin line from the bar each leaves
/// to the one it is back at, thicker where it rides; and to the bars of the plan
/// that carries on.
class StripLanesPainter extends CustomPainter {
  const StripLanesPainter({
    required this.line,
    required this.lanes,
    required this.rows,
    required this.top,
    required this.firstLane,
    required this.laneHeight,
    this.wayOn = const [],
    this.wayOnMiddle = 0,
  });

  final JourneyLine line;
  final List<StripLane> lanes;

  /// The bars of the journey shown, of the plan that carries on, and of each
  /// lane, on one axis.
  final List<PlacedRow> rows;

  /// The lower edge of the bars.
  final double top;

  /// The middle of the first lane, and from there to the next.
  final double firstLane;
  final double laneHeight;

  /// The bars of the plan that carries on, and the middle of their row.
  final List<PlacedBar> wayOn;
  final double wayOnMiddle;

  static const double _thin = 1.2;
  static const double _riding = 3;

  /// How far in from a bar's end a way leaves it, past its round corner.
  static const double _corner = 6;

  /// A bend is no longer than this many times as high; the rest of the way it
  /// runs straight.
  static const double _reach = 3.5;
  static const double _shortest = 8;

  @override
  void paint(Canvas canvas, Size size) {
    _paintWayOn(canvas);
    for (final lane in lanes) {
      _paintLane(canvas, lane, firstLane + lane.row * laneHeight);
    }
  }

  /// Under a bar's edge, so that the line to it meets it.
  static const double _underEdge = 3;

  void _paintWayOn(Canvas canvas) {
    if (wayOn.isEmpty) return;
    final path = Path();
    // From the start it is a row of its own.
    if (line.fork case final fork? when fork > 0) {
      final to = wayOn.first.left + _underEdge;
      _leave(path, _endOf(fork), wayOnMiddle, to);
    }
    if (line.backAt case final back?) {
      final into = _barOf(line.steps[back].ride!)?.left;
      if (into != null) {
        _return(path, wayOn.last.right - _underEdge, wayOnMiddle, into);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = kStreetLegColor
        ..strokeWidth = _thin
        ..style = PaintingStyle.stroke,
    );
  }

  void _paintLane(Canvas canvas, StripLane lane, double y) {
    final bars = [for (final ride in lane.rides) ?_barOf(ride)];
    if (bars.isEmpty) return;
    final ink = kStreetLegColor.withValues(
      alpha: lane.branch.isWorking ? 1 : kTravelledOpacity,
    );
    final path = Path();
    if (lane.branch.from > 0) {
      _leave(path, _endOf(lane.branch.from), y, bars.first.left);
    }
    path
      ..moveTo(bars.first.left, y)
      ..lineTo(bars.last.right, y);
    if (lane.branch.way.backOn case final back?) {
      _return(path, bars.last.right, y, _barOf(back)?.left ?? _xAt(lane.ends));
    }
    Paint pen(double width) => Paint()
      ..color = ink
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, pen(_thin));
    for (final bar in bars) {
      canvas.drawLine(Offset(bar.left, y), Offset(bar.right, y), pen(_riding));
    }
  }

  PlacedBar? _barOf(Leg ride) {
    final key = GraphRide.stretchOf(ride);
    return rows
        .expand((row) => row.bars)
        .where((bar) => bar.bar.key == key)
        .firstOrNull;
  }

  /// Where [step] is: at the end of the ride that gets there.
  double _endOf(int step) {
    final arriving = line.steps[step].arriving;
    final bar = arriving == null ? null : _barOf(arriving);
    return bar == null ? _xAt(line.steps[step].starts) : bar.right - 1;
  }

  /// Where [time] stands on the axis all rows share, between the bars around
  /// it.
  double _xAt(DateTime time) {
    final at = minutesOf(time);
    final known = [
      for (final row in rows)
        for (final bar in row.bars) ...[
          (minutes: bar.bar.start, x: bar.left),
          (minutes: bar.bar.end, x: bar.right),
        ],
    ]..sort((a, b) => a.minutes.compareTo(b.minutes));
    if (known.isEmpty) return 0;
    final after = known.indexWhere((mark) => mark.minutes >= at);
    if (after < 0) return known.last.x;
    if (after == 0) return known.first.x;
    final (from, to) = (known[after - 1], known[after]);
    final share = (at - from.minutes) / (to.minutes - from.minutes);
    return from.x + (to.x - from.x) * share;
  }

  static double _bendOver(double across, double down) =>
      across.clamp(_shortest, math.max(_shortest, _reach * down.abs()));

  /// Off the bar that ends at [x], down to [y] and along it to [to].
  void _leave(Path path, double x, double y, double to) {
    final from = Offset(x - _corner, top);
    final bent = Offset(from.dx + _bendOver(to - from.dx, y - from.dy), y);
    path.moveTo(from.dx, from.dy);
    _bend(path, from, bent);
    if (to > bent.dx) path.lineTo(to, y);
  }

  /// From [from] along [y], and up to the bar that starts at [x].
  void _return(Path path, double from, double y, double x) {
    final into = Offset(x + _corner, top);
    final bends = Offset(into.dx - _bendOver(into.dx - from, y - into.dy), y);
    path
      ..moveTo(math.min(from, bends.dx), y)
      ..lineTo(bends.dx, bends.dy);
    _bend(path, bends, into);
  }

  /// It leaves along the one lane, and gets in along the other.
  static void _bend(Path path, Offset from, Offset to) {
    final middle = (from.dx + to.dx) / 2;
    path.cubicTo(middle, from.dy, middle, to.dy, to.dx, to.dy);
  }

  @override
  bool shouldRepaint(StripLanesPainter old) => true;
}
