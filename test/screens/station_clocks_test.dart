import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/services/saved_places_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/place_clock.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/saved_trip_card.dart';

import '../support/phone_zone.dart';
import '../support/zone_fixtures.dart';

/// London to Paris by Eurostar, 11:31 to 14:49 by the clocks there, on every
/// screen a journey is on.
void main() {
  usePhoneZoneHere('Europe/Berlin');

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final plan = File(
      'test/fixtures/transitous/plan_london_paris.json',
    ).readAsBytesSync();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (request) async => request.url.path.endsWith('/plan')
            ? http.Response.bytes(
                plan,
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              )
            : http.Response(jsonEncode({}), 500),
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  /// Not pumpAndSettle: the Mesh and live times never rest.
  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(home: home),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  TransitousLocationSuggestion place(String name, String? tz) =>
      TransitousLocationSuggestion(
        id: name,
        stopId: name,
        name: name,
        lat: 51,
        lon: 0,
        type: 'STOP',
        tz: tz,
      );

  Widget results(ResultsView view) => ItineraryListScreen(
    initialView: view,
    params: RoutingParams(
      from: place('London', 'Europe/London'),
      to: place('Paris', 'Europe/Paris'),
      time: TimeSelection(
        dateTime: DateTime.utc(2026, 12, 29, 11),
        isArriveBy: false,
      ),
    ),
  );

  Finder times() => find.byType(JourneyTime);
  Finder at(Finder finder, String text) =>
      find.descendant(of: finder, matching: find.text(text));

  testWidgets('a result says both ends’ own times, one with its zone', (
    tester,
  ) async {
    await pump(tester, results(ResultsView.list));

    expect(at(times(), '11:31'), findsOneWidget);
    expect(at(times(), '14:49'), findsOneWidget);
    // One under each of the three departures, none under an arrival.
    expect(at(times(), 'GMT'), findsNWidgets(3));
    // The hour between the clocks is not an hour on the way.
    expect(find.textContaining('2h 18m'), findsWidgets);
    expect(find.textContaining('3h 18m'), findsNothing);
  });

  testWidgets('the zone under a time leaves the bars where they are', (
    tester,
  ) async {
    await pump(tester, results(ResultsView.list));
    final bars = tester.getRect(find.byType(JourneyBars).first);
    final leaves = tester.getRect(at(times(), '11:31'));
    final arrives = tester.getRect(at(times(), '14:49'));

    expect(leaves.center.dy, moreOrLessEquals(bars.center.dy, epsilon: 1));
    expect(arrives.center.dy, moreOrLessEquals(bars.center.dy, epsilon: 1));
    expect(tester.getRect(at(times(), 'GMT').first).right, lessThan(bars.left));
  });

  testWidgets('in the Mesh too, where the way is as long as it takes', (
    tester,
  ) async {
    await pump(tester, results(ResultsView.graph));

    final mesh = find.byType(JourneyGraphView);
    expect(at(mesh, '11:31'), findsOneWidget);
    expect(at(mesh, '14:49'), findsOneWidget);
    expect(at(mesh, 'GMT'), findsNWidgets(3));
    // On an axis in GMT, the time in Paris says its zone too.
    expect(at(mesh, 'GMT+1'), findsNWidgets(3));
  });

  testWidgets('and in the itinerary, where it is read out as well', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      ItineraryDetailScreen(
        itinerary: londonToParis(),
        now: DateTime.utc(2026, 12, 29, 9),
      ),
    );

    expect(find.text('11:31'), findsWidgets);
    expect(find.text('14:49'), findsWidgets);
    expect(find.text('12:31'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('11:31 GMT')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp(r'14:49 GMT')), findsNothing);
    handle.dispose();
  });

  testWidgets('a saved trip too, and after the phone has changed zone', (
    tester,
  ) async {
    final stored = SavedTrip.fromItinerary(itinerary: londonToParis()).toJson();
    Widget card() => SingleChildScrollView(
      child: SavedTripCard(
        group: TripGroup.fromTrips([SavedTrip.fromJson(stored)]).single,
        now: DateTime.utc(2026, 12, 29, 9),
        onTap: () {},
      ),
    );

    await pump(tester, card());
    expect(at(times(), 'GMT'), findsOneWidget);
    expect(find.textContaining('Today, Tue 29 Dec'), findsOneWidget);

    debugPhoneZone = 'Europe/London';
    await pump(tester, Center(child: card()));
    expect(at(times(), '11:31'), findsOneWidget);
    expect(at(times(), '14:49'), findsOneWidget);
    expect(at(times(), 'GMT'), findsNothing);
    expect(at(times(), 'GMT+1'), findsOneWidget);
  });

  testWidgets('a place kept without a zone has it once a journey says so', (
    tester,
  ) async {
    // Literal, as a released build wrote them.
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({
          'saved_places_search': jsonEncode([
            {
              'name': 'London',
              'type': 'STOP',
              'lat': 51.0,
              'lon': 0.0,
              'importance': 15,
              'stopId': 'London',
            },
          ]),
          'favorite_places': jsonEncode([
            {
              'id': 'fav_1',
              'name': 'Paris',
              'type': 'STOP',
              'stopId': 'Paris',
              'lat': 48.0,
              'lon': 2.0,
              'addedAt': '2026-01-01T00:00:00.000Z',
            },
          ]),
        });
    await FavoritesService.getFavorites();
    await pump(
      tester,
      ItineraryListScreen(
        initialView: ResultsView.list,
        params: RoutingParams(
          from: place('London', null),
          to: FavoritesService.favoritesListenable.value.single.toSuggestion(),
          time: TimeSelection.now(),
        ),
      ),
    );

    final recents = await SavedPlacesService.loadPlaces(
      bucket: SavedPlacesBucket.search,
    );
    expect(recents.single.tz, 'Europe/London');
    expect(
      FavoritesService.favoritesListenable.value.single.tz,
      'Europe/Paris',
    );
  });

  testWidgets('no zone anywhere where all is in the phone’s', (tester) async {
    debugPhoneZone = 'Europe/London';
    final json =
        jsonDecode(
              File(
                'test/fixtures/transitous/plan_trip_plans.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final journey = Itinerary.fromJson(
      (json['itineraries'] as List).first as Map<String, dynamic>,
    );
    Widget detail() => ItineraryDetailScreen(
      key: UniqueKey(),
      itinerary: journey,
      now: DateTime.utc(2026, 12, 5, 6),
    );
    await pump(tester, detail());
    expect(find.text('GMT+1'), findsWidgets);

    debugPhoneZone = 'Europe/Berlin';
    await pump(tester, detail());
    expect(find.textContaining('GMT'), findsNothing);
  });
}
