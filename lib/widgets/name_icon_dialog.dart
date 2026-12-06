import 'package:flutter/cupertino.dart';

import '../utils/app_icons.dart';
import 'app_icon_view.dart';
import 'icon_picker.dart';
import 'overlay_dialog.dart';

/// A name and an icon to set together: a favourite's, a search-card
/// section's.
///
/// The caller decides what it is called, which icons come first, how the
/// full picker behind them is labelled, and whether the thing can be
/// removed from here at all.
class NameIconDialog extends StatefulWidget {
  const NameIconDialog({
    super.key,
    required this.title,
    required this.name,
    required this.iconName,
    required this.suggestions,
    required this.pickerTitle,
    required this.onSaved,
    this.subtitle,
    this.namePlaceholder = 'Enter name',
    this.nameHint,
    this.pickerConfirmLabel = 'Use icon',
    this.deleteLabel,
    this.onDeleted,
  }) : assert(
         (deleteLabel == null) == (onDeleted == null),
         'A removable thing needs both the label and the action.',
       );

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

  /// Given the trimmed name and the picked icon's name, already in the form
  /// it is saved in.
  final void Function(String name, String iconName) onSaved;

  /// Both null for something that cannot be removed.
  final String? deleteLabel;
  final VoidCallback? onDeleted;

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
    final picked = await IconPickerScreen.open(
      context,
      title: widget.pickerTitle,
      confirmLabel: widget.pickerConfirmLabel,
      selected: _icon,
      suggestions: widget.suggestions,
    );
    if (picked != null && mounted) setState(() => _icon = picked);
  }

  void _save() {
    widget.onSaved(_name.text.trim(), _icon);
    Navigator.of(context).pop();
  }

  void _delete() {
    widget.onDeleted!();
    Navigator.of(context).pop();
  }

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
                      semanticLabel: name,
                      size: side,
                      onTap: () => setState(() => _icon = name),
                    ),
                ],
              );
            },
          ),
        ),
      ],
      actions: OverlayDialogActions(
        onCancel: () => Navigator.of(context).pop(),
        onConfirm: _save,
      ),
      destructive: switch (widget.deleteLabel) {
        final label? => OverlayDestructiveAction(label: label, onTap: _delete),
        null => null,
      },
    );
  }
}
