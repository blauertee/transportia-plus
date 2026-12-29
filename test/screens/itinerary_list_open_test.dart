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
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/navigation/tabs.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/still_works.dart';

import '../support/opened.dart';
import '../support/trip_plans_fixture.dart';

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

  group('the way out of a broken plan, tapped a while after it was drawn,', () {
    final trip = SavedTrip.fromItinerary(itinerary: tripPlanA());
    final group = TripGroup.fromTrips([trip]).single;
    final leaves = trip.departureTime;
    DateTime minutesAfter(int minutes) =>
        leaves.add(Duration(minutes: minutes));

    /// The way out as drawn at the first of [times]; what the tabs were asked
    /// for by a tap at each of the others.
    Future<(String, List<PlanJourney>)> tapAt(
      WidgetTester tester,
      List<DateTime> times,
    ) async {
      final asked = <PlanJourney>[];
      await tester.pumpWidget(
        CupertinoApp(
          home: TabHost(
            onRequest: (request) => asked.add(request as PlanJourney),
            child: const Text('tabs'),
          ),
        ),
      );
      var now = times.first;
      final wayOut = ItineraryListScreen.recoveryFor(
        tester.element(find.text('tabs')),
        group,
        () => now,
      );
      for (final time in times.skip(1)) {
        now = time;
        wayOut.onTap();
        await tester.pumpAndSettle();
      }
      return (wayOut.label, asked);
    }

    testWidgets('searches from the time of each tap', (tester) async {
      final taps = [minutesAfter(7), minutesAfter(12)];
      final (label, asked) = await tapAt(tester, [leaves, ...taps]);

      expect(label, 'Other ways from where you are');
      expect([for (final it in asked) it.params.time.dateTime], taps);
      expect(asked.map((it) => it.search), everyElement(isTrue));
    });

    testWidgets('starts a task for each tap, as one can only be started once', (
      tester,
    ) async {
      final (_, asked) = await tapAt(tester, [
        leaves,
        minutesAfter(1),
        minutesAfter(2),
      ]);

      final [first, second] = [for (final it in asked) it.task! as AddPlan];
      expect(first, isNot(same(second)));
      expect(
        [first.savesInto.value, second.savesInto.value],
        [trip.group, trip.group],
      );
    });

    testWidgets('does what it says, also once the trip has come near', (
      tester,
    ) async {
      final (label, asked) = await tapAt(tester, [
        leaves.subtract(kRecoverFromHereBefore + const Duration(minutes: 1)),
        leaves,
      ]);

      expect(label, 'Search this trip again');
      expect(asked.single.params.from?.name, trip.fromName);
      expect(asked.single.params.time.dateTime, trip.timeSelection.dateTime);
    });
  });
}
