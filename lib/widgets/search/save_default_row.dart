import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/readable_text_scaler.dart';
import '../../utils/haptics.dart';
import '../../theme/text_formats.dart';

/// Keeps or discards the options this search is using.
///
/// Options set in the spine last for one search, which is the point: whether
/// you have a bike today should not rewrite what every future search does.
/// The row says so when this search differs, and the two buttons are always
/// there — a control that appears and disappears is harder to find than one
/// that is simply always in the same place.
class SaveDefaultRow extends StatelessWidget {
  const SaveDefaultRow({
    super.key,
    required this.onReset,
    required this.onSaveAsDefault,
    this.differsFromStored = true,
    this.saved = false,
  });

  final VoidCallback onReset;
  final VoidCallback onSaveAsDefault;

  /// Whether this search has been changed from what a new one starts with.
  final bool differsFromStored;

  /// Set once the save lands, so the row can confirm.
  final bool saved;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);

    final icon = Icon(
      saved
          ? LucideIcons.check
          : (differsFromStored
                ? LucideIcons.pencilLine
                : LucideIcons.settings2),
      size: 13,
      color: saved ? accent : AppColors.faint,
    );
    final status = Text(
      saved
          ? 'Saved as your default'
          : (differsFromStored
                ? 'Changed for this search'
                : 'Using your defaults'),
      style: TextFormats.caption.copyWith(
        color: saved ? accent : AppColors.faint,
      ),
    );
    final actions = [
      _TextAction(
        label: 'Reset',
        enabled: differsFromStored,
        onPressed: onReset,
      ),
      _TextAction(
        label: 'Save as default',
        emphasised: true,
        enabled: differsFromStored,
        onPressed: onSaveAsDefault,
      ),
    ];
    final line = Row(
      children: [
        icon,
        const SizedBox(width: 7),
        Expanded(child: status),
        if (!saved && !isTextLarge(context))
          for (final action in actions) ...[const SizedBox(width: 14), action],
      ],
    );
    if (saved || !isTextLarge(context)) return line;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        line,
        Wrap(alignment: WrapAlignment.end, spacing: 14, children: actions),
      ],
    );
  }
}

class _TextAction extends StatelessWidget {
  const _TextAction({
    required this.label,
    required this.onPressed,
    this.emphasised = false,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onPressed;
  final bool emphasised;

  /// Dimmed rather than hidden when there is nothing to do, so the row keeps
  /// its shape and the buttons keep their place.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled
            ? () {
                Haptics.lightTick();
                onPressed();
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text(
            label,
            style: TextFormats.captionSemibold.copyWith(
              color: enabled
                  ? (emphasised
                        ? accent
                        : AppColors.black.withValues(alpha: 0.6))
                  : AppColors.black.withValues(alpha: 0.25),
            ),
          ),
        ),
      ),
    );
  }
}
