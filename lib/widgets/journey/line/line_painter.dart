import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/journey_progress.dart';
import '../../../utils/line_branches.dart';
import '../../../utils/place_clock.dart';
import '../../../utils/time_utils.dart';
import '../../time_text.dart';
import 'line_columns.dart';
import 'line_layout.dart';
import 'line_strokes.dart';
import 'line_taps.dart' show kLineTarget;
import 'line_time.dart';
import 'plan_sign.dart';

const double _kRing = JourneyMetrics.ring;

/// What a stretch nobody can ride any more is drawn in.
Color get _lostInk => kStreetLegColor.withValues(alpha: kTravelledOpacity);

/// Draws a whole journey behind its rows: the way there is, what is left of a
/// broken one, and where the clock is.
class JourneyLinePainter extends LinePainter {
  const JourneyLinePainter({
    required this.line,
    required this.columns,
    required this.accent,
    required this.textStyle,
    required this.textScaler,
    this.branches = const [],
    this.openRide,
  });

  final JourneyLine line;
  final LineColumns columns;
  final Color accent;

  /// The ambient text style, for its font: a painter inherits none.
  final TextStyle textStyle;
  final TextScaler textScaler;

  final List<LineBranch> branches;

  /// The step of the ride whose stops show.
  final int? openRide;

  @override
  void paint(Canvas canvas, Size size, Map<LineMark, Rect> rows) =>
      _LinePass(this, canvas, rows).paint();
}

/// One time round, with the rows where they stand.
class _LinePass {
  _LinePass(this.of, this.canvas, this.rows);
  final JourneyLinePainter of;
  final Canvas canvas;
  final Map<LineMark, Rect> rows;

  JourneyLine get line => of.line;
  double get x => of.columns.line;

  void paint() {
    if (line.steps.isEmpty) return;
    _paintBranches();
    if ((line.fork, line.goesOnAt) case (final fork?, final goesOnAt?)) {
      _paintDown(fork, _ring(goesOnAt), kStreetLegColor, to: of.columns.wayOn);
    }
    _paintBreak();
    for (var i = 0; i < line.steps.length; i++) {
      if (line.stretchOf(i) != null) _paintStretch(i);
    }
    _paintNow();
  }

  double _ring(int step) => rows[StepMark(step)]!.top + _kRing / 2;

  /// Which line [step] stands on.
  double _xOf(int step) =>
      line.partOf(step) == LinePart.wayOn ? of.columns.wayOn : x;

  /// Where the stretch from [step] starts and ends: under the sign of the plan
  /// that carries on, and up to where that comes back.
  (double top, double bottom) _spanOf(int step) {
    final isSign = line.steps[step].kind == LineStepKind.goOn;
    final next = line.toldAfter(step) ?? step + 1;
    final back = next == line.backAt ? rows[const BackMark()] : null;
    return (
      _ring(step) + (isSign ? PlanSign.neededSize / 2 : _kRing / 2),
      back?.top ?? _ring(next) - _kRing / 2,
    );
  }

  // ------------------------------------------------------ the way there is

