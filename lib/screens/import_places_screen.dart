import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../navigation/routes.dart';
import '../providers/theme_provider.dart';
import '../services/favorites_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text.dart';
import '../utils/favorite_icons.dart';
import '../widgets/app_page_scaffold.dart';
import '../widgets/buttons/primary_button.dart';
import '../widgets/settings_tile.dart';

/// The pins found in a map file, each to keep or leave out, before any of
/// them becomes a saved place. Answers with the places to add.
///
/// Pins that mark the same spot as a place already saved are shown but
/// not offered, so importing the same file twice adds nothing.
class ImportPlacesScreen extends StatefulWidget
    with Screen<List<FavoritePlace>> {
  const ImportPlacesScreen({
    super.key,
    required this.fileName,
    required this.found,
    required this.alreadySavedIds,
  });

  /// The picked file's name, as the rider's file manager showed it.
  final String fileName;

  /// Every pin in the file, as the place it would be saved as.
  final List<FavoritePlace> found;

  /// The ids of the [found] places that match one already saved.
  final Set<String> alreadySavedIds;

  @override
  State<ImportPlacesScreen> createState() => _ImportPlacesScreenState();
}

class _ImportPlacesScreenState extends State<ImportPlacesScreen> {
  late final Set<String> _picked = {
    for (final place in widget.found)
      if (!widget.alreadySavedIds.contains(place.id)) place.id,
  };

  List<FavoritePlace> get _pickedPlaces => [
    for (final place in widget.found)
      if (_picked.contains(place.id)) place,
  ];

  void _toggle(FavoritePlace place) => setState(() {
    if (!_picked.remove(place.id)) _picked.add(place.id);
  });

  String get _summary {
    final pins = widget.found.length == 1
        ? '1 pin'
        : '${widget.found.length} pins';
    final saved = widget.alreadySavedIds.length;
    return saved == 0 ? pins : '$pins · $saved already saved';
  }

  String get _confirmLabel => switch (_picked.length) {
    0 => 'Pick places to add',
    1 => 'Add 1 place',
    final count => 'Add $count places',
  };

  @override
  Widget build(BuildContext context) {
    context.watch<ThemeProvider>();
    return AppPageScaffold(
      title: 'Import Places',
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Opacity(
          opacity: _picked.isEmpty ? 0.4 : 1,
          child: PrimaryButton(
            onTap: () {
              if (_picked.isEmpty) return;
              widget.answer(context, _pickedPlaces);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(
                _confirmLabel,
                textAlign: TextAlign.center,
                style: AppText.bodyStrong.copyWith(color: AppColors.solidWhite),
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.fileName, style: AppText.heading),
                const SizedBox(height: 2),
                Text(_summary, style: AppText.subtitle),
              ],
            ),
          ),
          for (final place in widget.found)
            _PinRow(
              place: place,
              isPicked: _picked.contains(place.id),
              isAlreadySaved: widget.alreadySavedIds.contains(place.id),
              onPressed: () => _toggle(place),
            ),
        ],
      ),
    );
  }
}

/// One pin of the file: what it would be saved as, and whether it will be.
class _PinRow extends StatelessWidget {
  const _PinRow({
    required this.place,
    required this.isPicked,
    required this.isAlreadySaved,
    required this.onPressed,
  });

  final FavoritePlace place;
  final bool isPicked;
  final bool isAlreadySaved;
  final VoidCallback onPressed;

  String? get _detail {
    if (isAlreadySaved) return 'Already saved';
    if (place.hasAlias) return place.name;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final tile = SettingsTile(
      icon: iconForFavorite(place.iconName),
      title: place.displayName,
      subtitle: _detail,
      trailingIcon: null,
      trailing: isAlreadySaved
          ? null
          : Icon(
              isPicked ? LucideIcons.circleCheck : LucideIcons.circle,
              size: 22,
              color: isPicked ? accent : AppColors.black.withValues(alpha: 0.2),
            ),
      onPressed: onPressed,
    );
    // Kept once is enough: a place already saved is shown, not offered.
    // Dimmed rather than without a tap, which would change its padding.
    if (isAlreadySaved) {
      return IgnorePointer(child: Opacity(opacity: 0.45, child: tile));
    }
    return Semantics(selected: isPicked, child: tile);
  }
}
