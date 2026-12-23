import 'dart:ui';

import 'package:maplibre_gl/maplibre_gl.dart';

import '../../services/favorites_service.dart';
import '../../utils/favorite_pins.dart';
import '../../utils/map_marker_utils.dart';

/// The rider's favourites as pins on a map: the same ones, tapped the same
/// way, on the main map and on the one a place is picked from.
class FavoritePinsLayer {
  FavoritePinsLayer({required this.onFailed});

  static const String sourceId = 'map-favorites-source';
  static const String layerId = 'map-favorites-layer';

  /// Told of a map call that failed. Many fail harmlessly while a style is
  /// still loading; the next [show] tries again.
  final void Function(Object error) onFailed;

  /// The images and the layer of the style now loaded. Replaced rather than
  /// cleared by [reset], so a [show] begun under the last style cannot mark
  /// the new one as having what only the old one got.
  Set<String> _images = {};
  Future<void>? _layer;
  bool _isAdded = false;

  int _latestShow = 0;
  List<FavoritePlace> _shown = const [];

  bool get isAdded => _isAdded;

  /// A new style starts out with none of this.
  void reset() {
    _latestShow++;
    _images = {};
    _layer = null;
    _isAdded = false;
  }

  /// Draws [favourites], ringed in [accent], adding the layer the first
  /// time. [belowLayerId] is asked when that happens, by when the layer it
  /// names may have come.
  Future<void> show(
    MapLibreMapController controller,
    List<FavoritePlace> favourites, {
    required Color accent,
    String? Function()? belowLayerId,
  }) async {
    final show = ++_latestShow;
    try {
      await _addImages(controller, favourites, accent);
      if (show != _latestShow) return;
      final layer = _layer ??= _addLayer(controller, belowLayerId);
      try {
        await layer;
      } catch (_) {
        if (identical(layer, _layer)) _layer = null;
        rethrow;
      }
      // One that had images to build can finish after a newer one that had
      // none.
      if (show != _latestShow) return;
      _isAdded = true;
      await controller.setGeoJsonSource(
        sourceId,
        favoritePinFeatures(favourites, accent),
      );
      if (show == _latestShow) _shown = favourites;
    } catch (e) {
      onFailed(e);
    }
  }

  /// The favourite whose pin was tapped, from what the map reports of the
  /// tap. Null when it was not one of these pins.
  FavoritePlace? tapped({required String layerId, required String featureId}) {
    if (layerId != FavoritePinsLayer.layerId) return null;
    return _shown.where((f) => f.id == featureId).firstOrNull;
  }

  Future<void> _addImages(
    MapLibreMapController controller,
    List<FavoritePlace> favourites,
    Color accent,
  ) async {
    final images = _images;
    for (final icon in favoritePinIcons(favourites)) {
      final id = favoritePinImageId(icon, accent);
      if (images.contains(id)) continue;
      await controller.addImage(id, await buildResultPinImage(accent, icon));
      images.add(id);
    }
  }

  Future<void> _addLayer(
    MapLibreMapController controller,
    String? Function()? belowLayerId,
  ) async {
    final sources = await controller.getSourceIds();
    if (!sources.contains(sourceId)) {
      await controller.addGeoJsonSource(sourceId, const {
        'type': 'FeatureCollection',
        'features': <Object>[],
      }, promoteId: 'id');
    }
    final layers = await controller.getLayerIds();
    if (layers.contains(layerId)) return;
    await controller.addSymbolLayer(
      sourceId,
      layerId,
      const SymbolLayerProperties(
        iconImage: [Expressions.get, 'icon'],
        iconAllowOverlap: true,
        iconIgnorePlacement: true,
        symbolSortKey: [Expressions.get, 'sortKey'],
        // Names only where there is room; the pins always show.
        textField: [Expressions.get, 'name'],
        textFont: ['Noto Sans Bold'],
        textSize: 12,
        textAnchor: 'top',
        textOffset: [0, 1.4],
        textOptional: true,
        textColor: '#000000',
        textHaloColor: '#ffffff',
        textHaloWidth: 1.5,
      ),
      belowLayerId: belowLayerId?.call(),
      // A tap goes to the topmost interactive layer with something under it
      // and nowhere else, so the pin wins over a stop or a shop below.
      enableInteraction: true,
    );
  }
}
