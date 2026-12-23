import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';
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

/// Rows of a card, held and dragged up or down into another order, or down
/// to the bin that stands at the bottom of the screen meanwhile. A tap on one
/// is still the row's own, and a screen reader is offered the moves as
/// actions.
class DraggableRows extends StatefulWidget {
  const DraggableRows({
    super.key,
    required this.rows,
    required this.onMove,
    this.onRemove,
    this.onHold,
  });

  final List<DraggableRow> rows;

  /// Moves the row at `from` to `to`, counted after it is taken out.
  final void Function(int from, int to) onMove;

  /// Removes a row, let go over the bin. No bin when null.
  final ValueChanged<int>? onRemove;

  /// A row held and let go where it was: what a long press on the card
  /// around the rows does, which they would otherwise swallow.
  final VoidCallback? onHold;

  @override
  State<DraggableRows> createState() => _DraggableRowsState();
}

class _DraggableRowsState extends State<DraggableRows> {
  /// The finger followed; a second one changes nothing.
  int? _pointer;
  Offset _down = Offset.zero;

  /// How far it got from where it went down.
  double _travelled = 0;

  /// The row being dragged.
  int? _dragged;

  final GlobalKey _binKey = GlobalKey();
  OverlayEntry? _bin;

  /// Whether the finger is over the bin. Kept once it is up, for the drop
  /// that is then on its way.
  final ValueNotifier<bool> _isOverBin = ValueNotifier(false);

  @override
  void dispose() {
    _hideBin();
    _isOverBin.dispose();
    super.dispose();
  }

  void _onDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _down = event.position;
    _travelled = 0;
    _isOverBin.value = false;
  }

  void _onMove(PointerMoveEvent event) {
    if (!mounted || event.pointer != _pointer) return;
    _travelled = math.max(_travelled, (event.position - _down).distance);
    final bin = _binKey.currentContext?.findRenderObject();
    if (bin is! RenderBox || !bin.attached) return;
    // Anywhere beside or under it too: there is nothing else down there.
    final isOver = event.position.dy >= bin.localToGlobal(Offset.zero).dy;
    if (isOver == _isOverBin.value) return;
    _isOverBin.value = isOver;
    unawaited(Haptics.lightTick());
  }

  void _onUp(PointerEvent event) {
    // The rows can be gone before the finger is: a trip over, or another
    // screen.
    if (!mounted || event.pointer != _pointer) return;
    _pointer = null;
    if (event is PointerCancelEvent) _isOverBin.value = false;
    _hideBin();
  }

  void _onLifted(int index) {
    _dragged = index;
    unawaited(Haptics.mediumTick());
    if (widget.onRemove == null) return;
    final bin = OverlayEntry(
      builder: (_) => _Bin(key: _binKey, isOver: _isOverBin),
    );
    _bin = bin;
    // Over the navigation bar, which the bin takes the place of.
    Overlay.of(context, rootOverlay: true).insert(bin);
  }

  void _hideBin() {
    _bin?.remove();
    _bin?.dispose();
    _bin = null;
  }

  void _onDropped(int _) {
    final dragged = _dragged;
    if (_isOverBin.value && dragged != null) {
      widget.onRemove?.call(dragged);
    } else if (_travelled < kTouchSlop) {
      widget.onHold?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onUp,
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
        proxyDecorator: (child, _, _) =>
            _Lifted(isOverBin: _isOverBin, child: child),
        onReorderStart: _onLifted,
        onReorderEnd: _onDropped,
        onReorder: (from, to) {
          // On its way to the bin it passed the rows below.
          if (_isOverBin.value) return;
          // It counts `to` before the row is taken out.
          widget.onMove(from, to > from ? to - 1 : to);
        },
      ),
    );
  }
}

/// Where a row is dropped to remove it, at the bottom of the screen while one
/// is dragged.
class _Bin extends StatelessWidget {
  const _Bin({super.key, required this.isOver});

  final ValueListenable<bool> isOver;

  static const double _height = 64;
  static const double _margin = 16;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewPaddingOf(context).bottom;
    return Positioned(
      left: _margin,
      right: _margin,
      bottom: inset + _margin,
      child: IgnorePointer(
        child: ValueListenableBuilder<bool>(
          valueListenable: isOver,
          builder: (context, isOver, _) {
            final red = AppColors.destructive;
            final ink = isOver ? AppColors.onFill : red;
            return Container(
              constraints: const BoxConstraints(minHeight: _height),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isOver
                    ? red
                    : Color.alphaBlend(
                        red.withValues(alpha: 0.1),
                        AppColors.white,
                      ),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: red.withValues(alpha: 0.5)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(LucideIcons.trash2, size: 22, color: ink),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      isOver ? 'Let go to remove' : 'Drag here to remove',
                      style: TextFormats.body.copyWith(color: ink),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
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
  const _Lifted({required this.isOverBin, required this.child});

  /// Whether letting go removes it: it is then in the bin, which says so.
  final ValueListenable<bool> isOverBin;
  final Widget child;

  /// How far it reaches past the row's sides.
  static const double _bleed = 7;

  @override
  Widget build(BuildContext context) {
    final lifted = Stack(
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
    return ValueListenableBuilder<bool>(
      valueListenable: isOverBin,
      builder: (_, isOver, child) =>
          Opacity(opacity: isOver ? 0 : 1, child: child),
      child: lifted,
    );
  }
}
