import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/theme_provider.dart';
import '../utils/color_utils.dart';

/// The app's logo in the rider's own accent and theme.
///
/// Drawn rather than loaded, so a new accent or background needs no new
/// image. `tool/build_app_icons.py` draws the launcher icon from the same
/// shape and colour rules; `test/widgets/app_logo_test.dart` holds the two
/// together.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _LogoPainter(LogoColors.of(context.watch<ThemeProvider>())),
  );
}

/// What each part of the logo is painted in.
@immutable
class LogoColors {
  const LogoColors({
    required this.ground,
    required this.t,
    required this.plus,
    required this.stop,
  });

  factory LogoColors.of(ThemeProvider theme) {
    final accent = theme.accentColor;
    final ground = _over(accent, theme.backgroundColor, _groundWash);
    final line = ensureContrast(accent, ground, minRatio: _minContrast);
    return LogoColors(
      ground: ground,
      t: line,
      plus: _over(line, ground, theme.isDark ? _plusOnDark : _plusOnLight),
      stop: theme.isDark ? theme.textColor : theme.backgroundColor,
    );
  }

  /// How much of the accent is washed over the page to make the ground.
  static const double _groundWash = 0.2;

  /// How strongly the plus is drawn, the T being 1.
  static const double _plusOnLight = 0.45;
  static const double _plusOnDark = 0.5;

  /// How far the T stands out from the ground, whatever the accent.
  static const double _minContrast = 2.3;

  static Color _over(Color color, Color ground, double alpha) =>
      Color.alphaBlend(color.withValues(alpha: alpha), ground);

  final Color ground;
  final Color t;
  final Color plus;
  final Color stop;

  @override
  bool operator ==(Object other) =>
      other is LogoColors &&
      other.ground == ground &&
      other.t == t &&
      other.plus == plus &&
      other.stop == stop;

  @override
  int get hashCode => Object.hash(ground, t, plus, stop);
}

/// Four transit lines forming a T and a plus, joined by two change stops.
/// Coordinates are those of `tool/build_app_icons.py`, in a square of [_side].
class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.colors);

  final LogoColors colors;

  static const double _side = 72;
  static const Radius _corner = Radius.circular(_side * 0.23);
  static const double _lineWidth = 8.5;
  static const double _stopWidth = 4.59;
  static const double _bendY = 49.9;

  /// Far enough past the edge that no line's round end shows.
  static const double _outside = 24;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / _side);
    canvas.clipRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, _side, _side), _corner),
    );
    canvas.drawColor(colors.ground, BlendMode.srcOver);

    final t = _stroke(colors.t, _lineWidth);
    final plus = _stroke(colors.plus, _lineWidth);
    final stop = _stroke(colors.stop, _stopWidth);
    // The T passes over the plus at the top and under it below.
    canvas
      ..drawPath(_stem(x: 23, top: 22.2, radius: 22.1), t)
      ..drawPath(_stem(x: 34.1, top: 12.21, radius: 11), plus)
      ..drawLine(const Offset(-_outside, 20.2), const Offset(46.31, 20.2), t)
      ..drawLine(
        const Offset(14.12, 31.3),
        const Offset(_side + _outside, 31.3),
        plus,
      )
      ..drawLine(const Offset(42.09, 20.75), const Offset(42.09, 30.75), stop)
      ..drawLine(const Offset(23.55, 43.29), const Offset(33.55, 43.29), stop);
  }

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;

  /// Down from [top], then 45 degrees to the right and off the logo.
  static Path _stem({
    required double x,
    required double top,
    required double radius,
  }) {
    final turn = Offset(
      x + radius * (1 - math.sqrt1_2),
      _bendY + radius * math.sqrt1_2,
    );
    const end = _side + _outside;
    return Path()
      ..moveTo(x, top)
      ..lineTo(x, _bendY)
      ..arcToPoint(turn, radius: Radius.circular(radius), clockwise: false)
      ..lineTo(turn.dx + end - turn.dy, end);
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => oldDelegate.colors != colors;
}
