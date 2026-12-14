import 'package:flutter/widgets.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import 'bottom_overlay_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// One of the choices a [ChoiceSheet] offers: its name, an icon, and a line
/// saying what picking it means.
class ChoiceOption<T> {
  const ChoiceOption({
    required this.value,
    required this.label,
    required this.icon,
    this.subtitle,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData icon;
  final String? subtitle;
  final bool enabled;
}

/// Every choice of a setting with its icon and what it means, the picked
/// one marked. Answers with the option picked.
class ChoiceSheet<T extends Object> extends StatelessWidget with Sheet<T> {
  const ChoiceSheet({
    super.key,
    required this.title,
    required this.selected,
    required this.options,
  });

  /// The setting's name: a fixed text, so it also names the sheet.
  final String title;
  final T selected;
  final List<ChoiceOption<T>> options;

  @override
  String get routeLabel => title;

  @override
  Widget build(BuildContext context) {
    return BottomOverlayCard(
      title: title,
      maxHeightFactor: 0.6,
      onDismiss: context.goBack,
      child: Flexible(
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (int i = 0; i < options.length; i++) ...[
                _ChoiceTile(
                  option: options[i],
                  selected: options[i].value == selected,
                  onTap: options[i].enabled
                      ? () => answer(context, options[i].value)
                      : null,
                ),
                if (i != options.length - 1) const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChoiceTile<T> extends StatelessWidget {
  const _ChoiceTile({
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final ChoiceOption<T> option;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final enabled = option.enabled;
    final textColor = enabled
        ? (selected ? accent : AppColors.black)
        : AppColors.black.withValues(alpha: 0.4);
    final subtitleColor = enabled
        ? AppColors.black.withValues(alpha: 0.55)
        : AppColors.black.withValues(alpha: 0.35);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentWash(accent) : AppColors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? accent : const Color(0x14000000),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                option.icon,
                size: 16,
                color: enabled ? accent : accent.withValues(alpha: 0.45),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                  if (option.subtitle != null)
                    Text(
                      option.subtitle!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: subtitleColor,
                      ),
                    ),
                ],
              ),
            ),
            if (!enabled)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.black.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  'Soon',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black.withValues(alpha: 0.4),
                  ),
                ),
              )
            else
              Icon(
                LucideIcons.check,
                size: 16,
                color: selected ? accent : const Color(0x00000000),
              ),
          ],
        ),
      ),
    );
  }
}
