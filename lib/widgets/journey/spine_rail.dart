import 'package:flutter/widgets.dart';

import '../../theme/journey_metrics.dart';

/// One row's stretch of the search card's journey line.
///
/// Each row paints its own full-height piece: adjacent rows then touch and read
/// as a single unbroken spine. A row that carries a node insets the top by the
/// node's diameter, so that the colour changes exactly at the ring.
class SpineRail extends StatelessWidget {
  const SpineRail({
    super.key,
    required this.color,
    this.dashed = false,
    this.topInset = 0,
    this.bottomInset = 0,
  });

  final Color color;

  /// Street legs are dashed: you are not on rails, and the line should not
  /// pretend you are.
  final bool dashed;

  /// Where the line starts and stops within this row, measured from each edge.
  final double topInset;
  final double bottomInset;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _RailPainter(
      color: color,
      dashed: dashed,
      topInset: topInset,
      bottomInset: bottomInset,
    ),
    size: Size.infinite,
  );
}

class _RailPainter extends CustomPainter {
  const _RailPainter({
    required this.color,
    required this.dashed,
    required this.topInset,
    required this.bottomInset,
  });

  final Color color;
  final bool dashed;
  final double topInset;
  final double bottomInset;

  @override
  void paint(Canvas canvas, Size size) {
    final top = topInset;
    final bottom = size.height - bottomInset;
    if (bottom <= top) return;
    final pen = Paint()
      ..color = color
      ..strokeWidth = JourneyMetrics.stroke
      // Round, because Lucide's own strokes are round-capped and a flat line
      // beside a round glyph reads as a different pen.
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final x = size.width / 2;
    if (!dashed) {
      canvas.drawLine(Offset(x, top), Offset(x, bottom), pen);
      return;
    }

    const step = JourneyMetrics.dash + JourneyMetrics.dashGap;
    // Inset by half the stroke at each end so the round caps of the first and
    // last dash stay inside the stretch this row owns.
    const half = JourneyMetrics.stroke / 2;
    for (var y = top + half; y < bottom - half; y += step) {
      final end = (y + JourneyMetrics.dash).clamp(top + half, bottom - half);
      canvas.drawLine(Offset(x, y), Offset(x, end), pen);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.color != color ||
      old.dashed != dashed ||
      old.topInset != topInset ||
      old.bottomInset != bottomInset;
}
