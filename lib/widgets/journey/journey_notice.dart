import 'package:flutter/widgets.dart';

import '../../theme/app_colors.dart';
import '../../theme/text_formats.dart';
import '../../theme/ui_icons.dart';
import '../custom_card.dart';

/// A short line about the journey's current state, with the one action that
/// makes sense for it: it has already happened, its connection has changed,
/// or a change on it can no longer be made.
class JourneyNotice extends StatelessWidget {
  const JourneyNotice({
    super.key,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.tint,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final color = tint ?? AppColors.accentOf(context);
    final actionLabel = this.actionLabel;

    return CustomCard.filled(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(12),
      backgroundColor: color.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextFormats.footnote.copyWith(
                color: AppColors.black.withValues(alpha: 0.8),
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel,
                    style: TextFormats.footnote.copyWith(color: color),
                  ),
                  const SizedBox(width: 2),
                  Icon(UiIcons.next, size: 15, color: color),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