  void _paintStretch(int at) {
    // What there is of the way to a ride nobody gets is drawn as the break.
    if (line.isBreak(at)) return;
    final step = line.steps[at];
    final x = _xOf(at);
    final (top, bottom) = _spanOf(at);
    if (line.toldAfter(at) case final next? when next == line.backAt) {
      _paintBack(Offset(x, bottom), next);
    }
    if (bottom <= top) return;
    final stretch = line.stretchOf(at)!;
    final ride = step.ride ?? (step.staysSeated ? step.arriving : null);
    if (ride?.cancelled ?? false) {
      paintSolid(canvas, x, top, bottom, _lostInk, kQuietLineWidth);
      return;
    }
    // On the platform already: no time between the two, and no line.
    if (ride == null && stretch.seconds <= 0) return;
    final color = ride != null
        ? rideInk(ride, of.accent)
        : stretch.isTight
        ? AppColors.alertIcon
        : kStreetLegColor;
    final now = line.isOutOfReach(at)
        ? bottom
        : line.partOf(at) == LinePart.wayOn
        ? top
        : _nowOn(at, top, bottom);
    for (final (from, to, alpha) in [
      (top - 1, now, kTravelledOpacity),
      (now, bottom + 1, 1.0),
    ]) {
      if (to <= from) continue;
      final ink = color.withValues(alpha: alpha);
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(x - _kRing / 2, from, x + _kRing / 2, to));
      if (ride != null) {
        paintSolid(canvas, x, top, bottom, ink, kLineWidth);
      } else if (_leavesWithout(at)) {
        paintBudget(canvas, x, top, bottom, ink, stretch);
      } else {
        paintOnFoot(canvas, x, top, bottom, stretch.onFoot, ink);
      }
      canvas.restore();
    }
  }

  /// How far down the stretch from [step] the clock is: past a row that stands
  /// for a moment as soon as that is over, and evenly along what is between.
  double _nowOn(int step, double top, double bottom) {
    final LineStep(:starts, :ends) = line.steps[step];
    var (from, y) = (starts, top);
    double down(DateTime to, double end) =>
        y + (end - y) * line.progress.fractionBetween(from, to);
    for (final MapEntry(key: mark, value: row) in rows.entries) {
      final at = row.center.dy;
      if (mark is! MomentMark || at < top || at > bottom) continue;
      if (line.now.isBefore(mark.from)) return down(mark.from, at);
      if (line.now.isBefore(mark.to)) return at;
      (from, y) = (mark.to, at);
    }
    return down(ends, bottom);
  }

  /// Whether the next ride leaves without the rider, as one by a timetable does.
  bool _leavesWithout(int step) {
    final next = line.rideAfter(step);
    return next != null && line.steps[next].isService;
  }

  // ------------------------------------------------------------- the break

  /// A minute of a walk that runs out of its time.
  static const double _missedMinute = 12;

  /// How much of the gap a walk with no time at all may take.
  static const double _missedShare = 0.6;

  /// A folded way keeps clear of the ring it breaks at, and of its own places.
  static const double _clearOfRing = _kRing / 2 + 1;
  static const double _clearOfStop = 5;

  /// Where the journey stops, and what is left of it: thin and faint.
  void _paintBreak() {
    final lostFrom = line.lostFrom;
    if (lostFrom == null) return;
    _paintGap(lostFrom);
    if (!line.isFolded) return;
    final broken = line.lostRide!;
    if (line.breaksElsewhere != null) {
      paintSolid(
        canvas,
        x,
        _ring(line.fork!) + _clearOfRing,
        _ring(broken) - _clearOfRing,
        _lostInk,
        kQuietLineWidth,
      );
    }
    var from = _ring(broken) + _clearOfRing;
    var isOnFoot = false;
    void paintTo(double to) {
      if (to <= from) return;
      if (isOnFoot) {
        final path = Path()
          ..moveTo(x, from)
          ..lineTo(x, to);
        paintDashes(canvas, path, _lostInk);
      } else {
        paintSolid(canvas, x, from, to, _lostInk, kQuietLineWidth);
      }
    }

    for (var i = broken + 1; i < line.steps.length; i++) {
      if (i == line.backAt) {
        isOnFoot = true;
        paintTo(_ring(i) - _clearOfRing);
        return;
      }
      final place = line.isLost(i) ? line.steps[i] : line.steps[i].insteadOf;
      if (place == null || !place.isPlace) continue;
      paintTo(_ring(i) - _clearOfStop);
      paintQuietStop(canvas, Offset(x, _ring(i)), _lostInk);
      from = _ring(i) + _clearOfStop;
      isOnFoot = place.kind == LineStepKind.walk;
    }
  }

  /// A change nobody makes: the walk runs out of the time there is, or there is
  /// none, and the line stops there. Nobody walks to a train that doesn't run.
  void _paintGap(int lostFrom) {
    if (line.missedAt == null) return;
    final step = line.missed!;
    final ink = AppColors.destructive.withValues(
      alpha: line.isBreakBehind ? kTravelledOpacity : 1,
    );
    final from = _ring(lostFrom - 1) + _kRing / 2;
    final to = line.isFolded
        ? _ring(lostFrom) - _kRing / 2
        : rows[const CrossMark()]?.top;
    // The cross alone, right under the ring.
    if (to == null) return;
    final onFoot = step.walkMinutes;
    final there = math.max(0, step.spanMinutes);
    if (there == 0) {
      final reach = math.min(
        (to - from) * _missedShare,
        _missedMinute * onFoot,
      );
      paintOnFoot(canvas, x, from, from + reach, onFoot, ink);
      return;
    }
    final ends = from + (to - from) * there / math.max(1, onFoot);
    paintTube(canvas, x, from + 2, ends, ink);
    paintOnFoot(canvas, x, from + 3, to - 3, onFoot, ink);
  }

  // ------------------------------------------------------------ other ways

  /// Where another way leaves a ring: at its shoulder, clear of what stands
  /// under it; higher up where the next ring is right there.
  static const Offset _shoulder = Offset(11, 12);
  static const Offset _side = Offset(15, 5);

  /// Rings nearer than this have no line between them.
  static const double _rightUnder = 40;

  /// The longest it takes to get from the line to beside it.
  static const double _longestBend = 48;

  /// Every other way hangs from the ring it leaves at: one line for all of
  /// them, as far down as the last that still can be taken.
  void _paintBranches() {
    final open = <int, double>{};
    final lost = <int, double>{};
    void reach(Map<int, double> signs, int step, double sign) =>
        signs[step] = math.max(signs[step] ?? 0, sign);
    for (final (i, branch) in of.branches.indexed) {
      final row = rows[BranchMark(i)];
      if (row == null) continue;
      final sign = row.top + kLineTarget / 2;
      if (sign < _ring(branch.from)) {
        _paintUp(branch.from, sign);
      } else {
        reach(branch.isWorking ? open : lost, branch.from, sign);
      }
    }
    for (final MapEntry(key: mark, value: row) in rows.entries) {
      if (mark is BackupMark) reach(open, mark.step, row.center.dy);
    }
    for (final (signs, ink) in [(lost, _lostInk), (open, kStreetLegColor)]) {
      signs.forEach((step, sign) => _paintDown(step, sign, ink));
    }
  }

  bool _hasRingRightUnder(int step) =>
      step + 1 < line.steps.length &&
      _ring(step + 1) - _ring(step) < _rightUnder;

  /// Off the ring of [step], down to a sign at [sign].
  void _paintDown(int step, double sign, Color ink, {double? to}) {
    final off =
        Offset(_xOf(step), _ring(step)) +
        (_hasRingRightUnder(step) ? _side : _shoulder);
    final across = to ?? of.columns.signs;
    final bend = math.min(_longestBend, math.max(0.0, sign - off.dy));
    final path = Path()..moveTo(off.dx, off.dy);
    _bend(path, off, Offset(across, off.dy + bend));
    paintDashes(canvas, path..lineTo(across, sign), ink);
  }

  /// From [from], the end of the way on, back into the ring of [step].
  void _paintBack(Offset from, int step) {
    final into = Offset(x, _ring(step)) + Offset(_shoulder.dx, -_shoulder.dy);
    final path = Path()..moveTo(from.dx, from.dy);
    _bend(path, from, into);
    paintDashes(canvas, path, kStreetLegColor);
  }

  /// Off the ring of [step], up to a sign above it: one that leaves sooner.
  void _paintUp(int step, double sign) {
    final off =
        Offset(_xOf(step), _ring(step)) + Offset(_shoulder.dx, -_shoulder.dy);
    final to = Offset(of.columns.signs, sign);
    final bend = math.min(_longestBend, off.dy - to.dy);
    final path = Path()..moveTo(off.dx, off.dy);
    _bend(path, off, Offset(to.dx, off.dy - bend));
    paintDashes(canvas, path..lineTo(to.dx, to.dy), kStreetLegColor);
  }

  /// As the Mesh draws a change: it leaves along the one line, and gets in
  /// along the other.
  static void _bend(Path path, Offset from, Offset to) {
    final middle = (from.dy + to.dy) / 2;
    path.cubicTo(from.dx, middle, to.dx, middle, to.dx, to.dy);
  }

  // ------------------------------------------------------------------- now

  /// The dot stands clear of the rings by this much.
  static const double _nowMargin = 8;

  /// Nearer to a ring than this, that ring's own time says enough.
  static const double _nowLabelRoom = 26;

  /// What a zone under a time, or a delay, takes of that room.
  static const double _zoneRoom = 13;
  static const double _delayRoom = 14;

  void _paintNow() {
    if (line.isOver || line.now.isBefore(line.steps.first.starts)) return;
    final at = _whereNow();
    if (at == null) return;
    final (:step, :y) = at;
    paintNow(canvas, Offset(x, y), of.accent);
    // Its stops say when, and stand where this would.
    if (step == of.openRide) return;
    // By the clock of the station above, as the times around it are.
    final tz = line.steps[step].tz;
    final zone = zoneSign(line.now, tz: tz);
    final body = TextFormats.body.fontSize!;
    final growth = of.textScaler.scale(body) / body;
    for (final (i, step) in line.steps.indexed) {
      final isAbove = _ring(i) < y;
      final room =
          _nowLabelRoom +
          (zone == null ? 0 : _zoneRoom) +
          (isAbove && LineTime.hasNote(step.time, isLost: false)
              ? _delayRoom
              : 0);
      if ((_ring(i) - y).abs() < room * growth) return;
    }
    final format = of.textStyle.merge(TextFormats.footnoteMedium);
    final bottom = _paintTime(
      clockDigits(line.now, tz: tz),
      format.copyWith(color: of.accent),
      (height) => y - height / 2,
    );
    if (zone != null) {
      _paintTime(zone, of.textStyle.merge(zoneSignStyle()), (_) => bottom);
    }
  }

  /// Writes [text] where the times end, from [top] down, and returns where it
  /// ends.
  double _paintTime(
    String text,
    TextStyle style,
    double Function(double height) top,
  ) {
    final label = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: of.textScaler,
    )..layout();
    final at = Offset(of.columns.timesEnd - label.width, top(label.height));
    label.paint(canvas, at);
    final bottom = at.dy + label.height;
    label.dispose();
    return bottom;
  }

  /// Null past a break, and along a train that doesn't run: nobody is there.
  ({int step, double y})? _whereNow() {
    for (final (i, step) in line.steps.indexed) {
      if (line.isLost(i) || line.partOf(i) == LinePart.wayOn) continue;
      if (line.stretchOf(i) == null) return null;
      if (!line.progress.hasPassed(step.starts) ||
          line.progress.hasPassed(step.ends)) {
        continue;
      }
      if (step.ride?.cancelled ?? false) return null;
      final (top, bottom) = _spanOf(i);
      final at = _nowOn(i, top, bottom);
      final y = bottom - top < 4 * _nowMargin
          ? at
          : at.clamp(top + _nowMargin, bottom - _nowMargin);
      return (step: i, y: y);
    }
    return null;
  }
}
