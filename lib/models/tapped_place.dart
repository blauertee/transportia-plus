import 'package:flutter/widgets.dart';

import '../services/favorites_service.dart';
import '../services/transitous_geocode_service.dart';
import '../utils/favorite_icons.dart';
import '../utils/place_caption.dart';
import '../utils/place_icons.dart';
import 'map_poi.dart';
import 'place_details.dart';

/// A place tapped on the main map, as its card shows it and a route takes it.
class TappedPlace {
  /// One the map labels itself: a shop, a school, a café.
  TappedPlace.poi(MapPoi poi)
    : identity = poi.ref,
      ref = poi.ref,
      icon = placeIcon('PLACE'),
      title = poi.name,
      caption = null,
      chip = categoryLabel(poi.kind),
      suggestion = poi.toSuggestion();

  /// One the rider keeps, under their own name and icon for it.
  TappedPlace.favourite(FavoritePlace favourite)
    : identity = favourite.id,
      ref = null,
      icon = iconForFavorite(favourite.iconName),
      title = favourite.displayName,
      caption = favourite.hasAlias ? favourite.name : null,
      chip = 'Favourite',
      suggestion = favourite.toSuggestion();

  /// Tells one tapped place from the next.
  final Object identity;

  /// What to look it up by, or null when that is not known.
  final OsmRef? ref;

  final IconData icon;
  final String title;
  final String? caption;

  /// What kind of place it is.
  final String? chip;

  /// The place as a route's origin or destination.
  final TransitousLocationSuggestion suggestion;
}
