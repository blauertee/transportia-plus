import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/services/plan_request.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/journey_graph.dart' show kChangeMargin;

import '../support/journey_fixtures.dart';

const _earlier = 'Plan to get here: add where this trip starts from';
const _further = 'Plan to get further: add where this trip goes on to';

final _nine = DateTime.utc(2030, 6, 1, 9);

/// Hauptbahnhof → Alexanderplatz, station to station.
SavedTrip _trip() => savedJourney(
  journey(
    departure: _nine,
    rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
  ),
);

Future<void> _open(
  WidgetTester tester,
  SavedTrip trip, {
  Duration sinceNine = const Duration(hours: -1),
}) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        home: ItineraryDetailScreen(
          itinerary: trip.itinerary,
          savedTrip: trip,
          now: _nine.add(sinceNine),
        ),
      ),
    ),
  );
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The detail over a home that, as the routing screen does, opens the empty
/// field's search the moment it is asked for a journey.
Future<void> _openOverRouting(WidgetTester tester, SavedTrip trip) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final navigator = GlobalKey<NavigatorState>();
  void answer() {
    if (PlanRequests.take() == null) return;
    navigator.currentState!.push(
      CupertinoPageRoute<void>(builder: (_) => const Text('Where to?')),
    );
  }

  PlanRequests.pending.addListener(answer);
  addTearDown(() => PlanRequests.pending.removeListener(answer));
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(navigatorKey: navigator, home: const SizedBox()),
    ),
  );
  navigator.currentState!.push(
    CupertinoPageRoute<void>(
      builder: (_) => ItineraryDetailScreen(
        itinerary: trip.itinerary,
        savedTrip: trip,
        now: _nine.subtract(const Duration(hours: 1)),
      ),
    ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    PlanRequests.pending.value = null;
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => throw http.ClientException('offline'),
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('a trip from and to places of their own offers neither', (
    tester,
  ) async {
    // Going on from a place that is no station needs two walks in a row,
    // which MOTIS refuses until Transitous updates
    // (awaiting-transitous-update).
    final trip = savedJourney(
      journey(
        departure: _nine,
        rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
        start: hauptbahnhof.north(600, 'Office'),
        end: alexanderplatz.north(600, 'Café'),
      ),
    );
    await SavedTripsService.saveTrip(trip);
    await _open(tester, trip);

    expect(find.bySemanticsLabel(_earlier), findsNothing);
    expect(find.bySemanticsLabel(_further), findsNothing);
  });

  testWidgets('the start and the end each offer to make the trip longer', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    await _open(tester, trip);

    expect(find.bySemanticsLabel(_earlier), findsOneWidget);
    expect(find.bySemanticsLabel(_further), findsOneWidget);
  });

  testWidgets('under way, only going further is left; once in, neither', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);

    await _open(tester, trip, sinceNine: const Duration(minutes: 1));
    expect(find.bySemanticsLabel(_earlier), findsNothing);
    expect(find.bySemanticsLabel(_further), findsOneWidget);

    await _open(tester, trip, sinceNine: const Duration(hours: 3));
    expect(find.bySemanticsLabel(_earlier), findsNothing);
    expect(find.bySemanticsLabel(_further), findsNothing);
  });

  testWidgets('Plan to get further asks where to, from where the trip ends', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    await _open(tester, trip);

    await tester.tap(find.bySemanticsLabel(_further));
    await tester.pump();

    final request = PlanRequests.pending.value!;
    expect(request.from?.name, trip.toName);
    expect(request.to, isNull);
    expect(request.time.isArriveBy, isFalse);
    // It ends on a ride: a change's worth of time to make the next.
    expect(request.time.dateTime, trip.arrivalTime.add(kChangeMargin));
    expect(request.saveTarget?.extending?.id, trip.id);
  });

  testWidgets('Plan to get here asks from where, to arrive before it leaves', (
    tester,
  ) async {
    final trip = _trip();
    await _open(tester, trip);

    await tester.tap(find.bySemanticsLabel(_earlier));
    await tester.pump();

    final request = PlanRequests.pending.value!;
    expect(request.from, isNull);
    expect(request.to?.name, trip.fromName);
    expect(request.time.isArriveBy, isTrue);
    expect(request.time.dateTime, trip.departureTime.subtract(kChangeMargin));
    // Not saved yet: a save from the search keeps the two as one trip.
    expect(request.saveTarget?.extending?.id, trip.id);
  });

  testWidgets('the search the routing screen opens for it stays open', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    await _openOverRouting(tester, trip);
    expect(find.byType(ItineraryDetailScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(_further));
    await tester.pumpAndSettle();

    expect(find.byType(ItineraryDetailScreen), findsNothing);
    expect(find.text('Where to?'), findsOneWidget);
  });
}
