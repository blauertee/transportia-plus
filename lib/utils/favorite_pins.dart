import 'package:flutter/widgets.dart';

import '../services/favorites_service.dart';
import 'favorite_icons.dart';

/// The map image a favourite is drawn with: one per icon, so a favourite on
/// the map wears the icon the Favourites list shows it with.
String favoritePinImageId(IconData icon) => 'favorite-pin-${icon.codePoint}';

/// The icons [favourites] are drawn with, each once: the images the map
/// needs before it can draw them.
Set<IconData> favoritePinIcons(List<FavoritePlace> favourites) => {
  for (final favourite in favourites) iconForFavorite(favourite.iconName),
};

/// [favourites] as a GeoJSON feature collection for the main map's
/// favourites layer.
///
/// `sortKey` is the place's position in the rider's own order, so where two
/// names collide the one they put higher is the one labelled.
Map<String, dynamic> favoritePinFeatures(List<FavoritePlace> favourites) => {
  'type': 'FeatureCollection',
  'features': [
    for (var i = 0; i < favourites.length; i++)
      {
        'type': 'Feature',
        'id': favourites[i].id,
        'properties': {
          'name': favourites[i].displayName,
          'icon': favoritePinImageId(iconForFavorite(favourites[i].iconName)),
          'sortKey': i,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [favourites[i].lon, favourites[i].lat],
        },
      },
  ],
};
