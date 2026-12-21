import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../navigation/routes.dart';
import '../../theme/app_colors.dart';
import '../choice_sheet.dart';
import '../settings_card.dart';
import '../settings_tile.dart';

/// How long a segment takes to take on, or shed, its picked colours.
const Duration _kSegmentTransition = Duration(milliseconds: 140);

/// A setting with a few choices, on the page's faint card: its name with the
/// picked choice under it, and one icon per choice at the end to switch
/// straight to it.
///
/// The icons are a shortcut, never the only way to tell the choices apart:
/// tapping the name opens a [ChoiceSheet] with every choice in words and
/// what it means.
class ChoiceCard<T extends Object> extends StatelessWidget {
  const ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.choices,
    required this.selected,
    required this.onChanged,
  }) : assert(choices.length > 1);

  /// The setting's own icon, beside its name.
  final IconData icon;

  /// The setting's name; also the sheet's title.
  final String title;

  /// Each choice with its icon, name and what it means, in the order the
  /// icons are shown.
  final List<ChoiceOption<T>> choices;
  final T selected;
  final ValueChanged<T> onChanged;

  ChoiceOption<T>? get _picked =>
      choices.where((choice) => choice.value == selected).firstOrNull;

  Future<void> _openSheet(BuildContext context) async {
    final picked = await context.open(
      ChoiceSheet(title: title, selected: selected, options: choices),
    );
    if (picked != null && picked != selected) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsCard(
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: '$title: ${_picked?.label ?? ''}. Show every choice',
              // Excluding what is under it drops the detector's tap too.
              onTap: () => unawaited(_openSheet(context)),
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => unawaited(_openSheet(context)),
                child: SettingsTile(
                  icon: icon,
                  title: title,
                  subtitle: _picked?.label,
                  trailingIcon: null,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: _Segments(
              choices: choices,
              selected: selected,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// The choices as a row of icons, the picked one filled in the accent.
class _Segments<T extends Object> extends StatelessWidget {
  const _Segments({
    required this.choices,
    required this.selected,
    required this.onChanged,
  });

  final List<ChoiceOption<T>> choices;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final choice in choices)
            _segment(choice, isPicked: choice.value == selected, accent),
        ],
      ),
    );
  }

  Widget _segment(
    ChoiceOption<T> choice,
    Color accent, {
    required bool isPicked,
  }) {
    void pick() {
      if (choice.enabled && !isPicked) onChanged(choice.value);
    }

    return Semantics(
      container: true,
      button: true,
      selected: isPicked,
      enabled: choice.enabled,
      label: choice.label,
      onTap: pick,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: pick,
        child: AnimatedContainer(
          duration: _kSegmentTransition,
          width: 38,
          height: 30,
          decoration: BoxDecoration(
            color: isPicked ? accent : const Color(0x00000000),
            borderRadius: BorderRadius.circular(7.5),
          ),
          child: Icon(
            choice.icon,
            size: 16,
            color: isPicked
                ? AppColors.onFill
                : AppColors.black.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }
}
