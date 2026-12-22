import 'package:maplibre_gl/maplibre_gl.dart';

import '../services/transitous_geocode_service.dart';
import 'place_details.dart';

/// A named place the map draws from its own tiles — a shop, a school, a
/// café — as opposed to the stops the app draws over it.
class MapPoi {
  const MapPoi({
    required this.ref,
    required this.name,
    required this.position,
    this.kind,
    this.level,
  });

  /// The style layers that draw them, the same in every map style; a tap on
  /// the map asks these what is under the finger.
  static const List<String> styleLayerIds = ['poi_r1', 'poi_r7', 'poi_r20'];

  final OsmRef ref;

  /// As the map labels it.
  final String name;

  final LatLng position;

  /// OSM's word for what it is, `clothing_store`, or null when the tile
  /// does not say.
  final String? kind;

  /// The floor it is on, as mapped: `0`, `-1`, `2`.
  final String? level;

  /// One feature as `queryRenderedFeatures` hands it over.
  ///
  /// Null unless it is a named point with an OpenStreetMap id: those are
  /// the only ones the style labels, and the only ones that can be looked
  /// up or planned to.
  static MapPoi? fromFeature(Object? feature) {
    if (feature is! Map) return null;
    final ref = OsmRef.fromTileId(feature['id']);
    if (ref == null) return null;
    final properties = feature['properties'];
    if (properties is! Map) return null;
    final name = _text(properties['name_en']) ?? _text(properties['name']);
    if (name == null) return null;
    final position = _point(feature['geometry']);
    if (position == null) return null;
    return MapPoi(
      ref: ref,
      name: name,
      position: position,
      kind: _text(properties['subclass']) ?? _text(properties['class']),
      level: _text(properties['level']),
    );
  }

  /// The place as a route's origin or destination.
  ///
  /// Its id is its own: the geocoder may list the same place under another
  /// element, a museum's outline for the museum. That a tap on it and a
  /// search for it are one recent is up to `SavedPlace.isPickOf`.
  TransitousLocationSuggestion toSuggestion() => TransitousLocationSuggestion(
    id: 'poi-${ref.lookupId}',
    name: name,
    lat: position.latitude,
    lon: position.longitude,
    type: 'PLACE',
  );

  static String? _text(Object? value) {
    if (value is num) return value.toString();
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static LatLng? _point(Object? geometry) {
    if (geometry is! Map || geometry['type'] != 'Point') return null;
    final coordinates = geometry['coordinates'];
    if (coordinates is! List || coordinates.length < 2) return null;
    final [lon, lat, ...] = coordinates;
    if (lon is! num || lat is! num) return null;
    return LatLng(lat.toDouble(), lon.toDouble());
  }
}
