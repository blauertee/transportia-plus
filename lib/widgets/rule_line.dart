import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// One line under a settings page's "How it works": what the feature does
/// or doesn't do, after an icon in the accent.
class RuleLine extends StatelessWidget {
  const RuleLine({super.key, required this.icon, required this.text})
    : isHint = false;

  /// A way it could work instead, greyed out next to the way it does.
  const RuleLine.hint({super.key, required this.icon, required this.text})
    : isHint = true;

  final IconData icon;
  final String text;
  final bool isHint;

  @override
  Widget build(BuildContext context) {
    final iconColor = isHint
        ? AppColors.black.withValues(alpha: 0.3)
        : AppColors.accentOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: iconColor),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: AppText.bodyMuted)),
        ],
      ),
    );
  }
}
