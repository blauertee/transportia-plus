import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/glyph_styles.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/journey_progress.dart';

/// How a step stands.
enum StepLook {
  /// Still to come.
  ahead,

  /// The ride to take next.
  next,

  /// It may not work out: the change to it got tight.
  atRisk,

  /// It doesn't: the ride is cancelled, or gone before the rider gets there.
  broken,

  /// Behind the clock, or out of reach.
  gone,
}

/// One thing to do on the line. Outlined while it is ahead, filled where it is
/// next, a disc with the marks of Saved trips where it may fail or does.
class StepRing extends StatelessWidget {
  const StepRing({
    super.key,
    required this.icon,
    required this.color,
    this.onColor,
    this.look = StepLook.ahead,
    this.size = JourneyMetrics.ring,
  });

  /// The cross on a change that can't be made, on a journey shown all the same.
  const StepRing.cross({super.key, required this.color})
    : icon = UiIcons.cancelled,
      onColor = null,
      look = StepLook.broken,
      size = crossSize;

  static const double crossSize = 17;

  final IconData icon;
  final Color color;

  /// What reads on [color], for the filled one.
  final Color? onColor;
  final StepLook look;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glyph = size * JourneyMetrics.glyph / JourneyMetrics.ring;
    final gone = color.withValues(alpha: color.a * kTravelledOpacity);
    final (Color fill, Color edge, Widget mark) = switch (look) {
      StepLook.ahead => (
        AppColors.white,
        color,
        Icon(icon, size: glyph, color: color),
      ),
      StepLook.gone => (
        AppColors.white,
        gone,
        Icon(icon, size: glyph, color: gone),
      ),
      StepLook.next => (
        color,
        color,
        Icon(icon, size: glyph + 2, color: onColor ?? AppColors.onFill),
      ),
      StepLook.atRisk => (
        AppColors.alertIcon,
        AppColors.alertIcon,
        Text(
          '!',
          textScaler: TextScaler.noScaling,
          style: GlyphStyles.letter(size * 0.56, color: AppColors.onFill),
        ),
      ),
      StepLook.broken => (
        AppColors.destructive,
        AppColors.destructive,
        Icon(UiIcons.cancelled, size: size * 0.62, color: AppColors.onFill),
      ),
    };
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: edge, width: JourneyMetrics.stroke),
      ),
      child: mark,
    );
  }
}
