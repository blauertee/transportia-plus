import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/map_screen.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/utils/favorite_icons.dart';
import 'package:transportia/utils/favorite_pins.dart';
import 'package:transportia/widgets/map/stop_selection_modal.dart';

const String _favouritesSource = 'map-favorites-source';
const String _favouritesLayer = 'map-favorites-layer';
const String _stopsLayer = 'map-stops-layer';

/// How far from a feature a tap still hits it, in degrees. Not nothing:
/// [LatLng] wraps its longitude, which moves the last digits.
const double _tapReach = 1e-6;

typedef _Layer = ({String id, String source, bool interactive});

/// A map that draws nothing but keeps its layers, sources and images, and
/// hands out taps as the native side of maplibre_gl does.
class _FakeMap extends MapLibrePlatform {
  /// Bottom first.
  final List<_Layer> layers = [];
  final Map<String, Map<String, dynamic>> sources = {};
  final Set<String> images = {};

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
        if ((lat - at.latitude).abs() > _tapReach ||
            (lon - at.longitude).abs() > _tapReach) {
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

final Map<String, dynamic> _stop =
    (jsonDecode(
              File(
                'test/fixtures/transitous/map_stops.json',
              ).readAsStringSync(),
            )
            as List)
        .first;
final LatLng _stopAt = LatLng(_stop['lat'], _stop['lon']);

final FavoritePlace _favourite = FavoritePlace(
  id: 'fav_stop',
  name: _stop['name'],
  type: 'STOP',
  stopId: _stop['stopId'],
  lat: _stopAt.latitude,
  lon: _stopAt.longitude,
  iconName: 'lucide:house',
  addedAt: DateTime.utc(2026, 1, 1),
);

/// Real time as well as the test's: the marker images are drawn by the
/// engine, which the fake clock does not wait for.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ThemeProvider> _pumpMap(WidgetTester tester, _FakeMap map) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // The test font's letters are twice as wide as real ones, and would
  // overflow the stop card.
  tester.platformDispatcher.textScaleFactorTestValue = 0.5;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final createInstance = MapLibrePlatform.createInstance;
  MapLibrePlatform.createInstance = () => map;
  addTearDown(() => MapLibrePlatform.createInstance = createInstance);

  final theme = ThemeProvider();
  addTearDown(theme.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>.value(
      value: theme,
      child: WidgetsApp(
        color: const Color(0xFF000000),
        localizationsDelegates: const [
          DefaultWidgetsLocalizations.delegate,
          DefaultCupertinoLocalizations.delegate,
        ],
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          // Deferred, so the screen does not ask for the location on its own.
          pageBuilder: (_, _, _) => const MapScreen(deferInit: true),
        ),
      ),
    ),
  );
  await _settle(tester);
  map.onMapStyleLoadedPlatform(null);
  await _settle(tester);
  return theme;
}

String _drawnIcon(_FakeMap map) =>
    map.featuresOf(_favouritesSource).single['properties']['icon'] as String;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (request) async => request.url.path.endsWith('map/stops')
            ? http.Response(
                jsonEncode([_stop]),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              )
            : throw http.ClientException('off'),
      ),
    );
    await FavoritesService.saveFavorite(_favourite);
  });
  tearDown(() {
    TransitousClient.instance = TransitousClient();
    FavoritesService.favoritesListenable.value = const [];
  });

  testWidgets('a favourite station still opens its stop card when tapped', (
    tester,
  ) async {
    final map = _FakeMap();
    await _pumpMap(tester, map);
    final ids = [for (final layer in map.layers) layer.id];
    expect(
      ids.indexOf(_favouritesLayer),
      greaterThan(ids.indexOf(_stopsLayer)),
      reason: 'the pin lies over the stop',
    );
    expect(map.featuresOf(_favouritesSource), hasLength(1));
    expect(find.byType(StopSelectionModal), findsNothing);

    // The search starts raised, and stops take no taps until a tap on the
    // bare map puts it down.
    map.tap(const LatLng(52.52, 13.41));
    await _settle(tester);
    map.tap(_stopAt);
    await _settle(tester);

    expect(find.byType(StopSelectionModal), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new accent colour redraws the pins without a new style', (
    tester,
  ) async {
    const accent = Color(0xFF8E24AA);
    final map = _FakeMap();
    final theme = await _pumpMap(tester, map);
    final icon = iconForFavorite(_favourite.iconName);
    expect(_drawnIcon(map), favoritePinImageId(icon, theme.accentColor));

    await theme.setAccentColor(accent);
    await _settle(tester);

    expect(_drawnIcon(map), favoritePinImageId(icon, accent));
    expect(map.images, contains(_drawnIcon(map)));
    await tester.pumpWidget(const SizedBox());
  });
}
