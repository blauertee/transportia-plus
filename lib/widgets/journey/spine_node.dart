import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/journey_metrics.dart';
import '../../utils/app_icons.dart';
import '../app_icon_view.dart';

/// The ring on the search card's line that carries a mode's icon, which may be
/// composed of two glyphs.
///
/// It replaces the dot that would otherwise start a segment: the node *is* what
/// is taken there, and the line grows out of its underside.
class SpineNode extends StatelessWidget {
  const SpineNode({
    super.key,
    required this.icon,
    required this.color,
    this.semanticLabel,
  });

  final AppIcon icon;
  final Color color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final node = Container(
      width: JourneyMetrics.ring,
      height: JourneyMetrics.ring,
      decoration: BoxDecoration(
        // Opaque, so the rail passing behind is hidden rather than showing
        // through the glyph.
        color: AppColors.white,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: JourneyMetrics.stroke),
      ),
      alignment: Alignment.center,
      child: AppIconView(icon, size: JourneyMetrics.glyph, color: color),
    );

    final label = semanticLabel;
    if (label == null) return node;
    return Semantics(label: label, child: node);
  }
}
