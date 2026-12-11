import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../providers/theme_provider.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';

/// The rules every centred dialog follows, so they read as one family with
/// each other and with the action sheets (`ActionSheetCard`):
///
/// - Mixes in `Dialog` and is opened with `context.open`, which dims the screen behind and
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
class OverlayDialogCard extends StatefulWidget {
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

  /// The removal the dialog also offers: "Remove favourite". Hidden while
  /// the keyboard is up, so it is never the target nearest the keys.
  final OverlayDestructiveAction? destructive;

  @override
  State<OverlayDialogCard> createState() => _OverlayDialogCardState();
}

class _OverlayDialogCardState extends State<OverlayDialogCard> {
  /// Inside the card's edge, and between the body's blocks.
  static const double _inset = 20;

  /// The widest a card grows: on a tablet or in landscape it stays a
  /// dialog rather than a banner.
  static const double _maxWidth = 400;

  /// Whether the body is scrolled away from its top, and has more below:
  /// a rule then marks the edge, so a cut-off body reads as one.
  bool _above = false;
  bool _below = false;

  bool _wasTyping = false;

  /// Brings the field being typed in above the keyboard once it is up:
  /// the body it sits in has just shrunk to the room left.
  void _revealFocus() {
    final field = FocusManager.instance.primaryFocus?.context;
    if (field == null || !field.mounted) return;
    unawaited(
      // Centred: what takes focus is the line of text, and its box and
      // label around it should show too.
      Scrollable.ensureVisible(field, alignment: 0.5),
    );
  }

  bool _onMetrics(ScrollMetrics metrics) {
    final above = metrics.extentBefore > 0;
    final below = metrics.extentAfter > 0;
    if (above != _above || below != _below) {
      setState(() {
        _above = above;
        _below = below;
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    // The platform already animates the inset with the keyboard; following
    // it frame by frame keeps the card on top of it.
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final typing = keyboard > 0;
    if (typing && !_wasTyping) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealFocus());
    }
    _wasTyping = typing;
    final isDark = ThemeProvider.instance?.isDark ?? false;
    final destructive = typing ? null : widget.destructive;
    final rule = Container(height: 1, color: AppColors.hairline);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(_inset, _inset, _inset, 0),
      child: widget.header,
    );
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(24),
        // On the dark theme the card is the screen's own colour, and a
        // shadow hardly shows: the edge draws it instead.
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
          // Typing, the room above the keyboard goes to the field: the
          // header scrolls away with the body, and only the buttons stay.
          if (!typing) header,
          if (widget.body.isNotEmpty || typing) ...[
            SizedBox(height: typing ? 0 : 16),
            if (_above) rule,
            Flexible(
              // Keyed, so the body, and the field focused in it, stay the
              // same as the header moves in and out of it.
              key: const ValueKey('body'),
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (n) => _onMetrics(n.metrics),
                child: NotificationListener<ScrollNotification>(
                  onNotification: (n) => _onMetrics(n.metrics),
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: _inset),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (typing) ...[
                          widget.header,
                          const SizedBox(height: 16),
                        ],
                        for (final (i, block) in widget.body.indexed) ...[
                          if (i > 0) const SizedBox(height: _inset),
                          block,
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_below) rule,
          ],
          Padding(
            padding: EdgeInsets.fromLTRB(
              _inset,
              typing ? 12 : 24,
              _inset,
              destructive == null ? (typing ? 12 : _inset) : 12,
            ),
            child: widget.actions,
          ),
          if (destructive != null) ...[
            rule,
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: destructive,
            ),
          ],
        ],
      ),
    );
    return Stack(
      children: [
        // While typing, a tap beside the card puts the keyboard away
        // rather than closing the dialog and losing what was typed.
        // Otherwise taps outside fall through to the route's barrier,
        // which closes it: nothing here but the card takes a hit.
        if (typing)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => FocusScope.of(context).unfocus(),
            ),
          ),
        SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: typing ? 8 : 24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _maxWidth),
                  child: card,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The accented icon, title and subtitle an overlay dialog opens with.
class OverlayDialogHeader extends StatelessWidget {
  const OverlayDialogHeader({
    super.key,
    required IconData this.icon,
    required this.title,
    this.subtitle,
  }) : glyph = null;

