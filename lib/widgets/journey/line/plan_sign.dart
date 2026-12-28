import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/glyph_styles.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/journey_colors.dart';
import 'line_strokes.dart';

/// How another plan stands.
enum PlanSignLook {
  /// A way the rider can go.
  open,

  /// The one to go on with, or a plan to add where nothing carries on.
  needed,

  /// One nobody can go any more.
  lost,
}

/// A plan's sign: its letter on a signpost's arm, which no line's badge is
/// shaped like; a plus for a plan that could be added.
class PlanSign extends StatelessWidget {
  const PlanSign(
    String this.letter, {
    super.key,
    this.look = PlanSignLook.open,
  });

  const PlanSign.add({super.key, bool isNeeded = false})
    : letter = null,
      look = isNeeded ? PlanSignLook.needed : PlanSignLook.open;

  final String? letter;
  final PlanSignLook look;

  static const double _size = 18;

  /// How tall the one to go on with is.
  static const double neededSize = 22;

  /// Of its height: how wide it is, how far left of its middle the letter
  /// stands, clear of the point, and how big that is.
  static const double _width = 1.14;
  static const double _shift = 0.11;
  static const double _letterSize = 0.62;
  static const double _plusSize = 0.66;

  static const double _openEdge = 0.6;
  static const double _lostEdge = 0.25;
  static const double _lostInk = 0.45;

  /// How wide one is beside a plan's name.
  static const double width = _size * _width;

  double get _height => look == PlanSignLook.needed ? neededSize : _size;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final size = _height;
    final (Color fill, Color edge, Color ink) = switch (look) {
      PlanSignLook.needed => (accent, accent, AppColors.onFill),
      PlanSignLook.lost => (
        AppColors.white,
        AppColors.black.withValues(alpha: _lostEdge),
        AppColors.black.withValues(alpha: _lostInk),
      ),
      PlanSignLook.open => (
        AppColors.white,
        accent.withValues(alpha: _openEdge),
        accent,
      ),
    };
    final letter = this.letter;
    return CustomPaint(
      painter: _SignPainter(fill: fill, edge: edge),
      child: SizedBox(
        width: size * _width,
        height: size,
        child: Transform.translate(
          offset: Offset(-size * _shift, 0),
          child: Center(
            child: letter == null
                ? Icon(UiIcons.add, size: size * _plusSize, color: ink)
                : Text(
                    letter,
                    textScaler: TextScaler.noScaling,
                    style: GlyphStyles.letter(size * _letterSize, color: ink),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Where a way is boarded that nobody has saved as a plan: the small ring a
/// place has on every quiet line.
class WayRing extends StatelessWidget {
  const WayRing({super.key});

  static const double _size = 12;

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(size: Size.square(_size), painter: _WayRingPainter());
}

class _WayRingPainter extends CustomPainter {
  const _WayRingPainter();

  @override
  void paint(Canvas canvas, Size size) =>
      paintQuietStop(canvas, size.center(Offset.zero), kStreetLegColor);

  // Its paper follows the theme.
  @override
  bool shouldRepaint(_WayRingPainter old) => true;
}

class _SignPainter extends CustomPainter {
  const _SignPainter({required this.fill, required this.edge});
  final Color fill;
  final Color edge;

  static const double _stroke = 1.3;

  /// Of its height: how far its point sticks out, and how round its corners
  /// are.
  static const double _point = 0.34;
  static const double _corner = 0.2;

  @override
  void paint(Canvas canvas, Size size) {
    final box = (Offset.zero & size).deflate(_stroke / 2);
    final point = box.height * _point;
    final corner = Radius.circular(box.height * _corner);
    final outline = Path()
      ..moveTo(box.left + corner.x, box.top)
      ..lineTo(box.right - point, box.top)
      ..lineTo(box.right, box.center.dy)
      ..lineTo(box.right - point, box.bottom)
      ..lineTo(box.left + corner.x, box.bottom)
      ..arcToPoint(Offset(box.left, box.bottom - corner.y), radius: corner)
      ..lineTo(box.left, box.top + corner.y)
      ..arcToPoint(Offset(box.left + corner.x, box.top), radius: corner)
      ..close();
    canvas
      ..drawPath(outline, Paint()..color = fill)
      ..drawPath(
        outline,
        Paint()
          ..color = edge
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = _stroke,
      );
  }

  @override
  bool shouldRepaint(_SignPainter old) => old.fill != fill || old.edge != edge;
}
