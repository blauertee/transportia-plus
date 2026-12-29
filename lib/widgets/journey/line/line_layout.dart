import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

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

/// A row along the way that stands for a moment on it: a stop, from when the ride
/// gets there to when it leaves, or midnight. The clock is past it no sooner.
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

/// Rows under each other, and one painter behind them that knows where each
/// stands: a line of one piece, however many rows it runs past.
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

  /// [rows] are where the marked rows stand, in the layout's own coordinates and
  /// from the top down.
  void paint(Canvas canvas, Size size, Map<LineMark, Rect> rows);
}

class LineSlotData extends ContainerBoxParentData<RenderBox> {
  LineMark? mark;
}

/// A row of a [LineLayout], and what the line finds it by.
class LineSlot extends ParentDataWidget<LineSlotData> {
  const LineSlot({super.key, this.mark, required super.child});

  final LineMark? mark;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as LineSlotData;
    if (data.mark == mark) return;
    data.mark = mark;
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

  @override
  void performLayout() {
    _rows.clear();
    final width = constraints.maxWidth;
    var y = 0.0;
    for (var row = firstChild; row != null; row = childAfter(row)) {
      row.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      final data = row.parentData! as LineSlotData..offset = Offset(0, y);
      if (data.mark case final mark?) _rows[mark] = data.offset & row.size;
      y += row.size.height;
    }
    size = constraints.constrain(Size(width, y));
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
