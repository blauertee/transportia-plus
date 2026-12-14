import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_text.dart';
import '../../widgets/section_title.dart';
import '../../widgets/settings_card.dart';
import '../../widgets/settings_tile.dart';

/// One titled group of the options screen, drawn as every settings page
/// draws a section: a title, what the group is about, then its settings.
///
/// Each [OptionsRow] or [ChoiceCard] brings its own card;
/// [OptionsGroup.joined] puts the children on one card instead.
class OptionsGroup extends StatelessWidget {
  const OptionsGroup({
    super.key,
    required this.title,
    required this.children,
    this.description,
  }) : joined = false;

  /// The children on one card, split by hairlines: for fields read
  /// together, as a server's host and version are.
  const OptionsGroup.joined({
    super.key,
    required this.title,
    required this.children,
    this.description,
  }) : joined = true;

  final String title;
  final List<Widget> children;

  /// A line under the title, for what applies to the group as a whole.
  final String? description;
  final bool joined;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(text: title),
        if (description case final description?) ...[
          const SizedBox(height: 8),
          Text(description, style: AppText.bodyFaint),
        ],
        const SizedBox(height: 16),
        if (joined)
          SettingsCard(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: _separated(
                Container(
                  height: 1,
                  color: AppColors.black.withValues(alpha: 0.06),
                ),
              ),
            ),
          )
        else
          _separated(const SizedBox(height: 12)),
      ],
    );
  }

  Widget _separated(Widget separator) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, child) in children.indexed) ...[
        if (i > 0) separator,
        child,
      ],
    ],
  );
}

/// One setting of an [OptionsGroup], on its own card as the other settings
/// pages draw one: icon, name, what it does, and what it is set to, with the
/// control that changes it underneath when it needs more room than a
/// trailing value.
class OptionsRow extends StatelessWidget {
  const OptionsRow({
    super.key,
    required this.icon,
    required this.label,
    this.value,
    this.trailing,
    this.description,
    this.below,
    this.muted = false,
    this.onTap,
  });

  final IconData icon;
  final String label;

  /// The current setting, in the accent, at the end of the row.
  final String? value;

  /// A control at the end of the row, in place of [value].
  final Widget? trailing;
  final String? description;
  final Widget? below;

  /// Greys the icon and value, for a setting that is switched off.
  final bool muted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final quiet = AppColors.black.withValues(alpha: 0.45);
    final value = this.value;
    final tile = SettingsTile(
      icon: icon,
      iconColor: muted ? quiet : null,
      title: label,
      subtitle: description,
      trailingIcon: null,
      trailing:
          trailing ??
          (value == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: muted ? quiet : accent,
                    ),
                  ),
                )),
    );

    return SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The tile is one target: a rider taps the card, not the switch
          // at its end. What is [below] is left out, since it holds
          // controls of its own.
          if (onTap case final onTap?)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: tile,
              ),
            )
          else
            tile,
          if (below case final below?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: below,
            ),
        ],
      ),
    );
  }
}

/// A labelled one-line text field inside an [OptionsGroup], for hosts and
/// version strings.
///
/// The placeholder is the value in use when the field is left empty, and
/// the reset icon appears only once something else has been typed.
class OptionsTextRow extends StatelessWidget {
  const OptionsTextRow({
    super.key,
    required this.label,
    required this.controller,
    required this.placeholder,
    required this.onSubmitted,
    required this.isCustom,
    required this.onReset,
    this.focusNode,
    this.keyboardType,
    this.labelWidth = 92,
    this.errorText,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final String placeholder;
  final ValueChanged<String> onSubmitted;
  final bool isCustom;
  final VoidCallback onReset;
  final TextInputType? keyboardType;
  final double labelWidth;

  /// Why what was typed was not kept, shown under the field until the next
  /// try. Null when there is nothing wrong.
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final error = errorText;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildField(),
          if (error != null)
            Padding(
              padding: EdgeInsets.only(left: labelWidth, bottom: 4),
              child: Text(
                error,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  color: AppColors.cancelled,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildField() {
    return Row(
      children: [
        SizedBox(
          width: labelWidth,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: AppColors.black.withValues(alpha: 0.65),
            ),
          ),
        ),
        Expanded(
          child: CupertinoTextField.borderless(
            controller: controller,
            focusNode: focusNode,
            placeholder: placeholder,
            style: TextStyle(fontSize: 14.5, color: AppColors.black),
            placeholderStyle: TextStyle(
              fontSize: 14.5,
              color: AppColors.black.withValues(alpha: 0.3),
            ),
            padding: const EdgeInsets.symmetric(vertical: 8),
            autocorrect: false,
            keyboardType: keyboardType,
            textInputAction: TextInputAction.done,
            onSubmitted: onSubmitted,
          ),
        ),
        if (isCustom)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onReset,
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Icon(
                LucideIcons.rotateCcw,
                size: 14,
                color: AppColors.black.withValues(alpha: 0.35),
              ),
            ),
          ),
      ],
    );
  }
}

/// Small print under a row or a group.
class OptionsNote extends StatelessWidget {
  const OptionsNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 12,
      height: 1.3,
      color: AppColors.black.withValues(alpha: 0.45),
    ),
  );
}
