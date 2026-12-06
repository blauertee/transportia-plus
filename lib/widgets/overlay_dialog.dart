import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// The rules every centred dialog follows, so they read as one family with
/// each other and with the action sheets (`ActionSheetCard`):
///
/// - Opened with `context.openDialog`, which dims the screen behind and
///   closes on a tap outside the card.
/// - The **title** says what the dialog does or asks, in a few words, in
///   sentence case: "Edit favourite", "Remove the calendar?". The item it
///   is about goes in the **subtitle**: its name, or from → to.
/// - The **body** explains, or holds the fields; it alone scrolls when the
///   card does not fit, so the header and the buttons stay in view.
/// - The **actions** end every dialog: Cancel, then the confirm, named for
///   what it does. A confirm that deletes is [OverlayDialogActions.destructive].
/// - At most one secondary removal, [OverlayDestructiveAction], under the
///   actions.
///
/// The card owns the spacing between these parts; callers pass none.
class OverlayDialogCard extends StatelessWidget {
  const OverlayDialogCard({
    super.key,
    required this.header,
    this.body = const [],
    required this.actions,
    this.destructive,
  });

  final OverlayDialogHeader header;

  /// Each entry a block of its own, spaced apart: a paragraph, a field.
  final List<Widget> body;

  final Widget actions;

  /// The removal the dialog also offers: "Remove favourite".
  final OverlayDestructiveAction? destructive;

  /// Inside the card's edge, and between the body's blocks.
  static const double _inset = 20;

  /// The widest a card grows: on a tablet or in landscape it stays a
  /// dialog rather than a banner.
  static const double _maxWidth = 400;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final isDark = ThemeProvider.instance?.isDark ?? false;
    final destructive = this.destructive;
    // Taps outside the card fall through to the route's barrier, which
    // closes the dialog: nothing here but the card takes a hit.
    return SafeArea(
      child: AnimatedPadding(
        // Lifted clear of the keyboard, so the field being typed in and
        // the buttons under it stay in view.
        padding: EdgeInsets.only(bottom: keyboard),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.white,
                  borderRadius: BorderRadius.circular(24),
                  // On the dark theme the card is the screen's own colour,
                  // and a shadow hardly shows: the edge draws it instead.
                  border: isDark ? Border.all(color: AppColors.hairline) : null,
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x40000000),
                      blurRadius: 24,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        _inset,
                        _inset,
                        _inset,
                        0,
                      ),
                      child: header,
                    ),
                    if (body.isNotEmpty)
                      Flexible(
                        child: SingleChildScrollView(
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(
                            _inset,
                            16,
                            _inset,
                            0,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final (i, block) in body.indexed) ...[
                                if (i > 0) const SizedBox(height: _inset),
                                block,
                              ],
                            ],
                          ),
                        ),
                      ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        _inset,
                        24,
                        _inset,
                        destructive == null ? _inset : 12,
                      ),
                      child: actions,
                    ),
                    if (destructive != null) ...[
                      Container(height: 1, color: AppColors.hairline),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                        child: destructive,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The accented icon, title and subtitle an overlay dialog opens with.
class OverlayDialogHeader extends StatelessWidget {
  const OverlayDialogHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;

  /// What the dialog does or asks.
  final String title;

  /// What it is about: the item's name, or from → to.
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final subtitle = this.subtitle;

    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.accentWash(accent),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: accent),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // As an action sheet's title: a dialog is no louder than
              // the screen it was opened over.
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppText.heading,
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyMuted,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A paragraph of a dialog's body: what will happen, and what is kept.
class OverlayDialogText extends StatelessWidget {
  const OverlayDialogText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: AppText.bodyMuted);
}

/// One input of a dialog's body: its [label], the [child] it labels, and
/// a [hint] under it when what an empty field does needs saying.
class OverlayField extends StatelessWidget {
  const OverlayField({
    super.key,
    required this.label,
    required this.child,
    this.hint,
  });

