import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/navigation/tabs.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';

import '../support/opened.dart';

final _to = TransitousLocationSuggestion(
  id: 'to',
  name: 'Alexanderplatz',
  lat: 52.521,
  lon: 13.413,
  type: 'STOP',
);

// Not null: My Location would ask the device for a fix, and there is no
// location plugin in a test.
final _from = TransitousLocationSuggestion(
  id: 'from',
  name: 'Hauptbahnhof',
  lat: 52.525,
  lon: 13.369,
  type: 'STOP',
);

/// Tabs underneath, a detail page on top: the shape of the app when
/// "Find alternatives" is tapped. What the tabs are asked for ends up in
/// the list, and a search asked for opens its results, as the tab shell
/// does.
Future<List<PlanJourney>> _pumpTabsWithDetail(WidgetTester tester) async {
  final asked = <PlanJourney>[];
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        home: Builder(
          builder: (context) => TabHost(
            onRequest: (request) {
              final plan = request as PlanJourney;
              asked.add(plan);
              if (!plan.search) return;
              context.start(
                plan.task ?? PlanTrip(),
                ItineraryListScreen(params: plan.params),
              );
            },
            child: const Text('tabs'),
          ),
        ),
      ),
    ),
  );
  unawaited(
    tester
        .element(find.text('tabs'))
        .open(const HostScreen(child: Text('detail'))),
  );
  await tester.pumpAndSettle();
  return asked;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    // Whatever the results screen asks for, the planner is not reachable.
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((_) async => http.Response('{}', 500)),
    );
  });

  tearDown(() {
    TransitousClient.instance = TransitousClient();
  });

  testWidgets('hands the routing screen the journey and the options', (
    tester,
  ) async {
    final asked = await _pumpTabsWithDetail(tester);
    final time = TimeSelection(
      dateTime: DateTime(2026, 10, 2, 9, 30),
      isArriveBy: false,
    );

    await tester.runAsync(
      () => ItineraryListScreen.searchOverRouting(
        tester.element(find.text('detail')),
        RoutingParams(from: _from, to: _to, time: time),
      ),
    );
    await tester.pump();

    final request = asked.single.params;
    expect(request.from, _from);
    expect(request.to, _to);
    expect(request.time, time);
    expect(request.options, RoutingOptions.defaults);
  });

  testWidgets('shows the results over the tabs, not over the page before', (
    tester,
  ) async {
    await _pumpTabsWithDetail(tester);
    expect(find.byType(ItineraryListScreen), findsNothing);

    await tester.runAsync(
      () => ItineraryListScreen.searchOverRouting(
        tester.element(find.text('detail')),
        RoutingParams(from: _from, to: _to, time: TimeSelection.now()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(ItineraryListScreen), findsOneWidget);
    expect(find.text('detail'), findsNothing);

    // Back: no detail page in between, so the tabs — and the routing screen
    // with the fields filled in — are what is there.
    final results = tester.element(find.byType(ItineraryListScreen));
    results.goBack();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ItineraryListScreen), findsNothing);
    expect(find.text('tabs'), findsOneWidget);
  });
}
