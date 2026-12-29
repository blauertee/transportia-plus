import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/results_view.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/last_updated_footer.dart';
import 'package:transportia/widgets/journey/itinerary_head.dart';
import 'package:transportia/widgets/journey/line/place_row.dart';
import 'package:transportia/widgets/journey/line/ride_row.dart';
import 'package:transportia/widgets/save_trip_button.dart';
import 'package:transportia/widgets/save_trip_flow.dart';

import '../support/fake_planner.dart';
import '../support/joined_trip_fixture.dart';
import '../support/journey_fixtures.dart';

/// Tomorrow: the save flow reads the real clock, and the trips here are
/// upcoming whenever the test runs.
final _day = () {
  final t = DateTime.now().toUtc().add(const Duration(days: 1));
  return DateTime.utc(t.year, t.month, t.day);
}();

final _onward = toMuenchen(_day);

const _backupLink = 'Backup from here: other ways on from this change';
const _meshButton = 'View the whole trip in the Mesh';

/// The search Leipzig Hbf → München Hbf.
ItineraryListScreen _search(ResultsView view) {
  TransitousLocationSuggestion stop(FixturePlace place) =>
      TransitousLocationSuggestion(
        id: place.stopId!,
        stopId: place.stopId,
        name: place.name,
        lat: place.lat,
        lon: place.lon,
        type: 'STOP',
      );
  return ItineraryListScreen(
    params: RoutingParams(
      from: stop(leipzig),
      to: stop(muenchen),
      time: TimeSelection(dateTime: _onward.first.startTime, isArriveBy: false),
    ),
    initialView: view,
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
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

/// [screen] opened over a home screen as the start of [task].
Future<void> _open<R extends Object>(
  WidgetTester tester,
  Screen<R> screen, {
  TripTask? task,
}) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: const CupertinoApp(home: Text('home')),
      ),
    ),
  );
  unawaited(
    tester.element(find.text('home')).start(task ?? PlanTrip(), screen),
  );
  await _settle(tester);
}

/// Focuses the [column]th journey in the Mesh.
Future<void> _select(WidgetTester tester, int column) async {
  tester
      .widget<JourneyGraphView>(find.byType(JourneyGraphView))
      .onSelect(column);
  await tester.pump();
}

/// Saves the journey focused in the Mesh, answering with [choice].
Future<void> _save(WidgetTester tester, Pattern choice) async {
  await tester.tap(find.byType(SaveTripButton));
  await _settle(tester);
  // Last: the dialog's title may say the same.
  await tester.tap(find.textContaining(choice).last);
  await _settle(tester);
  await _letToastExpire(tester);
}

Future<void> _tapOpen(WidgetTester tester) async {
  await tester.tap(find.textContaining('Open · '));
  await _settle(tester);
}

ItineraryDetailScreen _detail(WidgetTester tester) => tester
    .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen).last);

final Finder _tabs = find.bySemanticsLabel(
  RegExp(r'^Plan [ABC], .* to \d\d:\d\d'),
);

TripGroup _savedTrip() =>
    TripGroup.fromTrips(SavedTripsService.savedTripsListenable.value).single;

/// How far under what stays on top the row of the ride [tripId] starts.
double _rideTop(WidgetTester tester, String tripId) {
  final row = find.byWidgetPredicate(
    (w) => w is RideRow && w.line.steps[w.step].ride?.tripId == tripId,
  );
  return tester.getTopLeft(row).dy -
      tester.getBottomLeft(find.byType(ItineraryPinned).last).dy;
}

