import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// How far from a feature a tap still hits it, in degrees. Not nothing:
/// [LatLng] wraps its longitude, which moves the last digits.
const double _kTapReach = 1e-6;

typedef FakeLayer = ({String id, String source, bool interactive});

/// A map that draws nothing but keeps its layers, sources and images, and
/// hands out taps as the native side of maplibre_gl does.
class FakeMap extends MapLibrePlatform {
  /// Bottom first.
  final List<FakeLayer> layers = [];
  final Map<String, Map<String, dynamic>> sources = {};
  final Set<String> images = {};

  /// What the style itself draws at a spot, as `queryRenderedFeatures`
  /// answers: a shop, wherever it is asked.
  List<dynamic> styleFeatures = const [];

  List<Map<String, dynamic>> featuresOf(String source) =>
      ((sources[source]?['features'] as List?) ?? const [])
          .cast<Map<String, dynamic>>();

  /// The topmost interactive layer with something at [at] gets the tap, and
  /// the map only gets it when there is none (`onMapClick` in
  /// MapLibreMapController.java).
  void tap(LatLng at) {
    final tap = <String, dynamic>{
      'point': const Point<double>(200, 200),
      'latLng': at,
    };
    for (final layer in layers.reversed.where((l) => l.interactive)) {
      for (final feature in featuresOf(layer.source)) {
        final [lon, lat] = feature['geometry']['coordinates'] as List;
        if ((lat - at.latitude).abs() > _kTapReach ||
            (lon - at.longitude).abs() > _kTapReach) {
          continue;
        }
        onFeatureTappedPlatform({
          ...tap,
          'id': feature['id'],
          'layerId': layer.id,
        });
        return;
      }
    }
    onMapClickPlatform(tap);
  }

  @override
  Widget buildView(
    Map<String, dynamic> creationParams,
    OnPlatformViewCreatedCallback onPlatformViewCreated,
    Set<Factory<OneSequenceGestureRecognizer>>? gestureRecognizers,
  ) => _FakeMapView(onCreated: () => onPlatformViewCreated(0));

  @override
  Future<void> initPlatform(int id) async {}

  @override
  Future<LatLngBounds> getVisibleRegion() async => LatLngBounds(
    southwest: const LatLng(52.51, 13.39),
    northeast: const LatLng(52.53, 13.42),
  );

  @override
  Future<List> getSourceIds() async => sources.keys.toList();

  @override
  Future<List> getLayerIds() async => [for (final layer in layers) layer.id];

  @override
  Future<void> addImage(
    String name,
    Uint8List bytes, [
    bool sdf = false,
  ]) async => images.add(name);

  @override
  Future<void> addGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson, {
    String? promoteId,
  }) async => sources[sourceId] = geojson;

  @override
  Future<void> setGeoJsonSource(
    String sourceId,
    Map<String, dynamic> geojson,
  ) async => sources[sourceId] = geojson;

  @override
  Future<void> addSymbolLayer(
    String sourceId,
    String layerId,
    Map<String, dynamic> properties, {
    String? belowLayerId,
    String? sourceLayer,
    double? minzoom,
    double? maxzoom,
    dynamic filter,
    required bool enableInteraction,
  }) async {
    final below = layers.indexWhere((layer) => layer.id == belowLayerId);
    layers.insert(below < 0 ? layers.length : below, (
      id: layerId,
      source: sourceId,
      interactive: enableInteraction,
    ));
  }

  @override
  Future<List> queryRenderedFeatures(
    Point<double> point,
    List<String> layerIds,
    List<Object>? filter,
  ) async => styleFeatures;

  /// Everything else the screen asks of a map is answered with nothing.
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<Null>.value();
}

class _FakeMapView extends StatefulWidget {
  const _FakeMapView({required this.onCreated});

  final VoidCallback onCreated;

  @override
  State<_FakeMapView> createState() => _FakeMapViewState();
}

class _FakeMapViewState extends State<_FakeMapView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onCreated());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// Puts [map] in place of the native one for the rest of the test.
void useFakeMap(FakeMap map) {
  final createInstance = MapLibrePlatform.createInstance;
  MapLibrePlatform.createInstance = () => map;
  addTearDown(() => MapLibrePlatform.createInstance = createInstance);
}

/// Real time as well as the test's: the marker images are drawn by the
/// engine, which the fake clock does not wait for.
Future<void> settleFakeMap(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}
