import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../theme/journey_metrics.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/line_words.dart';
import 'line_columns.dart';
import 'line_layout.dart';

/// What a tap on the itinerary's line does. A sign does one of these, wherever
/// it stands.
enum LineTapKind {
  /// Unfolds a ride's stops, or folds them again: its ring, line and name.
  stops,

  /// Says what a change or a way by bike is, and what can be done there: its
  /// ring, its line and its words. What an operator says about any walk, too.
  change,

  /// Shows a walk on the map, where a walk is all there is: its ring, its line
  /// and its words. A sheet in between would have nothing else to offer.
  walkOnMap,

  /// Shows the rest of a journey that breaks in full.
  showAnyway,

  /// Departures at a place: its name.
  departures,
}

/// Something to tap: what it does, at which step, and where a finger may land.
@immutable
class LineTap {
  const LineTap(this.kind, {this.step = 0, this.area = Rect.zero});

  final LineTapKind kind;
  final int step;
  final Rect area;

  LineTap within(Rect area) => LineTap(kind, step: step, area: area);

  bool isSameAs(LineTap other) => kind == other.kind && step == other.step;
}

/// What the stretch from place [step] of [line] does, on its line as in its
/// words.
LineTap stretchTapOf(JourneyLine line, int step) {
  final isOnlyWalk =
      line.steps[step].walk != null &&
      (stretchWordsOf(line, step)?.isOnlyWalk ?? false);
  return LineTap(
    isOnlyWalk ? LineTapKind.walkOnMap : LineTapKind.change,
    step: step,
  );
}

/// What a double tap on a stretch does, for whoever has it read out.
String stretchHintOf(LineTap tap) => tap.kind == LineTapKind.walkOnMap
    ? 'see it on the map'
    : 'see what you can do here';

/// Marks [child] as what is tapped for [tap]. Where a finger may land for it is
/// decided from all of them together: see [lineTapsOf].
class LineTapSpot extends SingleChildRenderObjectWidget {
  const LineTapSpot(this.tap, {super.key, required super.child});

  final LineTap tap;

  @override
  RenderLineTapSpot createRenderObject(BuildContext context) =>
      RenderLineTapSpot(tap);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLineTapSpot renderObject,
  ) => renderObject.tap = tap;
}

class RenderLineTapSpot extends RenderProxyBox {
  RenderLineTapSpot(this.tap);
  LineTap tap;
}

/// A row that does something of its own, from the signs on: on the line beside
/// it a finger means the ride that runs there.
class BesideLine extends SingleChildRenderObjectWidget {
  const BesideLine(this.columns, {super.key, required super.child});

  final LineColumns columns;

  double get _from => columns.signs - _kNearLine;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBesideLine(_from);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderBesideLine).from = _from;
}

class _RenderBesideLine extends RenderProxyBox {
  _RenderBesideLine(this.from);
  double from;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      position.dx >= from && super.hitTest(result, position: position);
}

/// The least a target is wide and high.
const double kLineTarget = 44;

/// The first word has room above it, as the last has below.
const double _kEdgeRoom = 26;
const double _kFootRoom = 4;

/// How far towards the line a finger still means what stands beside it.
const double _kNearLine = 14;

/// Words start a little right of where a finger may land for them.
const double _kTextEdge = 6;

/// Where a finger may land for each thing to tap in [layout]. Its signs and
/// words stand closer than a finger is wide, so what is between two of them is
/// shared out: a widget of its own around each would either be too small or
/// reach over the next.
List<LineTap> lineTapsOf(
  JourneyLine line,
  LineColumns columns,
  RenderLineLayout layout,
) {
  final spots = <LineTap>[];
  void visit(RenderObject object) {
    if (object is RenderLineTapSpot) {
      final at = object.localToGlobal(Offset.zero, ancestor: layout);
      spots.add(object.tap.within(at & object.size));
    }
    object.visitChildren(visit);
  }

  layout.visitChildren(visit);
  return [
    ..._words(spots, columns, layout.size.width),
    ..._lines(line, columns, layout.rows),
  ];
}

/// What a finger at [at] taps, of [taps].
LineTap? lineTapAt(List<LineTap> taps, Offset at) =>
    taps.where((tap) => tap.area.contains(at)).firstOrNull;

/// The words of the rows, under each other: one reaches to the next, and a
/// place's name up to what stands over it.
List<LineTap> _words(List<LineTap> words, LineColumns columns, double width) {
  final sorted = [...words]..sort((a, b) => a.area.top.compareTo(b.area.top));
  double edge(int i) {
    final (above, below) = (sorted[i - 1].area, sorted[i].area);
    final middle = (above.bottom + below.top) / 2;
    return sorted[i].kind == LineTapKind.departures
        ? math.min(middle, math.max(above.bottom, below.top - _kEdgeRoom))
        : middle;
  }

  return [
    for (final (i, tap) in sorted.indexed)
      tap.within(
        Rect.fromLTRB(
          tap.kind == LineTapKind.showAnyway
              ? columns.line - kLineTarget / 2
              : columns.text - _kTextEdge,
          i == 0 ? math.max(0, tap.area.top - _kEdgeRoom) : edge(i),
          width,
          i == sorted.length - 1 ? tap.area.bottom + _kFootRoom : edge(i + 1),
        ),
      ),
  ];
}

/// The line itself, from ring to ring.
List<LineTap> _lines(
  JourneyLine line,
  LineColumns columns,
  Map<LineMark, Rect> rows,
) {
  double topOf(int step) => rows[StepMark(step)]!.top;
  Rect along(double top, double bottom, {bool isWayOn = false}) =>
      Rect.fromLTWH(
        // Beside the other line, so further from that than to it.
        isWayOn ? columns.wayOn - _kNearLine : columns.line - kLineTarget / 2,
        top,
        kLineTarget,
        math.max(bottom - top, JourneyMetrics.ring),
      );

  final steps = line.steps;
  final taps = <LineTap>[];
  for (final (i, step) in steps.indexed) {
    // Where the next ride leaves from another place, that is part of the way
    // there.
    if (line.isLost(i) ||
        step.kind == LineStepKind.finish ||
        step.kind == LineStepKind.board) {
      continue;
    }
    // Right on the ride from there: nothing to change, and nothing to say.
    if (step.isPlace && step.starts == step.ends && i != line.fork) continue;
    if (step.kind == LineStepKind.goOn && step.walk == null) continue;
    final next = i + (i != line.fork && line.leadsElsewhere(i) ? 2 : 1);
    taps.add(
      switch (step.ride) {
        null => stretchTapOf(line, i),
        final ride when ride.isOnWheels => LineTap(LineTapKind.change, step: i),
        _ => LineTap(LineTapKind.stops, step: i),
      }.within(
        along(topOf(i), topOf(next), isWayOn: line.partOf(i) == LinePart.wayOn),
      ),
    );
  }
  if (line.isFolded) {
    taps.add(
      LineTap(
        LineTapKind.showAnyway,
        area: along(
          topOf(line.lostFrom!),
          // What stands on beside the way on belongs to that.
          line.goesOnAt == null
              ? rows[StepMark(steps.length - 1)]!.bottom
              : rows[StepMark(line.lostRide!)]!.bottom,
        ),
      ),
    );
  }
  return taps;
}
