import 'package:flutter/widgets.dart';

import '../navigation/routes.dart';
import '../services/favorites_service.dart';
import '../utils/favorite_icons.dart';
import 'name_icon_dialog.dart';

/// Renames [favorite] and changes its icon, or removes it.
Future<void> editFavorite(BuildContext context, FavoritePlace favorite) async {
  switch (await context.open(editFavoriteDialog(favorite))) {
    case null:
      return;
    case NameIconSaved(name: final alias, :final iconName):
      // The alias rather than the name. The searched name stays underneath,
      // so clearing the field restores it instead of leaving the place
      // nameless, and a rider who calls a station "Home" has not forgotten
      // what it is really called.
      await FavoritesService.updateFavorite(
        favorite.copyWith(
          label: alias,
          clearLabel: alias.isEmpty || alias == favorite.name,
          iconName: iconName,
        ),
      );
    case NameIconRemoved():
      // Offered alongside the rename, since a place you no longer keep and
      // a place you renamed are the same thought a moment apart.
      await FavoritesService.removeFavorite(favorite.id);
  }
}

/// The dialog [editFavorite] opens.
NameIconDialog editFavoriteDialog(FavoritePlace favorite) => NameIconDialog(
  title: 'Edit favourite',
  subtitle: favorite.name,
  // The name the rider gave it, over the place's own: saving with the
  // place's name in the field would throw that name away.
  name: favorite.label ?? '',
  namePlaceholder: favorite.name,
  nameHint: 'Leave empty to use the place’s own name.',
  iconName: favorite.iconName,
  suggestions: favoriteIconSuggestions,
  pickerTitle: 'Favourite icon',
  deleteLabel: 'Remove favourite',
);
