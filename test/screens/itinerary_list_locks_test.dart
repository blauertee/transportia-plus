import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';

import '../support/fake_planner.dart';

String _fixture(String name) =>
    File('test/fixtures/transitous/$name.json').readAsStringSync();

void main() {
  final plan = _fixture('plan_journey_graph');
  final onward = _fixture('plan_journey_graph_onward');
  // Parsed here for the lock; the screen gets its own from the client.
  final results = ItineraryResponse.fromJson(
    jsonDecode(plan) as Map<String, dynamic>,
  ).itineraries;
  final viaIngolstadt = results.firstWhere(
    (it) => it.legs.any((leg) => leg.displayName == 'ICE 1009'),
  );
  final ice1009 = viaIngolstadt.legs.firstWhere(
    (leg) => leg.displayName == 'ICE 1009',
  );

  // Plans the journeys joined at Ingolstadt whole.
  final planner = plannerOf([
    viaIngolstadt,
    ...ItineraryResponse.fromJson(
      jsonDecode(onward) as Map<String, dynamic>,
    ).itineraries,
  ]);

  /// The `fromPlace` of every search the screen sent.
  late List<String> from;

  setUp(() {
    from = [];
    // A search from a stop is the one going on from a locked ride.
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        if (request.url.path.endsWith('refresh-itinerary')) {
          final asked = ItineraryId.fromJson(
            (jsonDecode(request.body) as Map)['id'] as Map<String, dynamic>,
          );
          final planned = await planner(asked, viaIngolstadt);
          return http.Response.bytes(
            utf8.encode(jsonEncode(planned.sourceJson)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (!request.url.path.endsWith('/plan')) {
          return http.Response('{}', 500);
        }
        final place = request.url.queryParameters['fromPlace']!;
        from.add(place);
        final fromStop = !place.contains(',');
        return http.Response.bytes(
          utf8.encode(fromStop ? onward : plan),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  tearDown(() => TransitousClient.instance = TransitousClient());

  /// Lets the planner's answers land. Not pumpAndSettle: a live result
  /// pulses its radio icon for as long as it is on screen.
  Future<void> answer(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// The results of the search, the ways on from [lock] or those to
  /// [catching].
  Future<void> pumpResults(
    WidgetTester tester, {
    RideLock? lock,
    RideLock? catching,
    ResultsView? view,
  }) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final origin = viaIngolstadt.legs.first.from;
    final destination = viaIngolstadt.legs.last.to;
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: ItineraryListScreen(
            params: RoutingParams(
              from: TransitousLocationSuggestion(
                id: 'from',
                name: 'Wildau',
                lat: origin.lat,
                lon: origin.lon,
                type: 'PLACE',
              ),
              to: TransitousLocationSuggestion(
                id: 'to',
                name: 'Destination',
                lat: destination.lat,
                lon: destination.lon,
                type: 'PLACE',
              ),
              time: TimeSelection(
                dateTime: viaIngolstadt.startTime,
                isArriveBy: false,
              ),
            ),
            lockedUpTo: lock,
            catching: catching,
            initialView: view,
          ),
        ),
      ),
    );
    await answer(tester);
  }

  Future<void> pumpLocked(WidgetTester tester, {ResultsView? view}) =>
      pumpResults(tester, lock: RideLock(viaIngolstadt, ice1009), view: view);

  /// The bar of the ride called [name] in the Mesh.
  Finder rideBar(String name) => find.byWidgetPredicate(
    (widget) =>
        widget.runtimeType.toString() == '_RideBar' &&
        ((widget as dynamic).ride as GraphRide).leg.displayName == name,
  );

  /// Backups from ICE 1009, asked for in the Mesh of a search's results.
  Future<void> lockInMesh(WidgetTester tester) async {
    await pumpResults(tester, view: ResultsView.graph);
    // The first tap selects the journey it is on, the second is on the ride.
    for (var i = 0; i < 2; i++) {
      await tester.tap(rideBar('ICE 1009'));
      await answer(tester);
    }
    await tester.tap(find.textContaining('Backup from'));
    // The search starts once the sheet has closed.
    await answer(tester);
    await answer(tester);
  }

  testWidgets('a journey locked in advance shows what goes on from there', (
    tester,
  ) async {
    await pumpLocked(tester);

    expect(find.text('Backups from Ingolstadt Hbf'), findsOne);
    expect(from.where((place) => !place.contains(',')), isNotEmpty);
    // Every result starts with the fixed part.
    expect(rideBar('ICE 1009'), findsOne);
    expect(rideBar('ICE 1507'), findsNothing);
  });

  testWidgets('it is the Mesh alone, even with the list asked for', (
    tester,
  ) async {
    await pumpLocked(tester, view: ResultsView.list);

    expect(find.byType(ResultsViewTabs), findsNothing);
    expect(find.byType(JourneyGraphView), findsOne);

    // Taking the lock off shows other ways, still in the Mesh.
    await tester.tap(find.byIcon(LucideIcons.x));
    await answer(tester);
    expect(rideBar('ICE 1507'), findsOne);
    expect(find.byType(ResultsViewTabs), findsNothing);
  });

  testWidgets('ways to catch a ride are the Mesh alone too', (tester) async {
    await pumpResults(tester, catching: RideLock(viaIngolstadt, ice1009));

    expect(find.byType(ResultsViewTabs), findsNothing);
    expect(find.byType(JourneyGraphView), findsOne);
  });

  testWidgets('a search shows both, and the list has the same lock', (
    tester,
  ) async {
    await lockInMesh(tester);
    expect(find.text('Backups from Ingolstadt Hbf'), findsOne);

    await tester.tap(find.text('List'));
    await answer(tester);

    expect(find.text('Backups from Ingolstadt Hbf.'), findsOne);
    // Every result listed starts with the fixed part, its train named in
    // full or by its number.
    expect(find.textContaining('1009'), findsWidgets);
    expect(find.textContaining('1507'), findsNothing);
  });

  testWidgets('searching from the start drops the lock', (tester) async {
    await lockInMesh(tester);
    await tester.tap(find.text('List'));
    await answer(tester);

    await tester.tap(find.text('Search from Wildau'));
    await answer(tester);

    expect(find.textContaining('Backups from'), findsNothing);
    expect(find.textContaining('1507'), findsWidgets);
  });
}
