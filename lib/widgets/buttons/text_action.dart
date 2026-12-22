import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../pressable_highlight.dart';

/// Something to do that is only words in the accent: "See previous",
/// "Dismiss". An [icon] saying what it does leads; a [chevron] saying where
/// it goes trails.
class TextAction extends StatelessWidget {
  const TextAction({
    super.key,
    required this.label,
    this.icon,
    this.chevron,
    required this.onTap,
  }) : _padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6);

  /// Under text it belongs to, its words starting where that text does.
  const TextAction.flush({
    super.key,
    required this.label,
    this.icon,
    this.chevron,
    required this.onTap,
  }) : _padding = const EdgeInsets.symmetric(vertical: 6);

  final String label;
  final IconData? icon;
  final IconData? chevron;
  final VoidCallback onTap;
  final EdgeInsetsGeometry _padding;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final icon = this.icon;
    final chevron = this.chevron;
    return Semantics(
      button: true,
      child: PressableHighlight(
        onPressed: onTap,
        borderRadius: BorderRadius.circular(12),
        enableHaptics: false,
        padding: _padding,
        child: ConstrainedBox(
          // With the highlight's own padding, tall enough to hit.
          constraints: const BoxConstraints(minHeight: 28),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 8),
              ],
              Flexible(child: Text(label, style: AppText.actionOf(context))),
              if (chevron != null) ...[
                const SizedBox(width: 6),
                Icon(chevron, size: 18, color: accent),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