  /// For a dialog that edits an icon: [glyph], drawn in the accent, is
  /// the one picked, so the header shows the result as it changes.
  const OverlayDialogHeader.glyph({
    super.key,
    required Widget this.glyph,
    required this.title,
    this.subtitle,
  }) : icon = null;

  final IconData? icon;
  final Widget? glyph;

  /// What the dialog does or asks.
  final String title;

  /// What it is about: the item's name, or from → to. Nothing else: no
  /// counts, no state.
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
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppColors.accentWash(accent),
            borderRadius: BorderRadius.circular(10),
          ),
          child: IconTheme(
            data: IconThemeData(size: 20, color: accent),
            child: glyph ?? Icon(icon),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // As an action sheet's title: a dialog is no louder than
              // the screen it was opened over. TalkBack reads it as the
              // dialog's name when it opens.
              Semantics(
                header: true,
                namesRoute: true,
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.heading,
                ),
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
///
/// Darker than [AppText.bodyMuted]: it is what the rider decides on.
class OverlayDialogText extends StatelessWidget {
  const OverlayDialogText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontSize: 15,
      height: 1.35,
      color: AppColors.black.withValues(alpha: 0.72),
    ),
  );
}

/// One input of a dialog's body: its [label], the [child] it labels, and
/// a [hint] under it when what an empty field does needs saying.
class OverlayField extends StatelessWidget {
  const OverlayField({
    super.key,
    required this.label,
    required this.child,
    this.hint,
    this.action,
  });

  final String label;
  final Widget child;
  final String? hint;

  /// What else the input offers, at the end of the label's line: "All
  /// icons".
  final OverlayFieldAction? action;

  @override
  Widget build(BuildContext context) {
    final hint = this.hint;
    final quiet = AppColors.black.withValues(alpha: 0.6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.black.withValues(alpha: 0.7),
                ),
              ),
            ),
            ?action,
          ],
        ),
        const SizedBox(height: 8),
        child,
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint, style: TextStyle(fontSize: 13, color: quiet)),
        ],
      ],
    );
  }
}

/// A link at the end of an [OverlayField]'s label: in the accent, with a
/// chevron, as more of the same is offered elsewhere.
class OverlayFieldAction extends StatelessWidget {
  const OverlayFieldAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    return _Pressable(
      onTap: onTap,
      builder: (pressed) => AnimatedOpacity(
        opacity: pressed ? 0.6 : 1,
        duration: const Duration(milliseconds: 120),
        // Taller than its text, so a thumb finds it; the label's line
        // grows by no more than it.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: accent,
                ),
              ),
              Icon(LucideIcons.chevronRight, size: 16, color: accent),
            ],
          ),
        ),
      ),
    );
  }
}

/// The text input an overlay dialog edits a name through.
///
/// White inside a rule, unlike the grey Cancel under it, and ringed in the
/// accent while it has the keyboard.
class OverlayTextField extends StatefulWidget {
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
  State<OverlayTextField> createState() => _OverlayTextFieldState();
}

class _OverlayTextFieldState extends State<OverlayTextField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  void _onFocus() => setState(() {});

  @override
  void dispose() {
    _focus
      ..removeListener(_onFocus)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final focused = _focus.hasFocus;
    return CupertinoTextField(
      controller: widget.controller,
      focusNode: _focus,
      placeholder: widget.placeholder,
      placeholderStyle: TextStyle(
        fontSize: 16,
        color: AppColors.black.withValues(alpha: 0.4),
      ),
      // One point less inside the thicker ring, so the text stays put.
      padding: EdgeInsets.all(focused ? 15 : 16),
      textInputAction: TextInputAction.done,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(12),
        border: focused
            ? Border.all(color: AppColors.accentOf(context), width: 2)
            : Border.all(color: AppColors.black.withValues(alpha: 0.2)),
      ),
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        color: AppColors.black,
      ),
      onSubmitted: widget.onSubmitted,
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

  /// For a dialog whose body holds its answers, as rows to pick from:
  /// leaving it is the one action left.
  const OverlayDialogActions.cancelOnly({
    super.key,
    required this.onCancel,
    this.cancelLabel = 'Cancel',
  }) : onConfirm = null,
       confirmLabel = '',
       _destructive = false;

  final VoidCallback onCancel;

  /// Null for [OverlayDialogActions.cancelOnly].
  final VoidCallback? onConfirm;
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
      background: AppColors.black.withValues(alpha: 0.05),
      labelColor: AppColors.black,
    );
    final onConfirm = this.onConfirm;
    if (onConfirm == null) return cancel;
    final confirm = _OverlayDialogButton(
      label: confirmLabel,
      onTap: onConfirm,
      background: _destructive
          ? AppColors.destructive
          : AppColors.accentOf(context),
      labelColor: AppColors.onFill,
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

/// Something in a dialog that answers a tap: dimmed while pressed, and
/// read out as a button.
class _Pressable extends StatefulWidget {
  const _Pressable({required this.onTap, required this.builder});

  final VoidCallback onTap;
  final Widget Function(bool pressed) builder;

  @override
  State<_Pressable> createState() => _PressableState();
}

class _PressableState extends State<_Pressable> {
  bool _pressed = false;

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: (_) => _press(true),
      onTapUp: (_) => _press(false),
      onTapCancel: () => _press(false),
      child: widget.builder(_pressed),
    ),
  );
}

