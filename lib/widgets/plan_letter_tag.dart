import 'package:flutter/widgets.dart';

import '../models/saved_trip.dart';
import '../theme/app_colors.dart';
import '../theme/glyph_styles.dart';

/// The letter of one plan of a saved trip, in a small rounded square:
/// filled for Plan A, washed and outlined for the others.
class PlanLetterTag extends StatelessWidget {
  const PlanLetterTag({super.key, required this.letter, this.size = 20})
    : _letterSize = size * 0.62,
      _radius = size * 0.3,
      _outlineOnly = false;

  /// Beside the plan's rides drawn as bars: an outline alone, Plan A's too,
  /// since a filled square reads as one of the bars.
  const PlanLetterTag.outlined({
    super.key,
    required this.letter,
    this.size = 18,
  }) : _letterSize = size * 0.62,
       _radius = size * 0.3,
       _outlineOnly = true;

  /// Standing for the whole plan in the plan switcher: as tall as a plan
  /// written out there, with the same corners. Never filled, not even Plan
  /// A's: at this size a fill outweighs the plan that is open.
  const PlanLetterTag.tile({super.key, required this.letter})
    : size = tileSize,
      _letterSize = 15,
      _radius = tileRadius,
      _outlineOnly = true;

  static const double tileSize = 40;
  static const double tileRadius = 10;

  final String letter;
  final double size;
  final double _letterSize;
  final double _radius;
  final bool _outlineOnly;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final filled = !_outlineOnly && letter == kMainPlanLetter;
    return Semantics(
      label: 'Plan $letter',
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: switch ((filled, _outlineOnly)) {
            (true, _) => accent,
            (_, true) => null,
            _ => AppColors.accentWash(accent),
          },
          borderRadius: BorderRadius.circular(_radius),
          border: filled
              ? null
              : Border.all(color: accent.withValues(alpha: 0.5)),
        ),
        child: Text(
          letter,
          // Part of the box, which stays [size] at any text size.
          textScaler: TextScaler.noScaling,
          style: GlyphStyles.letter(
            _letterSize,
            color: filled ? AppColors.onFill : accent,
          ),
        ),
      ),
    );
  }
}
