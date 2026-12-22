import 'package:flutter/widgets.dart';

import '../services/favorites_service.dart';
import 'color_utils.dart';
import 'favorite_icons.dart';

/// The map image a favourite is drawn with: one per icon, so a favourite on
/// the map wears the icon the Favourites list shows it with, and per [accent],
/// so a new accent colour asks for new images.
String favoritePinImageId(IconData icon, Color accent) =>
    'favorite-pin-${colorToHex(accent).replaceAll('#', '')}-${icon.codePoint}';

/// The icons [favourites] are drawn with, each once: the images the map
/// needs before it can draw them.
Set<IconData> favoritePinIcons(List<FavoritePlace> favourites) => {
  for (final favourite in favourites) iconForFavorite(favourite.iconName),
};

/// [favourites] as a GeoJSON feature collection for the favourites layer,
/// ringed in [accent].
///
/// `id` is how a tapped pin is found again: a property too, for the source's
/// `promoteId`, since the web map keeps no feature id that is not a number.
/// `sortKey` is the place's position in the rider's own order, so where two
/// names collide the one they put higher is the one labelled.
Map<String, dynamic> favoritePinFeatures(
  List<FavoritePlace> favourites,
  Color accent,
) => {
  'type': 'FeatureCollection',
  'features': [
    for (var i = 0; i < favourites.length; i++)
      {
        'type': 'Feature',
        'id': favourites[i].id,
        'properties': {
          'id': favourites[i].id,
          'name': favourites[i].displayName,
          'icon': favoritePinImageId(
            iconForFavorite(favourites[i].iconName),
            accent,
          ),
          'sortKey': i,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [favourites[i].lon, favourites[i].lat],
        },
      },
  ],
};