/// The same for the station it leaves from.
double _boardingTop(WidgetTester tester, String tripId) {
  final row = find.byWidgetPredicate(
    (w) =>
        w is PlaceRow &&
        w.line.steps.elementAtOrNull(w.step + 1)?.ride?.tripId == tripId,
  );
  return tester.getTopLeft(row).dy -
      tester.getBottomLeft(find.byType(ItineraryPinned).last).dy;
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = plannerClient([
      toLeipzig(_day),
      ..._onward,
    ], _onward);
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  /// The trip to Leipzig with its three ways on, as plans A to C.
  Future<TripGroup> savePlans() async {
    final plans = await joinedPlans(_day);
    await SavedTripsService.saveTrip(plans.first);
    for (final plan in plans.skip(1)) {
      await SavedTripsService.saveTrip(plan, into: plans.first.id);
    }
    return _savedTrip();
  }

  testWidgets('three ways on saved into a trip in the Mesh each open the '
      'whole plan they are now part of', (tester) async {
    await SavedTripsService.saveTrip(savedJourney(toLeipzig(_day)));
    await _open(tester, _search(ResultsView.graph));
    await _save(tester, 'Add to your trip to');
    await _select(tester, 1);
    await _save(tester, 'Start with Plan A');
    await _select(tester, 2);
    await _save(tester, 'Start with Plan A');

    final trip = _savedTrip();
    expect(trip.plans.map((p) => p.letter), ['A', 'B', 'C']);
    expect(
      tester
          .widget<JourneyGraphView>(find.byType(JourneyGraphView))
          .planLetters,
      {0: 'A', 1: 'B', 2: 'C'},
    );

    for (final (column, plan) in trip.plans.indexed) {
      await _select(tester, column);
      await _tapOpen(tester);
      expect(_detail(tester).savedTrip?.id, plan.id);
      expect(_detail(tester).itinerary.legs.first.fromName, berlin.name);
      expect(_tabs, findsNWidgets(3));

      await tester.tap(find.bySemanticsLabel(_meshButton));
      await _settle(tester);
      expect(
        tester
            .widget<ItineraryListScreen>(find.byType(ItineraryListScreen).last)
            .plans,
        hasLength(3),
      );
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await _settle(tester);
      }
    }
  });

  for (final view in ResultsView.values) {
    testWidgets('opened from the ${view.name}, a part of a plan opens the plan '
        'scrolled to it', (tester) async {
      await savePlans();
      await _open(tester, _search(view));
      if (view == ResultsView.graph) {
        await _select(tester, 2);
        await _tapOpen(tester);
      } else {
        await tester.tap(find.byType(ItineraryCard).last);
        await _settle(tester);
      }

      expect(_detail(tester).savedTrip?.letter, 'C');
      // Right under the station it leaves from.
      expect(_boardingTop(tester, 'ice602'), inInclusiveRange(0, 40));
      // The way there is above, a scroll away.
      expect(_rideTop(tester, 'ice500'), lessThan(0));
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 500));
      await _settle(tester);
      expect(_rideTop(tester, 'ice500'), greaterThanOrEqualTo(0));
    });
  }

  testWidgets('a whole plan opens at the top, from its trip\'s Mesh too', (
    tester,
  ) async {
    final trip = await savePlans();
    await _open(
      tester,
      ItineraryListScreen.plansOf(trip),
      task: AddPlan.to(trip.id),
    );
    await _select(tester, 1);
    await _tapOpen(tester);

    expect(_detail(tester).savedTrip?.letter, 'B');
    expect(_tabs, findsNWidgets(3));
    expect(
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels,
      0,
    );
  });

  testWidgets('a journey not saved opens as it was found', (tester) async {
    await _open(tester, _search(ResultsView.graph));
    await _tapOpen(tester);

    final detail = _detail(tester);
    expect(detail.savedTrip, isNull);
    expect(detail.itinerary.legs.first.fromName, leipzig.name);
    expect(detail.fromName, leipzig.name);
    expect(detail.openAtLeg, isNull);
    expect(_tabs, findsNothing);
  });

  group('a part of a plan opened by itself, as a recent trip or a shared '
      'link is,', () {
    final part = savedJourney(_onward[2]);

    testWidgets('shows that journey, and the trip in its Mesh', (tester) async {
      final trip = await savePlans();
      await _open(
        tester,
        ItineraryDetailScreen(itinerary: part.itinerary, savedTrip: part),
      );
      expect(_rideTop(tester, 'ice602'), greaterThanOrEqualTo(0));
      expect(find.textContaining(berlin.name), findsNothing);
      expect(_tabs, findsNothing);

      await tester.tap(find.bySemanticsLabel(_meshButton));
      await _settle(tester);
      final mesh = find.byType(ItineraryListScreen);
      expect(tester.widget<ItineraryListScreen>(mesh).plans, hasLength(3));
      expect(tester.element(mesh).task<TripTask>()?.savesInto.value, trip.id);
    });

    testWidgets('stays when the bookmark removes that plan', (tester) async {
      await savePlans();
      await _open(tester, ItineraryDetailScreen(itinerary: part.itinerary));

      await tester.tap(find.byType(SaveTripButton));
      await _settle(tester);
      expect(_savedTrip().plans, hasLength(2));
      expect(_detail(tester).itinerary, same(part.itinerary));
      await _letToastExpire(tester);
    });

    testWidgets('finds a backup for the whole plan, saved as another plan of '
        'the trip', (tester) async {
      final trip = await savePlans();
      final plan = trip.plans.last;
      await _open(tester, ItineraryDetailScreen(itinerary: part.itinerary));

      await tester.scrollUntilVisible(
        find.bySemanticsLabel(_backupLink),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.bySemanticsLabel(_backupLink));
      await _settle(tester);

      final results = tester.widget<ItineraryListScreen>(
        find.byType(ItineraryListScreen),
      );
      // Not from Leipzig: a way from there would be a plan lacking the
      // rest.
      expect(results.params.from?.name, berlin.name);
      expect(results.params.to?.name, muenchen.name);
      expect(results.lockedUpTo?.itinerary, same(plan.itinerary));
      expect(results.lockedUpTo?.upTo.tripId, 'ice602');

      final element = tester.element(find.byType(ItineraryListScreen));
      final backup = Itinerary.fromJson({
        ...plan.itinerary.sourceJson!,
        'legs': [
          for (final leg in plan.itinerary.sourceJson!['legs'] as List)
            {
              ...leg as Map<String, dynamic>,
              if (leg['tripId'] == 'ice702') 'tripId': 'ice799',
            },
        ],
      });
      await saveTrip(
        element,
        savedJourney(backup),
        task: element.task<TripTask>(),
      );
      await _settle(tester);
      expect(_savedTrip().id, trip.id);
      expect(_savedTrip().plans.map((p) => p.letter), ['A', 'B', 'C', 'D']);
      await _letToastExpire(tester);
    });
  });

  testWidgets('a backup for a journey joined on to a trip meanwhile does not '
      'save that journey a second time', (tester) async {
    await savePlans();
    final task = AddPlan.asBackupFor(savedJourney(_onward[2]));
    await _open(tester, _search(ResultsView.graph), task: task);

    final other = journey(
      departure: _day.add(const Duration(hours: 20)),
      rides: const [FixtureRide(alexanderplatz, potsdam, tripId: 's7')],
    );
    final saving = saveTrip(
      tester.element(find.byType(ItineraryListScreen)),
      savedJourney(other),
      task: task,
    );
    await _settle(tester);
    await saving;

    final ids = SavedTripsService.savedTripsListenable.value.map((t) => t.id);
    expect(ids, isNot(contains(savedJourney(_onward[2]).id)));
    expect(ids, contains(savedJourney(other).id));
    await _letToastExpire(tester);
  });

  testWidgets('a past trip opened from its Mesh looks as it does opened from '
      'the saved trips', (tester) async {
    final past = savedJourney(toLeipzig(DateTime.utc(2020, 6, 1)));
    await SavedTripsService.saveTrip(past);
    final trip = _savedTrip();

    List<String?> shown() => [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(ItineraryDetailScreen),
          matching: find.byType(Text),
        ),
      ))
        text.data ?? text.textSpan?.toPlainText(),
    ];

    await _open(
      tester,
      ItineraryDetailScreen(
        itinerary: trip.main.itinerary,
        savedTrip: trip.main,
      ),
    );
    final fromSavedTrips = shown();
    expect(fromSavedTrips, contains('This trip has already happened.'));
    expect(fromSavedTrips, contains('Search again'));

    await _open(
      tester,
      ItineraryListScreen.plansOf(trip),
      task: AddPlan.to(trip.id),
    );
    await _tapOpen(tester);
    expect(shown(), fromSavedTrips);
    expect(
      tester
          .widget<LastUpdatedFooter>(find.byType(LastUpdatedFooter))
          .lastUpdated,
      isNull,
    );
  });
}
