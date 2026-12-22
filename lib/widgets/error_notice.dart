import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';
import 'pressable_highlight.dart';
import '../theme/text_formats.dart';

class ErrorNotice extends StatelessWidget {
  const ErrorNotice({
    super.key,
    required this.message,
    this.compact = false,
    this.onRetry,
    this.retryLabel = 'Try again',
  });

  final String message;
  final bool compact;

  /// Offered under the message when the failure is worth another attempt.
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final padding = compact
        ? const EdgeInsets.symmetric(horizontal: 12, vertical: 10)
        : const EdgeInsets.all(16);
    final radius = BorderRadius.circular(compact ? 12 : 16);
    final iconSize = compact ? 18.0 : 22.0;
    final format = compact
        ? TextFormats.footnoteMedium
        : TextFormats.subheadlineMedium;
    final actionFormat = compact
        ? TextFormats.footnoteSemibold
        : TextFormats.subheadlineSemibold;
    final spacing = compact ? 6.0 : 8.0;

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.04),
        borderRadius: radius,
        border: Border.all(color: AppColors.black.withValues(alpha: 0.08)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.triangleAlert, size: iconSize, color: accent),
          SizedBox(height: spacing),
          Text(
            message,
            textAlign: TextAlign.center,
            style: format.copyWith(
              color: AppColors.black.withValues(alpha: 0.65),
            ),
          ),
          if (onRetry != null) ...[
            SizedBox(height: spacing),
            PressableHighlight(
              onPressed: onRetry!,
              highlightColor: accent,
              borderRadius: BorderRadius.circular(12),
              enableHaptics: false,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.refreshCw,
                    size: iconSize - 4,
                    color: accent,
                  ),
                  const SizedBox(width: 6),
                  Text(retryLabel, style: actionFormat.copyWith(color: accent)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
