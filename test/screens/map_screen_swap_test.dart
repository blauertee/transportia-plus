import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/my_location.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/navigation/tabs.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/screens/location_search_screen.dart';
import 'package:transportia/screens/map_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/widgets/route_field_box.dart';

/// Literal, as a released build will have written it.
const String _searchMapEnabled = 'search_map_enabled';

final _alex = TransitousLocationSuggestion(
  id: 'alex',
  name: 'Alexanderplatz',
  lat: 52.521,
  lon: 13.413,
  type: 'STOP',
);

final _hbf = TransitousLocationSuggestion(
  id: 'hbf',
  name: 'Berlin Hauptbahnhof',
  lat: 52.525,
  lon: 13.369,
  type: 'STOP',
);

/// The two fields, origin first.
List<String> _fields(WidgetTester tester) {
  final box = tester.widget<RouteFieldBox>(find.byType(RouteFieldBox));
  return [box.fromController.text, box.toController.text];
}

Future<void> _swap(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Swap origin and destination'));
  await tester.pump();
}

/// The routing tab, holding the journey it was last asked for.
class _RoutingTab extends StatefulWidget {
  const _RoutingTab(this.plan);

  final PlanJourney plan;

  @override
  State<_RoutingTab> createState() => _RoutingTabState();
}

class _RoutingTabState extends State<_RoutingTab> {
  late PlanJourney _plan = widget.plan;

  @override
  Widget build(BuildContext context) => TabHost(
    onRequest: (request) => setState(() => _plan = request as PlanJourney),
    // Deferred, so the screen does not ask for the location on its own.
    child: MapScreen(deferInit: true, plan: _plan),
  );
}

Future<void> _pumpWith(WidgetTester tester, PlanJourney plan) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // The map is a platform view and draws nothing here; the card is the point.
  SharedPreferencesAsyncPlatform.instance =
      InMemorySharedPreferencesAsync.withData({_searchMapEnabled: false});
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
          pageBuilder: (_, _, _) => _RoutingTab(plan),
        ),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => TransitousClient.instance = TransitousClient(
      httpClient: MockClient((_) async => throw http.ClientException('off')),
    ),
  );
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('My Location swaps like any other place', (tester) async {
    await _pumpWith(
      tester,
      PlanJourney(
        RoutingParams(
          from: myLocationSuggestion,
          to: _alex,
          time: TimeSelection.now(),
        ),
      ),
    );
    expect(_fields(tester), [myLocationName, 'Alexanderplatz']);

    await _swap(tester);
    expect(_fields(tester), ['Alexanderplatz', myLocationName]);

    await _swap(tester);
    expect(_fields(tester), [myLocationName, 'Alexanderplatz']);
  });

  testWidgets('swapping is a plain exchange, asked nothing', (tester) async {
    await _pumpWith(
      tester,
      PlanJourney(
        RoutingParams(
          from: myLocationSuggestion,
          to: _alex,
          time: TimeSelection.now(),
        ),
      ),
    );

    // Swap is a plain exchange, so swapping twice is where it started, and
    // nothing in between asked what the fields held.
    await _swap(tester);
    await _swap(tester);
    await _swap(tester);
    expect(_fields(tester), ['Alexanderplatz', myLocationName]);
    expect(find.textContaining('Supply at least'), findsNothing);
  });

  testWidgets('a trip made longer from inside results stays its task', (
    tester,
  ) async {
    PlanJourney plan({TripTask? task}) => PlanJourney(
      RoutingParams(
        from: _alex,
        to: _hbf,
        time: TimeSelection(
          dateTime: DateTime(2030, 6, 1, 9),
          isArriveBy: false,
        ),
      ),
      task: task,
    );
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    Future<void> search() async {
      await tester.tap(find.text('Search'));
      await settle();
    }

    BuildContext results() => tester.element(find.byType(ResultsViewTabs));

    await _pumpWith(tester, plan());
    await search();
    expect(results().task<TripTask>(), isA<PlanTrip>());

    // As a broken plan's way out does, while the results it was opened from are
    // still closing.
    final trip = AddPlan.to('trip');
    results().goToTab(plan(task: trip));
    await settle();
    await search();
    expect(results().task<TripTask>(), same(trip));

    // One search's worth: the next one is a usual one again.
    results().goBack();
    await settle();
    await search();
    expect(results().task<TripTask>(), isA<PlanTrip>());
  });

  group('an origin picked with no destination yet', () {
    Finder field() => find.byType(CupertinoTextField);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await settle(tester);
    }

    /// Has the place search on top answer with [place].
    Future<void> pick(
      WidgetTester tester,
      TransitousLocationSuggestion place,
    ) async {
      tester
          .widget<LocationSearchBody>(find.byType(LocationSearchBody).last)
          .onPicked(place);
      await settle(tester);
    }

    Future<void> openOrigin(WidgetTester tester) async {
      // Both fields empty: asked for the destination right away, declined.
      await _pumpWith(
        tester,
        PlanJourney(
          RoutingParams(from: null, to: null, time: TimeSelection.now()),
        ),
      );
      await settle(tester);
      expect(find.text('Destination'), findsOneWidget);
      await back(tester);
      tester.widget<RouteFieldBox>(find.byType(RouteFieldBox)).onFromPressed();
      await settle(tester);
      expect(find.text('Origin'), findsOneWidget);
    }

    testWidgets('asks for the destination on top of it', (tester) async {
      await openOrigin(tester);
      await pick(tester, _alex);
      expect(find.text('Destination'), findsOneWidget);

      await pick(tester, _hbf);
      expect(find.byType(LocationSearchScreen), findsNothing);
      expect(_fields(tester), ['Alexanderplatz', 'Berlin Hauptbahnhof']);
    });

    testWidgets('keeps the origin when going back past both', (tester) async {
      await openOrigin(tester);
      await tester.enterText(field(), 'Alexander');
      await pick(tester, _alex);

      await back(tester);
      expect(find.text('Origin'), findsOneWidget, reason: 'one step back');
      expect(find.text('Alexander'), findsOneWidget, reason: 'still typed');

      await back(tester);
      expect(find.byType(LocationSearchScreen), findsNothing);
      expect(_fields(tester), ['Alexanderplatz', '']);
    });

    testWidgets('another origin can be picked after going back', (
      tester,
    ) async {
      await openOrigin(tester);
      await pick(tester, _alex);
      await back(tester);
      await pick(tester, _hbf);
      await pick(tester, _alex);
      expect(_fields(tester), ['Berlin Hauptbahnhof', 'Alexanderplatz']);
    });
  });
}