class _OverlayDialogButton extends StatelessWidget {
  const _OverlayDialogButton({
    required this.label,
    required this.onTap,
    required this.background,
    required this.labelColor,
  });

  final String label;
  final VoidCallback onTap;
  final Color background;
  final Color labelColor;

  @override
  Widget build(BuildContext context) => _Pressable(
    onTap: onTap,
    builder: (pressed) => AnimatedOpacity(
      opacity: pressed ? 0.6 : 1,
      duration: const Duration(milliseconds: 120),
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
      ),
    ),
  );
}

/// The one removal a dialog offers besides its confirm, under a rule below
/// the actions: quiet enough not to compete with Save, red so it is never
/// mistaken for it.
class OverlayDestructiveAction extends StatelessWidget {
  const OverlayDestructiveAction({
    super.key,
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.destructive;
    return _Pressable(
      onTap: onTap,
      builder: (pressed) => AnimatedOpacity(
        opacity: pressed ? 0.6 : 1,
        duration: const Duration(milliseconds: 120),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(LucideIcons.trash2, size: 18, color: color),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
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

/// Rows to pick from in a dialog's body, in one rounded group: the
/// answers to its question, or the items it manages.
class OverlayRowGroup extends StatelessWidget {
  const OverlayRowGroup({super.key, required this.rows});

  final List<OverlayRow> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.hairline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) Container(height: 1, color: AppColors.hairline),
              row,
            ],
          ],
        ),
      ),
    );
  }
}

/// One row of an [OverlayRowGroup], laid out as an action sheet's option.
/// Its trailing mark says what a tap does: a chevron answers the dialog,
/// a ⋯ opens the item's actions.
class OverlayRow extends StatelessWidget {
  /// An answer to the dialog's question: a tap commits it and closes the
  /// dialog. [outcome] says what picking it does: "Add as Plan D".
  const OverlayRow.answer({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.outcome,
    required this.onTap,
  }) : semanticLabel = null,
       _opensActions = false;

  /// An item the dialog manages: a tap opens its actions.
  const OverlayRow.item({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    required this.semanticLabel,
    required this.onTap,
  }) : outcome = null,
       _opensActions = true;

  final Widget leading;
  final String title;
  final String? subtitle;
  final String? outcome;
  final VoidCallback onTap;

  /// Read in place of the row's text, which alone does not name the item.
  final String? semanticLabel;
  final bool _opensActions;

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    final outcome = this.outcome;
    final accent = AppColors.accentOf(context);
    final faint = AppColors.black.withValues(alpha: 0.4);
    final row = _Pressable(
      onTap: onTap,
      builder: (pressed) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: accent.withValues(alpha: pressed ? 0.12 : 0),
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: AppText.bodyStrong),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.footnote,
                    ),
                  if (outcome != null)
                    Text(
                      outcome,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: accent,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              _opensActions ? LucideIcons.ellipsis : LucideIcons.chevronRight,
              size: _opensActions ? 20 : 18,
              color: faint,
            ),
          ],
        ),
      ),
    );
    final label = semanticLabel;
    if (label == null) return row;
    return Semantics(
      label: label,
      hint: 'Actions',
      excludeSemantics: true,
      child: row,
    );
  }
}
