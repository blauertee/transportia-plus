import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/saved_place.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/location_search_screen.dart';
import 'package:transportia/screens/map_screen.dart';
import 'package:transportia/services/saved_places_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/widgets/route_field_box.dart';

/// Literal, as a released build will have written it.
const String _searchMapEnabled = 'search_map_enabled';

SavedPlace _recent(String name, {required double lat, required double lon}) =>
    SavedPlace(
      name: name,
      type: 'STOP',
      lat: lat,
      lon: lon,
      stopId: 'de-DELFI_$name',
      importance: SavedPlacesService.initialImportance,
    );

Future<List<SavedPlace>> _stored() =>
    SavedPlacesService.loadPlaces(bucket: SavedPlacesBucket.search);

int _importanceOf(List<SavedPlace> places, String name) =>
    places.firstWhere((p) => p.name == name).importance;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpMap(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((_) async => throw http.ClientException('off')),
    );
    // The map is a platform view and draws nothing here; the card is the
    // point.
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({_searchMapEnabled: false});
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('a place picked in the search is recorded once, over the '
      'recents as they are now', (tester) async {
    await SavedPlacesService.savePlaces(
      bucket: SavedPlacesBucket.search,
      places: [_recent('Alexanderplatz', lat: 52.521, lon: 13.413)],
    );
    await _pumpMap(tester);
    expect(find.byType(LocationSearchScreen), findsNothing);

    // Picked somewhere else since this screen opened, as the search a trip
    // is made longer from does.
    await SavedPlacesService.recordSelection(
      bucket: SavedPlacesBucket.search,
      suggestion: TransitousLocationSuggestion(
        id: 'hbf',
        name: 'Berlin Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
        type: 'STOP',
      ),
    );
    final before = await _stored();

    tester.widget<RouteFieldBox>(find.byType(RouteFieldBox)).onFromPressed();
    await _settle(tester);
    await tester.tap(find.text('Alexanderplatz'));
    await _settle(tester);

    // The destination is asked for next, on top of the filled origin.
    expect(find.text('Destination'), findsOneWidget);
    final box = tester.widget<RouteFieldBox>(
      find.byType(RouteFieldBox, skipOffstage: false),
    );
    expect(box.fromController.text, 'Alexanderplatz');
    final after = await _stored();
    expect(after.map((p) => p.name), [
      'Alexanderplatz',
      'Berlin Hauptbahnhof',
    ], reason: 'the newer recent is kept');
    expect(
      _importanceOf(after, 'Alexanderplatz'),
      _importanceOf(before, 'Alexanderplatz') +
          SavedPlacesService.importanceStep,
      reason: 'one pick, one step up',
    );
    expect(
      _importanceOf(after, 'Berlin Hauptbahnhof'),
      _importanceOf(before, 'Berlin Hauptbahnhof') - 1,
      reason: 'and the others one step down, once',
    );
  });
}
