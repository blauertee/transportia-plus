import 'package:flutter/cupertino.dart';

import '../navigation/routes.dart';
import '../utils/app_icons.dart';
import 'app_icon_view.dart';
import 'icon_picker.dart';
import 'overlay_dialog.dart';

/// What was done in a [NameIconDialog].
sealed class NameIconEdit {
  const NameIconEdit();
}

/// Saved: the trimmed name and the picked icon's name, already in the form
/// it is saved in.
class NameIconSaved extends NameIconEdit {
  const NameIconSaved(this.name, this.iconName);

  final String name;
  final String iconName;
}

/// To be removed.
class NameIconRemoved extends NameIconEdit {
  const NameIconRemoved();
}

/// A name and an icon to set together: a favourite's, a search-card
/// section's.
///
/// The caller decides what it is called, which icons come first, how the
/// full picker behind them is labelled, and whether the thing can be
/// removed from here at all.
class NameIconDialog extends StatefulWidget with Dialog<NameIconEdit> {
  const NameIconDialog({
    super.key,
    required this.title,
    required this.name,
    required this.iconName,
    required this.suggestions,
    required this.pickerTitle,
    this.subtitle,
    this.namePlaceholder = 'Enter name',
    this.nameHint,
    this.pickerConfirmLabel = 'Use icon',
    this.deleteLabel,
  });

  final String title;

  /// What is being edited, when the name field may not say it: a
  /// favourite's own name under the one the rider gave it.
  final String? subtitle;

  /// The name the field starts with; empty for none set.
  final String name;
  final String iconName;

  /// Offered as tiles; the full picker is one tap further.
  final List<String> suggestions;

  final String pickerTitle;
  final String pickerConfirmLabel;
  final String namePlaceholder;

  /// Under the field: what leaving it empty does.
  final String? nameHint;

  /// Null for something that cannot be removed.
  final String? deleteLabel;

  @override
  String get routeLabel => title;

  @override
  State<NameIconDialog> createState() => _NameIconDialogState();
}

class _NameIconDialogState extends State<NameIconDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  );
  late String _icon = AppIcons.canonical(widget.iconName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Tiles in a row of the grid.
  static const int _columns = 6;

  /// Between tiles, either way.
  static const double _gap = 8;

  /// The suggestions, with the current icon first when it is not one of
  /// them, so what is picked is always on show. It then takes the last
  /// suggestion's place rather than start a row of its own.
  List<String> get _tiles {
    final suggested = [
      for (final name in widget.suggestions) AppIcons.canonical(name),
    ];
    if (suggested.contains(_icon)) return suggested;
    final tiles = [_icon, ...suggested];
    if (tiles.length % _columns == 1) tiles.removeLast();
    return tiles;
  }

  Future<void> _openPicker() async {
    final picked = await context.open(
      IconPickerScreen(
        title: widget.pickerTitle,
        confirmLabel: widget.pickerConfirmLabel,
        selected: _icon,
        suggestions: widget.suggestions,
      ),
    );
    if (picked != null && mounted) setState(() => _icon = picked);
  }

  void _save() =>
      widget.answer(context, NameIconSaved(_name.text.trim(), _icon));

  void _delete() => widget.answer(context, const NameIconRemoved());

  @override
  Widget build(BuildContext context) {
    return OverlayDialogCard(
      header: OverlayDialogHeader.glyph(
        glyph: AppIconView(AppIcons.resolve(_icon)),
        title: widget.title,
        subtitle: widget.subtitle,
      ),
      body: [
        OverlayField(
          label: 'Name',
          hint: widget.nameHint,
          child: OverlayTextField(
            controller: _name,
            placeholder: widget.namePlaceholder,
            onSubmitted: (_) => _save(),
          ),
        ),
        OverlayField(
          label: 'Icon',
          action: OverlayFieldAction(label: 'All icons', onTap: _openPicker),
          child: LayoutBuilder(
            builder: (context, constraints) {
              // Six to a row, sized to fill the width.
              final side =
                  (constraints.maxWidth - _gap * (_columns - 1)) / _columns;
              return Wrap(
                spacing: _gap,
                runSpacing: _gap,
                children: [
                  for (final name in _tiles)
                    IconTile(
                      icon: AppIcons.resolve(name),
                      selected: name == _icon,
                      semanticLabel: AppIcons.spokenName(name),
                      size: side,
                      onTap: () => setState(() => _icon = name),
                    ),
                ],
              );
            },
          ),
        ),
      ],
      actions: OverlayDialogActions(onCancel: context.goBack, onConfirm: _save),
      destructive: switch (widget.deleteLabel) {
        final label? => OverlayDestructiveAction(label: label, onTap: _delete),
        null => null,
      },
    );
  }
}
