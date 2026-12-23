import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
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
import 'package:transportia/widgets/map/favorite_pins_layer.dart';
import 'package:transportia/widgets/map/place_selection_modal.dart';
import 'package:transportia/widgets/map/stop_selection_modal.dart';

import '../support/fake_map.dart';

const String _stopsLayer = 'map-stops-layer';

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
  label: 'Work',
  type: 'STOP',
  stopId: _stop['stopId'],
  lat: _stopAt.latitude,
  lon: _stopAt.longitude,
  iconName: 'lucide:house',
  addedAt: DateTime.utc(2026, 1, 1),
);

final FavoritePlace _home = FavoritePlace(
  id: 'fav_home',
  name: 'Alexanderplatz 1',
  label: 'Home',
  type: 'ADDRESS',
  lat: 52.5219,
  lon: 13.4132,
  iconName: 'lucide:house',
  addedAt: DateTime.utc(2026, 1, 1),
);

/// A shop as the map style draws it, under and beside the pin of [_home].
final Map<String, dynamic> _shop = {
  'type': 'Feature',
  'id': 5784291411,
  'properties': {'name': 'Corner Shop', 'class': 'shop'},
  'geometry': {
    'type': 'Point',
    'coordinates': [_home.lon, _home.lat],
  },
};

/// A spot with nothing of the app's own on it.
const LatLng _bareMap = LatLng(52.52, 13.41);

/// The search starts raised, and nothing on the map opens until a tap on it
/// puts the search down.
Future<void> _lowerSearch(WidgetTester tester, FakeMap map) async {
  final style = map.styleFeatures;
  map.styleFeatures = const [];
  map.tap(_bareMap);
  await settleFakeMap(tester);
  map.styleFeatures = style;
}

Future<ThemeProvider> _pumpMap(WidgetTester tester, FakeMap map) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // The test font's letters are twice as wide as real ones, and would
  // overflow the stop card.
  tester.platformDispatcher.textScaleFactorTestValue = 0.5;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  useFakeMap(map);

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
  await settleFakeMap(tester);
  map.onMapStyleLoadedPlatform(null);
  await settleFakeMap(tester);
  return theme;
}

String _drawnIcon(FakeMap map) =>
    map.featuresOf(FavoritePinsLayer.sourceId).single['properties']['icon']
        as String;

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

  testWidgets('a favourite station opens its stop card, over the stop below', (
    tester,
  ) async {
    final map = FakeMap();
    await _pumpMap(tester, map);
    final ids = [for (final layer in map.layers) layer.id];
    expect(
      ids.indexOf(FavoritePinsLayer.layerId),
      greaterThan(ids.indexOf(_stopsLayer)),
      reason: 'the pin lies over the stop',
    );
    expect(map.featuresOf(FavoritePinsLayer.sourceId), hasLength(1));
    await _lowerSearch(tester, map);
    expect(find.byType(StopSelectionModal), findsNothing);

    map.tap(_stopAt);
    await settleFakeMap(tester);

    final card = tester.widget<StopSelectionModal>(
      find.byType(StopSelectionModal),
    );
    expect(card.stop.stopId, _favourite.stopId);
    expect(card.stop.name, 'Work', reason: 'the pin was tapped, not the stop');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a favourite opens its card and is taken as the origin, over a '
      'shop the map draws there', (tester) async {
    await FavoritesService.saveFavorite(_home);
    final map = FakeMap()..styleFeatures = [_shop];
    await _pumpMap(tester, map);
    await _lowerSearch(tester, map);

    map.tap(LatLng(_home.lat, _home.lon));
    await settleFakeMap(tester);

    final card = find.byType(PlaceSelectionModal);
    expect(card, findsOne);
    expect(find.descendant(of: card, matching: find.text('Home')), findsOne);
    expect(
      find.descendant(of: card, matching: find.text('Alexanderplatz 1')),
      findsOne,
    );
    expect(find.text('Corner Shop'), findsNothing);

    await tester.tap(find.descendant(of: card, matching: find.text('Origin')));
    await settleFakeMap(tester);
    expect(card, findsNothing);
    expect(find.text('Home'), findsOne, reason: 'in the origin field');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap beside a favourite goes to the map', (tester) async {
    await FavoritesService.saveFavorite(_home);
    final map = FakeMap();
    await _pumpMap(tester, map);
    await _lowerSearch(tester, map);

    map.tap(_bareMap);
    await settleFakeMap(tester);
    expect(find.byType(PlaceSelectionModal), findsNothing);

    map.styleFeatures = [_shop];
    map.tap(_bareMap);
    await settleFakeMap(tester);
    expect(find.text('Corner Shop'), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with the search up, a tap on a favourite only puts it down', (
    tester,
  ) async {
    await FavoritesService.saveFavorite(_home);
    final map = FakeMap();
    await _pumpMap(tester, map);

    map.tap(LatLng(_home.lat, _home.lon));
    await settleFakeMap(tester);
    expect(find.byType(PlaceSelectionModal), findsNothing);

    map.tap(LatLng(_home.lat, _home.lon));
    await settleFakeMap(tester);
    expect(find.byType(PlaceSelectionModal), findsOne);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new accent colour redraws the pins without a new style', (
    tester,
  ) async {
    const accent = Color(0xFF8E24AA);
    final map = FakeMap();
    final theme = await _pumpMap(tester, map);
    final icon = iconForFavorite(_favourite.iconName);
    expect(_drawnIcon(map), favoritePinImageId(icon, theme.accentColor));

    await theme.setAccentColor(accent);
    await settleFakeMap(tester);

    expect(_drawnIcon(map), favoritePinImageId(icon, accent));
    expect(map.images, contains(_drawnIcon(map)));
    await tester.pumpWidget(const SizedBox());
  });
}
