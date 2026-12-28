import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/widgets/route_field_box.dart';
import 'package:transportia/widgets/route_bottom_card.dart';
import 'package:transportia/screens/search_card_screen.dart';
import 'package:oktoast/oktoast.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/navigation/tabs.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/models/route_field_kind.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/screens/location_search_screen.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/utils/trip_match.dart' show TripEnd;
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/journey_graph.dart' show kChangeMargin;
import 'package:transportia/utils/time_utils.dart';

import '../support/journey_fixtures.dart';
import '../support/opened.dart';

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

/// Opens [trip]'s detail over tabs that, as the routing screen does, open
/// the empty field's search the moment they are asked for a journey. What
/// they are asked for ends up in the list.
Future<List<PlanJourney>> _open(
  WidgetTester tester,
  SavedTrip trip, {
  Duration sinceNine = const Duration(hours: -1),
}) async {
  tester.view.physicalSize = const Size(400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final asked = <PlanJourney>[];
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: Builder(
            builder: (context) => TabHost(
              onRequest: (request) {
                asked.add(request as PlanJourney);
                context.open(const HostScreen(child: Text('Where to?')));
              },
              child: const Text('tabs'),
            ),
          ),
        ),
      ),
    ),
  );
  unawaited(
    tester
        .element(find.text('tabs'))
        .open(
          ItineraryDetailScreen(
            itinerary: trip.itinerary,
            savedTrip: trip,
            now: _nine.add(sinceNine),
          ),
        ),
  );
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
  return asked;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => throw http.ClientException('offline'),
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('a trip from a few metres off the platform offers both, '
      'as steps on the line before its start and after its end', (
    tester,
  ) async {
    // Searched from the station's own coordinates: the planner walks the
    // few metres to the platform first.
    final trip = savedJourney(
      journey(
        departure: _nine,
        rides: const [FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1')],
        start: hauptbahnhof.north(12, 'Berlin Hauptbahnhof'),
      ),
    );
    await _open(tester, trip);

    final earlier = tester.getRect(find.bySemanticsLabel(_earlier));
    final further = tester.getRect(find.bySemanticsLabel(_further));
    final start = tester.getRect(find.text('Berlin Hauptbahnhof').first);
    final end = tester.getRect(find.text('Alexanderplatz').last);
    expect(earlier.bottom, lessThanOrEqualTo(start.top));
    expect(further.top, greaterThan(end.bottom));
    // In time for the walk the trip starts with; on after a change's
    // worth of time off its last ride.
    final legs = trip.itinerary.legs;
    expect(
      find.text('Arrive by ${formatTime(legs.first.startTime, tz: null)}'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Leave after ${formatTime(legs.last.endTime.add(kChangeMargin), tz: null)}',
      ),
      findsOneWidget,
    );
  });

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

  testWidgets('getting here is offered only while there is time to', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);

    await _open(tester, trip, sinceNine: const Duration(minutes: -11));
    expect(find.bySemanticsLabel(_earlier), findsOneWidget);

    // Ten minutes before it leaves is too late to find a way there.
    await _open(tester, trip, sinceNine: const Duration(minutes: -10));
    expect(find.bySemanticsLabel(_earlier), findsNothing);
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

  testWidgets('Plan to get further asks where to, then shows the ways on '
      'from where the trip ends in the Mesh, the trip locked', (tester) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    final asked = await _open(tester, trip);

    await tester.tap(find.bySemanticsLabel(_further));
    await _settle(tester);
    expect(find.text('Destination'), findsOneWidget);
    await _pick(tester, _ostkreuz);

    final results = _results(tester);
    final params = results.params;
    expect(params.from?.name, trip.toName);
    expect(params.to?.name, 'Ostkreuz');
    expect(params.time.isArriveBy, isFalse);
    // It ends on a ride: a change's worth of time to make the next.
    expect(params.time.dateTime, trip.arrivalTime.add(kChangeMargin));
    // The rider's defaults, not the routing screen's last search.
    expect(params.options, RoutingOptions.defaults);
    expect(results.fixedEnd, RouteFieldKind.from);
    expect(results.initialView, ResultsView.graph);
    expect(results.lockedUpTo?.itinerary, same(trip.itinerary));
    expect(results.lockedUpTo?.upTo, trip.itinerary.legs.last);
    expect(results.catching, isNull);
    final task = _task(tester);
    expect(task.journey.id, trip.id);
    expect(task.end, TripEnd.destination);
    // Nothing is handed to the routing tab.
    expect(asked, isEmpty);
  });

  testWidgets('Plan to get here asks from where, then shows the ways to '
      'catch its first ride in the Mesh', (tester) async {
    final trip = _trip();
    await _open(tester, trip);

    await tester.tap(find.bySemanticsLabel(_earlier));
    await _settle(tester);
    expect(find.text('Origin'), findsOneWidget);
    await _pick(tester, _ostkreuz);

    final results = _results(tester);
    expect(results.params.from?.name, 'Ostkreuz');
    expect(results.params.to?.name, trip.fromName);
    expect(results.params.time.isArriveBy, isTrue);
    expect(
      results.params.time.dateTime,
      trip.departureTime.subtract(kChangeMargin),
    );
    expect(results.fixedEnd, RouteFieldKind.to);
    expect(results.initialView, ResultsView.graph);
    expect(results.catching?.itinerary, same(trip.itinerary));
    expect(results.catching?.upTo, trip.itinerary.legs.first);
    expect(results.lockedUpTo, isNull);
    // Not saved yet: a save from there keeps the two as one trip.
    expect(_task(tester).journey.id, trip.id);
    expect(_task(tester).end, TripEnd.start);
  });

  testWidgets('back goes one screen at a time, to the itinerary', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    await _open(tester, trip);
    await tester.tap(find.bySemanticsLabel(_further));
    await _settle(tester);
    await _pick(tester, _ostkreuz);
    expect(find.byType(ItineraryListScreen), findsOneWidget);

    await _back(tester);
    expect(find.byType(ItineraryListScreen), findsNothing);
    expect(find.text('Destination'), findsOneWidget);

    await _back(tester);
    expect(find.byType(LocationSearchScreen), findsNothing);
    expect(find.bySemanticsLabel(_further), findsOneWidget);
  });

  testWidgets('saved from there, the itinerary shows the trip as it now is', (
    tester,
  ) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    await _open(tester, trip);
    await tester.tap(find.bySemanticsLabel(_further));
    await _settle(tester);
    await _pick(tester, _ostkreuz);

    final joined = savedJourney(
      journey(
        departure: _nine,
        rides: const [
          FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
          FixtureRide(alexanderplatz, ostkreuz, tripId: 's2'),
        ],
      ),
    );
    await SavedTripsService.replacePlans({trip.id: joined});
    final stored = (await SavedTripsService.getSavedTrips()).single;
    _task(
      tester,
    ).finish(tester.element(find.byType(ItineraryListScreen)), stored);
    await _settle(tester);

    expect(find.byType(ItineraryListScreen), findsNothing);
    final shown = tester.widget<ItineraryDetailScreen>(
      find.byType(ItineraryDetailScreen),
    );
    expect(shown.savedTrip?.id, joined.id);
  });

  testWidgets('the line above the results changes the search, keeping the '
      'trip\'s end', (tester) async {
    final trip = _trip();
    await SavedTripsService.saveTrip(trip);
    await _open(tester, trip);
    await tester.tap(find.bySemanticsLabel(_further));
    await _settle(tester);
    await _pick(tester, _ostkreuz);
    final task = _task(tester);
    expect(find.textContaining('your default options'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(RegExp('Change the search')));
    await _settle(tester);
    expect(find.byType(SearchCardScreen), findsOneWidget);

    // The trip's own end stays.
    tester.widget<RouteFieldBox>(find.byType(RouteFieldBox)).onSwapRequested();
    tester.widget<BottomCard>(find.byType(BottomCard)).onFromPressed();
    await _settle(tester);
    expect(find.byType(LocationSearchScreen), findsNothing);

    final later = trip.arrivalTime.add(const Duration(hours: 1));
    tester
        .widget<BottomCard>(find.byType(BottomCard))
        .onSearch(TimeSelection(dateTime: later, isArriveBy: false));
    await _settle(tester);

    expect(find.byType(SearchCardScreen), findsNothing);
    final results = _results(tester);
    expect(results.params.time.dateTime, later);
    expect(results.params.from?.name, trip.toName);
    expect(results.params.to?.name, 'Ostkreuz');
    expect(results.fixedEnd, RouteFieldKind.from);
    expect(results.lockedUpTo?.itinerary, same(trip.itinerary));
    expect(_task(tester), same(task));

    // In the old results' place: back is the destination search still.
    await _back(tester);
    expect(find.text('Destination'), findsOneWidget);
    await _letToastExpire(tester);
  });

  group('a trip of several plans', () {
    /// [trip] and another plan of it, ending at [end].
    Future<SavedTrip> withPlanTo(SavedTrip trip, FixturePlace end) async {
      final other = savedJourney(
        journey(
          departure: _nine.add(const Duration(minutes: 20)),
          rides: [FixtureRide(hauptbahnhof, end, tripId: 's9')],
        ),
      );
      await SavedTripsService.saveTrip(trip);
      await SavedTripsService.saveTrip(other, into: trip.group);
      return (await SavedTripsService.getSavedTrips()).first;
    }

    testWidgets('ending at one station, every plan goes on, unasked', (
      tester,
    ) async {
      final plan = await withPlanTo(_trip(), alexanderplatz);
      await _open(tester, plan);

      await tester.tap(find.bySemanticsLabel(_further));
      await _settle(tester);

      expect(find.text('Which plans go further?'), findsNothing);
      expect(find.text('Destination'), findsOneWidget);
      await _pick(tester, _ostkreuz);
      expect(_task(tester).everyPlan, isTrue);
    });

    testWidgets('ending at different stations, it asks once, on pressing', (
      tester,
    ) async {
      final plan = await withPlanTo(_trip(), zoo);
      await _open(tester, plan);

      await tester.tap(find.bySemanticsLabel(_further));
      await _settle(tester);
      expect(find.text('Which plans go further?'), findsOneWidget);
      await tester.tap(find.text('Only Plan A'));
      await _settle(tester);

      expect(find.text('Destination'), findsOneWidget);
      await _pick(tester, _ostkreuz);
      expect(_task(tester).everyPlan, isFalse);
      expect(_task(tester).journey.id, plan.id);
    });

    testWidgets('cancelled, nothing opens', (tester) async {
      final plan = await withPlanTo(_trip(), zoo);
      await _open(tester, plan);

      await tester.tap(find.bySemanticsLabel(_further));
      await _settle(tester);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);

      expect(find.byType(LocationSearchScreen), findsNothing);
      expect(find.bySemanticsLabel(_further), findsOneWidget);
    });
  });
}

final _ostkreuz = TransitousLocationSuggestion(
  id: ostkreuz.stopId!,
  name: ostkreuz.name,
  lat: ostkreuz.lat,
  lon: ostkreuz.lon,
  type: 'STOP',
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The toast is registered with oktoast for a day; run the clock past it.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(days: 2));
  await tester.pump();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _settle(tester);
}

/// Has the place search on top answer with [place].
Future<void> _pick(
  WidgetTester tester,
  TransitousLocationSuggestion place,
) async {
  tester
      .widget<LocationSearchBody>(find.byType(LocationSearchBody).last)
      .onPicked(place);
  await _settle(tester);
}

ItineraryListScreen _results(WidgetTester tester) =>
    tester.widget<ItineraryListScreen>(find.byType(ItineraryListScreen));

ExtendTrip _task(WidgetTester tester) =>
    tester.element(find.byType(ItineraryListScreen)).task<ExtendTrip>()!;
