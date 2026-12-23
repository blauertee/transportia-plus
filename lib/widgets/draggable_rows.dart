import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../utils/haptics.dart';

/// One row of [DraggableRows]. A heading between rows is one that can't be
/// picked up.
class DraggableRow {
  const DraggableRow({
    required this.key,
    required this.child,
    this.canMove = true,
  });

  final Key key;
  final Widget child;
  final bool canMove;
}

/// Rows of a card, held and dragged up or down into another order. A tap on
/// one is still the row's own, and a screen reader is offered the moves as
/// actions.
class DraggableRows extends StatefulWidget {
  const DraggableRows({
    super.key,
    required this.rows,
    required this.onMove,
    this.onHold,
  });

  final List<DraggableRow> rows;

  /// Moves the row at `from` to `to`, counted after it is taken out.
  final void Function(int from, int to) onMove;

  /// A row held and let go where it was: what a long press on the card
  /// around the rows does, which they would otherwise swallow.
  final VoidCallback? onHold;

  @override
  State<DraggableRows> createState() => _DraggableRowsState();
}

class _DraggableRowsState extends State<DraggableRows> {
  Offset _down = Offset.zero;

  /// How far the finger got from where it went down.
  double _travelled = 0;

  void _onDropped(int _) {
    if (_travelled < kTouchSlop) widget.onHold?.call();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) {
        _down = event.position;
        _travelled = 0;
      },
      onPointerMove: (event) =>
          _travelled = math.max(_travelled, (event.position - _down).distance),
      child: ReorderableList(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        // A row may draw past its sides, into the card's padding.
        clipBehavior: Clip.none,
        itemCount: widget.rows.length,
        itemBuilder: (context, index) {
          final row = widget.rows[index];
          return _HoldToDrag(
            key: row.key,
            index: index,
            enabled: row.canMove,
            // Picked up anywhere on it, between what it draws too.
            child: MetaData(behavior: HitTestBehavior.opaque, child: row.child),
          );
        },
        proxyDecorator: (child, _, _) => _Lifted(child: child),
        onReorderStart: (_) => unawaited(Haptics.mediumTick()),
        onReorderEnd: _onDropped,
        // It counts `to` before the row is taken out.
        onReorder: (from, to) => widget.onMove(from, to > from ? to - 1 : to),
      ),
    );
  }
}

/// Picks a row up a little sooner than a long press fires, so that it wins
/// over one on the card around it.
class _HoldToDrag extends ReorderableDragStartListener {
  const _HoldToDrag({
    super.key,
    required super.index,
    required super.enabled,
    required super.child,
  });

  static const Duration _hold = Duration(milliseconds: 400);

  @override
  MultiDragGestureRecognizer createRecognizer() =>
      DelayedMultiDragGestureRecognizer(delay: _hold, debugOwner: this);
}

/// A row in the hand: a piece of card over the others.
class _Lifted extends StatelessWidget {
  const _Lifted({required this.child});

  final Widget child;

  /// How far it reaches past the row's sides.
  static const double _bleed = 7;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -_bleed,
          right: -_bleed,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.black.withValues(alpha: 0.08),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 12,
                  offset: Offset(0, 3),
                ),
              ],
            ),
          ),
        ),
        child,
      ],
    );
  }
}
