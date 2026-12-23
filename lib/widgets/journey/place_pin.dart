import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/glyph_styles.dart';
import 'journey_bars.dart';

/// A map pin with a [mark] in it, for which place a plan starts or ends at:
/// see `utils/plan_places.dart`.
class PlacePin extends StatelessWidget {
  const PlacePin({
    super.key,
    required this.mark,
    this.isFaint = false,
    this.scale = 1,
  });

  final String mark;

  /// A destination no longer got to.
  final bool isFaint;

  /// How much bigger than at the usual text size.
  final double scale;

  static const Size size = Size(14, 18);

  @override
  Widget build(BuildContext context) {
    final pin = CustomPaint(
      size: size * scale,
      painter: _PinPainter(
        mark: mark,
        scale: scale,
        color: AppColors.accentOf(context),
        style: DefaultTextStyle.of(
          context,
        ).style.merge(GlyphStyles.letter(_fontSize, color: AppColors.onFill)),
      ),
    );
    return isFaint ? Opacity(opacity: kLostOpacity, child: pin) : pin;
  }

  static const double _fontSize = 11.5;
}

class _PinPainter extends CustomPainter {
  const _PinPainter({
    required this.mark,
    required this.scale,
    required this.color,
    required this.style,
  });

  final String mark;
  final double scale;
  final Color color;
  final TextStyle style;

  /// How far the baseline is below the middle of the pin's round head: about
  /// half a digit's height. The same for the small letters, whose heights
  /// differ.
  static const double _drop = 4.4;

  /// The room left beside a mark of two digits.
  static const double _margin = 2;

  @override
  void paint(Canvas canvas, Size _) {
    canvas.scale(scale);
    final Size(width: w, height: h) = PlacePin.size;
    final r = w / 2;
    canvas.drawPath(
      Path()
        ..moveTo(r, h)
        ..cubicTo(r * 0.75, h * 0.93, 0, h * 0.7, 0, r)
        ..arcToPoint(Offset(w, r), radius: Radius.circular(r))
        ..cubicTo(w, h * 0.7, r * 1.25, h * 0.93, r, h)
        ..close(),
      Paint()..color = color,
    );

    final text = TextPainter(
      text: TextSpan(text: mark, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final fit = math.min(1.0, (w - 2 * _margin) / text.width);
    final baseline = text.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    canvas
      ..translate(r, r)
      ..scale(fit);
    text.paint(canvas, Offset(-text.width / 2, _drop - baseline));
    text.dispose();
  }

  @override
  bool shouldRepaint(_PinPainter old) =>
      old.mark != mark ||
      old.scale != scale ||
      old.color != color ||
      old.style != style;
}
