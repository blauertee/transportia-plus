import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';

import '../support/plan_fixtures.dart';

final _departure = DateTime(2026, 12, 27, 9);

/// The Mesh draws journeys with a ride, so a search that finds only a walk
/// leaves it with nothing, while the results are not empty.
void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (!request.url.path.endsWith('/plan')) {
          return http.Response('{}', 500);
        }
        final isLater = request.url.queryParameters['pageCursor'] == 'LATER|1';
        final isFirst = request.url.queryParameters['pageCursor'] == null;
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'direct': [if (isFirst) walkItineraryJson(departure: _departure)],
              'itineraries': [
                if (isLater)
                  planItineraryJson(
                    departure: _departure.add(const Duration(hours: 1)),
                  ),
              ],
              'nextPageCursor': 'LATER|1',
              'previousPageCursor': 'EARLIER|1',
            }),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  /// Not pumpAndSettle: a live result pulses for as long as it is on screen.
  Future<void> answer(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> pumpMesh(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: ItineraryListScreen(
            initialView: ResultsView.graph,
            params: RoutingParams(
              from: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.525, 13.369),
              ),
              to: TransitousLocationSuggestion.fromLatLon(
                const LatLng(52.521, 13.413),
              ),
              time: TimeSelection(dateTime: _departure, isArriveBy: false),
              options: RoutingOptions.defaults,
            ),
          ),
        ),
      ),
    );
    await answer(tester);
    expect(find.text('No routes found.'), findsOne);
  }

  testWidgets('the Mesh outlasts the clock, and leaving the screen', (
    tester,
  ) async {
    await pumpMesh(tester);

    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(tester.takeException(), isNull);
    expect(find.text('No routes found.'), findsOne);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Mesh outlasts going to the list and back', (tester) async {
    await pumpMesh(tester);

    await tester.tap(find.text('List'));
    await answer(tester);
    expect(find.byType(ItineraryCard), findsOne);

    await tester.tap(find.text('Mesh'));
    await answer(tester);
    expect(find.text('No routes found.'), findsOne);
  });

  testWidgets('a page with rides fills the Mesh', (tester) async {
    await pumpMesh(tester);

    await tester.tap(find.text('List'));
    await answer(tester);
    await tester.tap(find.text('Load more'));
    await answer(tester);
    await tester.tap(find.text('Mesh'));
    await answer(tester);

    expect(find.byType(JourneyGraphView), findsOne);
    expect(find.textContaining('Open ·'), findsOne);
  });
}
