import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../theme/journey_metrics.dart';
import '../../../utils/line_scale.dart';

/// What a row of the itinerary carries that the line has to find again.
sealed class LineMark {
  const LineMark();
}

/// The ring of a step, by its index.
class StepMark extends LineMark {
  const StepMark(this.step);
  final int step;

  @override
  bool operator ==(Object other) => other is StepMark && other.step == step;

  @override
  int get hashCode => step.hashCode;
}

/// Another way, by its place among those of the line.
class BranchMark extends LineMark {
  const BranchMark(this.branch);
  final int branch;

  @override
  bool operator ==(Object other) =>
      other is BranchMark && other.branch == branch;

  @override
  int get hashCode => Object.hash(BranchMark, branch);
}

/// The cross on a change that can't be made, on a journey shown all the same.
class CrossMark extends LineMark {
  const CrossMark();
}

/// Where the way that carries on comes back on to the journey shown.
class BackMark extends LineMark {
  const BackMark();
}

/// Where a backup could be added, by the step of the change.
class BackupMark extends LineMark {
  const BackupMark(this.step);
  final int step;

  @override
  bool operator ==(Object other) => other is BackupMark && other.step == step;

  @override
  int get hashCode => Object.hash(BackupMark, step);
}

/// A row along a ride that stands for a moment on it: a stop, from when it gets
/// there to when it leaves, or midnight. The clock is past it no sooner.
class MomentMark extends LineMark {
  const MomentMark(this.from, this.to);
  final DateTime from;
  final DateTime to;

  @override
  bool operator ==(Object other) =>
      other is MomentMark && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(MomentMark, from, to);
}

/// How a row gets its room in a stretch whose length is a matter of time.
enum LineRoom {
  /// The stretch is long enough for it, and so is every one that takes longer.
  needed,

  /// It stands in the length there is, and where that is too short only its own
  /// stretch grows.
  within,

  /// Its stretch grows by all of it: the time is drawn beside it in full.
  added,
}

/// Rows under each other, and one painter behind them that knows where each
/// stands: a line of one piece, however many rows it runs past.
///
/// A row that starts a stretch may say how long that takes; it and the rows up
/// to the next such row are then laid out along a line of that length.
class LineLayout extends MultiChildRenderObjectWidget {
  const LineLayout({super.key, required this.painter, required super.children});

  final LinePainter painter;

  @override
  RenderLineLayout createRenderObject(BuildContext context) =>
      RenderLineLayout(painter);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLineLayout renderObject,
  ) => renderObject.painter = painter;
}

abstract class LinePainter {
  const LinePainter();

  /// [rows] are where the marked rows stand, in the layout's own coordinates.
  void paint(Canvas canvas, Size size, Map<LineMark, Rect> rows);
}

class LineSlotData extends ContainerBoxParentData<RenderBox> {
  LineMark? mark;
  bool startsStretch = false;
  double? minutes;
  LineRoom room = LineRoom.needed;
  double? share;
}

/// How a row stands along the line; see [LineLayout].
class LineSlot extends ParentDataWidget<LineSlotData> {
  const LineSlot({
    super.key,
    this.mark,
    this.startsStretch = false,
    this.minutes,
    this.room = LineRoom.needed,
    this.share,
    required super.child,
  });

  final LineMark? mark;

  /// Whether a ring stands at its top that the line runs on from.
  final bool startsStretch;

  /// How long it takes from there to the next such ring; null where the rows
  /// between decide how far that is, as they do for a ride.
  final double? minutes;

  final LineRoom room;

  /// How far down its stretch it stands, of 1.
  final double? share;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as LineSlotData;
    if (data.mark == mark &&
        data.startsStretch == startsStretch &&
        data.minutes == minutes &&
        data.room == room &&
        data.share == share) {
      return;
    }
    data
      ..mark = mark
      ..startsStretch = startsStretch
      ..minutes = minutes
      ..room = room
      ..share = share;
    renderObject.parent?.markNeedsLayout();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => LineLayout;
}

class RenderLineLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, LineSlotData>,
        RenderBoxContainerDefaultsMixin<RenderBox, LineSlotData> {
  RenderLineLayout(this._painter);

  LinePainter _painter;
  set painter(LinePainter value) {
    _painter = value;
    markNeedsPaint();
  }

  final Map<LineMark, Rect> _rows = {};

  /// Where the marked rows stand.
  Map<LineMark, Rect> get rows => Map.unmodifiable(_rows);

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! LineSlotData) child.parentData = LineSlotData();
  }

  static LineSlotData _of(RenderBox child) => child.parentData! as LineSlotData;

  static double _heightOf(Iterable<RenderBox> rows) =>
      rows.fold(0, (sum, row) => sum + row.size.height);

  @override
  void performLayout() {
    _rows.clear();
    final width = constraints.maxWidth;
    // What stands before the first ring, then each stretch with its rows.
    final stretches = <List<RenderBox>>[[]];
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      if (_of(child).startsStretch) stretches.add([]);
      stretches.last.add(child);
    }
    final timed = [
      for (final rows in stretches.skip(1))
        if (_of(rows.first).minutes != null) rows,
    ];
    final lengths = stretchLengths(
      [for (final rows in timed) _of(rows.first).minutes!],
      [
        for (final rows in timed)
          math.max(
            0,
            _heightOf(rows.where((row) => _of(row).room == LineRoom.needed)) -
                JourneyMetrics.ring,
          ),
      ],
    );
    var y = 0.0;
    for (final rows in stretches) {
      final at = timed.indexOf(rows);
      final height = at < 0
          ? _heightOf(rows)
          : math.max(
              _heightOf(rows),
              JourneyMetrics.ring +
                  lengths[at] +
                  _heightOf(
                    rows.where((row) => _of(row).room == LineRoom.added),
                  ),
            );
      _placeRows(rows, y, height);
      y += height;
    }
    size = constraints.constrain(Size(width, y));
  }

  void _placeRows(List<RenderBox> rows, double top, double height) {
    var y = top;
    for (final row in rows) {
      final data = _of(row);
      if (data.share case final share?) {
        final length = height - JourneyMetrics.ring;
        final middle = top + JourneyMetrics.ring + length * share;
        final lowest = top + height - row.size.height;
        y = math.max(y, math.min(middle - row.size.height / 2, lowest));
      }
      data.offset = Offset(0, y);
      if (data.mark case final mark?) _rows[mark] = data.offset & row.size;
      y += row.size.height;
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    _painter.paint(canvas, size, _rows);
    canvas.restore();
    defaultPaint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
