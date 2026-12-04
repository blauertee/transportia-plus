import 'package:flutter/widgets.dart';

import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import 'bottom_overlay_card.dart';
import 'pressable_highlight.dart';

/// A sheet of [SheetOption]s under [title]: the actions on something the
/// rider tapped. Each option closes the sheet before it runs.
Future<void> showActionSheet(
  BuildContext context, {
  required String title,
  required List<SheetOption> Function(VoidCallback close) options,
}) => context.openSheet<void>(
  label: title,
  builder: (sheetContext) {
    void close() => Navigator.of(sheetContext).pop();
    return BottomOverlayCard(
      title: title,
      onDismiss: close,
      child: Column(mainAxisSize: MainAxisSize.min, children: options(close)),
    );
  },
);

/// One action in a sheet: a round icon, a title and what it does.
class SheetOption extends StatelessWidget {
  const SheetOption({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.turnIcon = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// The icon turned upside down: the split glyph for "backup from here",
  /// whose paths then fork on from the point above, as in the itinerary.
  final bool turnIcon;

  /// Null when this way of sharing does not work for the trip.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final row = Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: AppColors.accentWash(accent),
                shape: BoxShape.circle,
              ),
              child: RotatedBox(
                quarterTurns: turnIcon ? 2 : 0,
                child: Icon(icon, size: 20, color: accent),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.bodyStrong),
                  const SizedBox(height: 2),
                  Text(subtitle, style: AppText.bodyMuted),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      button: true,
      enabled: onTap != null,
      // Inside the highlight even when it cannot be tapped, so every row
      // takes the same padding and they line up.
      child: IgnorePointer(
        ignoring: onTap == null,
        child: PressableHighlight(
          onPressed: onTap ?? () {},
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          child: row,
        ),
      ),
    );
  }
}