  final String label;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: AppColors.black,
          ),
        ),
        const SizedBox(height: 8),
        child,
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint, style: AppText.caption),
        ],
      ],
    );
  }
}

/// The text input an overlay dialog edits a name through.
class OverlayTextField extends StatelessWidget {
  const OverlayTextField({
    super.key,
    required this.controller,
    required this.placeholder,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String placeholder;

  /// The keyboard's Done: in a dialog, the confirm.
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return CupertinoTextField(
      controller: controller,
      placeholder: placeholder,
      padding: const EdgeInsets.all(16),
      textInputAction: TextInputAction.done,
      decoration: BoxDecoration(
        color: AppColors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: AppColors.black,
      ),
      onSubmitted: onSubmitted,
    );
  }
}

/// The Cancel / confirm pair every overlay dialog ends with.
///
/// Side by side; stacked, the confirm on top, when the rider's text size
/// leaves the labels no room.
class OverlayDialogActions extends StatelessWidget {
  const OverlayDialogActions({
    super.key,
    required this.onCancel,
    required this.onConfirm,
    this.confirmLabel = 'Save',
    this.cancelLabel = 'Cancel',
  }) : _destructive = false;

  /// For a confirm that deletes: filled in [AppColors.destructive], so it
  /// never looks like a Save.
  const OverlayDialogActions.destructive({
    super.key,
    required this.onCancel,
    required this.onConfirm,
    required this.confirmLabel,
    this.cancelLabel = 'Cancel',
  }) : _destructive = true;

  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final String confirmLabel;
  final String cancelLabel;
  final bool _destructive;

  /// Text scaled past this stacks the buttons.
  static const double _stackAtScale = 1.3;

  @override
  Widget build(BuildContext context) {
    final cancel = _OverlayDialogButton(
      label: cancelLabel,
      onTap: onCancel,
      background: AppColors.black.withValues(alpha: 0.03),
      border: AppColors.hairline,
      labelColor: AppColors.black,
    );
    final confirm = _OverlayDialogButton(
      label: confirmLabel,
      onTap: onConfirm,
      background: _destructive
          ? AppColors.destructive
          : AppColors.accentOf(context),
      labelColor: AppColors.solidWhite,
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    if (scale > _stackAtScale) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [confirm, const SizedBox(height: 8), cancel],
      );
    }
    return Row(
      children: [
        Expanded(child: cancel),
        const SizedBox(width: 12),
        Expanded(child: confirm),
      ],
    );
  }
}

class _OverlayDialogButton extends StatefulWidget {
  const _OverlayDialogButton({
    required this.label,
    required this.onTap,
    required this.background,
    required this.labelColor,
    this.border,
  });

  final String label;
  final VoidCallback onTap;
  final Color background;
  final Color labelColor;
  final Color? border;

  @override
  State<_OverlayDialogButton> createState() => _OverlayDialogButtonState();
}

class _OverlayDialogButtonState extends State<_OverlayDialogButton> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final border = widget.border;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        child: AnimatedOpacity(
          opacity: _pressed ? 0.6 : 1,
          duration: const Duration(milliseconds: 120),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: widget.background,
              borderRadius: BorderRadius.circular(12),
              border: border == null ? null : Border.all(color: border),
            ),
            child: Text(
              widget.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: widget.labelColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The one removal a dialog offers besides its confirm, under a rule below
/// the actions: quiet enough not to compete with Save, red so it is never
/// mistaken for it.
class OverlayDestructiveAction extends StatefulWidget {
  const OverlayDestructiveAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  State<OverlayDestructiveAction> createState() =>
      _OverlayDestructiveActionState();
}

class _OverlayDestructiveActionState extends State<OverlayDestructiveAction> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final color = AppColors.destructive;
    return Semantics(
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(
            color: _pressed
                ? color.withValues(alpha: 0.1)
                : color.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(LucideIcons.trash2, size: 18, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
