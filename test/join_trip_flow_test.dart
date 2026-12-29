import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/utils/trip_match.dart' show TripEnd;
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/plan_letter_tag.dart';
import 'package:transportia/widgets/save_trip_button.dart';

import 'support/fake_planner.dart';
import 'support/journey_fixtures.dart';
import 'support/opened.dart';

/// A day ahead, on the hour: the trips here are upcoming whenever the test
/// runs, and the save flow reads the real clock.
final _nine = () {
  final t = DateTime.now().toUtc().add(const Duration(days: 1));
  return DateTime.utc(t.year, t.month, t.day, 9);
}();

/// Somewhere near Alexanderplatz, but not the station: the trips here stop
/// there, so joining them asks the planner nothing.
/// A café by the station: close enough that a journey on from it goes from
/// the station.
final _cafe = alexanderplatz.north(100, 'Café');

/// Hauptbahnhof → the café, by [tripId] at [at].
SavedTrip _toCafe({Duration after = Duration.zero, String tripId = 's1'}) =>
    savedJourney(
      journey(
        departure: _nine.add(after),
        rides: [FixtureRide(hauptbahnhof, alexanderplatz, tripId: tripId)],
        end: _cafe,
      ),
    );

/// The café → Potsdam, [after] nine.
Itinerary _onToPotsdam(Duration after) => journey(
  departure: _nine.add(after),
  rides: const [
    FixtureRide(
      alexanderplatz,
      potsdam,
      tripId: 's7',
      length: Duration(minutes: 30),
    ),
  ],
  start: _cafe,
);

/// What came of the task [_pump] last started.
late Future<SavedTrip?> _finished;

/// [child] on a screen that is part of [task], as a search's results are.
Future<void> _pump(WidgetTester tester, Widget child, {TripTask? task}) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: const CupertinoApp(home: SizedBox.expand()),
      ),
    ),
  );
  _finished = tester
      .element(find.byType(SizedBox).first)
      .start(task ?? PlanTrip(), HostScreen(child: Center(child: child)));
  await tester.pumpAndSettle();
}

/// The toast is registered with oktoast for a day; run the clock past it.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(days: 2));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
    // Joined at a change, a journey is the planner's for the whole.
    TransitousClient.instance = plannerClient();
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('a journey on from where a trip ends asks, then goes on with '
      'it', (tester) async {
    final trip = _toCafe();
    await SavedTripsService.saveTrip(trip);
    final on = _onToPotsdam(const Duration(hours: 1));

    await _pump(tester, SaveTripButton(itinerary: on));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    expect(find.text('Extend trip to Potsdam Hauptbahnhof?'), findsOneWidget);
    // One plan: nothing to pick between plans.
    expect(find.textContaining('plans'), findsNothing);
    expect(find.textContaining('Only Plan'), findsNothing);
    await tester.tap(find.textContaining('Add to your trip to'));
    await tester.pumpAndSettle();

    expect(
      find.text('Your trip now goes on to Potsdam Hauptbahnhof'),
      findsOneWidget,
    );
    final stored = await SavedTripsService.getSavedTrips();
    expect(stored, hasLength(1));
    expect(stored.single.group, trip.group);
    expect(stored.single.fromName, trip.fromName);
    expect(stored.single.toName, 'Potsdam Hauptbahnhof');
    // Saved as a part of the trip, so it shows as saved.
    expect(find.byIcon(LucideIcons.bookmarkCheck), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final undone = await SavedTripsService.getSavedTrips();
    expect(undone.single.id, trip.id);
    await _letToastExpire(tester);
  });

  testWidgets('a journey on from a trip of one plan can be a trip of its '
      'own', (tester) async {
    final trip = _toCafe();
    await SavedTripsService.saveTrip(trip);
    final on = _onToPotsdam(const Duration(hours: 1));

    await _pump(tester, SaveTripButton(itinerary: on));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A new trip'));
    await tester.pumpAndSettle();

    final stored = await SavedTripsService.getSavedTrips();
    expect(stored, hasLength(2));
    expect(stored.map((t) => t.group).toSet(), hasLength(2));
    await _letToastExpire(tester);
  });

  testWidgets('unsaving a journey joined on removes what it is part of', (
    tester,
  ) async {
    await SavedTripsService.saveTrip(_toCafe());
    final on = _onToPotsdam(const Duration(hours: 1));
    await _pump(tester, SaveTripButton(itinerary: on));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Add to your trip to'));
    await tester.pumpAndSettle();
    await _letToastExpire(tester);

    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();

    expect(await SavedTripsService.getSavedTrips(), isEmpty);
    // The whole trip went, not just this stretch, and the toast says so.
    expect(
      find.text('Whole trip to Potsdam Hauptbahnhof removed'),
      findsOneWidget,
    );
    expect(find.text('Undo'), findsOneWidget);
    await _letToastExpire(tester);
  });

  group('a trip with plans', () {
    Future<(SavedTrip, SavedTrip)> savePlans() async {
      final a = _toCafe();
      final b = _toCafe(after: const Duration(minutes: 30), tripId: 's2');
      await SavedTripsService.saveTrip(a);
      await SavedTripsService.saveTrip(b, into: a.group);
      return (a, b);
    }

    testWidgets('asks: every plan, or one of those it fits', (tester) async {
      await savePlans();
      // 10:15: after both plans get in, at 09:25 and 09:55.
      final on = _onToPotsdam(const Duration(hours: 1, minutes: 15));

      await _pump(tester, SaveTripButton(itinerary: on));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(
        find.text('Extend plans to Potsdam Hauptbahnhof?'),
        findsOneWidget,
      );
      expect(find.text('Both plans'), findsOneWidget);
      // It fits both, so neither has to find a way of its own.
      expect(
        find.text('Each goes on with this journey, shown side by side'),
        findsOneWidget,
      );
      expect(find.text('Only Plan A'), findsOneWidget);
      expect(find.text('Only Plan B'), findsOneWidget);
      expect(find.text('A new trip'), findsOneWidget);
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();
    });

    testWidgets('one plan picked goes on; the others stay as they were', (
      tester,
    ) async {
      final (a, b) = await savePlans();
      final on = _onToPotsdam(const Duration(hours: 1, minutes: 15));

      await _pump(tester, SaveTripButton(itinerary: on));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Only Plan B'));
      await tester.pumpAndSettle();

      expect(
        find.text('Plan B now goes on to Potsdam Hauptbahnhof'),
        findsOneWidget,
      );
      final stored = TripGroup.fromTrips(
        await SavedTripsService.getSavedTrips(),
      ).single;
      expect(stored.plans.map((p) => p.letter), ['A', 'B']);
      expect(stored.plans.first.id, a.id);
      expect(stored.plans.last.id, isNot(b.id));
      expect(stored.plans.last.toName, 'Potsdam Hauptbahnhof');
      await _letToastExpire(tester);
    });

    testWidgets('a plan it fits only is not asked about', (tester) async {
      final (a, b) = await savePlans();
      // 09:40: after Plan A gets in, while Plan B is still under way.
      final on = _onToPotsdam(const Duration(minutes: 40));

      await _pump(tester, SaveTripButton(itinerary: on));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(find.text('Only Plan A'), findsOneWidget);
      expect(find.text('Only Plan B'), findsNothing);
      // Why B isn't offered, and what "both" does for it.
      expect(
        find.textContaining(
          'Plan B gets in at ${formatTime(b.arrivalTime, tz: null)}, '
          'after this leaves.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Plan B finds its own way on, shown side by side'),
        findsOneWidget,
      );
      await tester.tap(find.text('A new trip'));
      await tester.pumpAndSettle();

      final stored = await SavedTripsService.getSavedTrips();
      expect(stored, hasLength(3));
      expect(stored.where((t) => t.group == a.group), hasLength(2));
      await _letToastExpire(tester);
    });
  });

  group('leaving a change while the trip is under way', () {
    Future<SavedTrip> saveTrip() async {
      final trip = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's1'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      await SavedTripsService.saveTrip(trip);
      return trip;
    }

    final on = journey(
      departure: _nine.add(const Duration(minutes: 25)),
      rides: const [FixtureRide(alexanderplatz, potsdam, tripId: 's7')],
    );

    testWidgets('asks, then becomes another plan', (tester) async {
      await saveTrip();
      await _pump(tester, SaveTripButton(itinerary: on));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      // It goes somewhere else, so it is asked, not assumed.
      expect(find.text('Add as Plan B?'), findsOneWidget);
      expect(find.textContaining('5m to change'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Start with Plan A'));
        // The joined journey is asked of the planner, which isn't there.
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      final stored = TripGroup.fromTrips(
        await SavedTripsService.getSavedTrips(),
      ).single;
      expect(stored.plans.map((p) => p.letter), ['A', 'B']);
      expect(stored.plans.last.toName, potsdam.name);
      expect(
        find.text('Added as Plan B, with Plan A up to Alexanderplatz'),
        findsOneWidget,
      );
      await _letToastExpire(tester);
    });

    testWidgets('or takes the place of the trip, planned whole, with Undo', (
      tester,
    ) async {
      final trip = await saveTrip();
      final opened = <SavedTrip>[];
      await _pump(tester, SaveTripButton(itinerary: on, onJoined: opened.add));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Replace trip'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      final stored = (await SavedTripsService.getSavedTrips()).single;
      expect(stored.group, trip.group);
      expect(stored.letter, isNull);
      expect(stored.fromName, trip.fromName);
      expect(stored.toName, potsdam.name);
      // The planner's id, which its share link needs.
      expect(stored.itinerary.id, isNotNull);
      expect(opened.single.id, stored.id);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect((await SavedTripsService.getSavedTrips()).single.id, trip.id);
      await _letToastExpire(tester);
    });

    testWidgets('a trip with plans, or several trips, offer no replacing', (
      tester,
    ) async {
      final trip = await saveTrip();
      final other = savedJourney(
        journey(
          departure: _nine,
          rides: const [
            FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's9'),
            FixtureRide(alexanderplatz, ostkreuz, tripId: 'u5'),
          ],
        ),
      );
      await SavedTripsService.saveTrip(other, into: trip.group);
      await _pump(tester, SaveTripButton(itinerary: on));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      expect(find.text('Add as Plan C?'), findsOneWidget);
      expect(find.text('Replace trip'), findsNothing);
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();

      // The same two as trips of their own: it goes with either.
      await SavedTripsService.moveTrip(other.id);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      expect(find.text('Add as Plan B?'), findsOneWidget);
      expect(find.text('Replace trip'), findsNothing);
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();
    });

    testWidgets('in the Mesh, its column gets the plan\'s letter at once', (
      tester,
    ) async {
      await saveTrip();
      await _pump(tester, ItineraryListScreen.journey(savedJourney(on)));
      final letter = find.descendant(
        of: find.byType(JourneyGraphView),
        matching: find.byType(PlanLetterTag),
      );
      expect(letter, findsNothing);

      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.text('Start with Plan A'));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();

      expect(tester.widget<PlanLetterTag>(letter).letter, 'B');
      await _letToastExpire(tester);
    });

    testWidgets('or is a trip of its own', (tester) async {
      final trip = await saveTrip();
      await _pump(tester, SaveTripButton(itinerary: on));
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A new trip'));
      await tester.pumpAndSettle();

      final stored = await SavedTripsService.getSavedTrips();
      expect(stored, hasLength(2));
      expect(stored.where((t) => t.group == trip.group), hasLength(1));
      await _letToastExpire(tester);
    });
  });

  group('a journey only to a change of the trip', () {
    /// Ostkreuz → Alexanderplatz → Potsdam, on at 09:26 unless [leaves] later.
    SavedTrip plan(String first, String second, {int leaves = 0}) =>
        savedJourney(
          journey(
            departure: _nine.add(Duration(minutes: leaves)),
            rides: [
              FixtureRide(ostkreuz, alexanderplatz, tripId: first),
              FixtureRide(alexanderplatz, potsdam, tripId: second),
            ],
          ),
        );
    Itinerary bus({int leaves = 2, String tripId = 'bus'}) => journey(
      departure: _nine.add(Duration(minutes: leaves)),
      rides: [FixtureRide(ostkreuz, alexanderplatz, tripId: tripId)],
    );
    final only = find.text('Only to Alexanderplatz');

    Future<SavedTrip> saveTrip([List<SavedTrip> others = const []]) async {
      final trip = plan('s1', 're1');
      await SavedTripsService.saveTrip(trip);
      for (final other in others) {
        await SavedTripsService.saveTrip(other, into: trip.id);
      }
      return trip;
    }

    Future<void> tapSave(
      WidgetTester tester,
      Itinerary picked,
      TripTask task,
    ) async {
      await _pump(tester, SaveTripButton(itinerary: picked), task: task);
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String answer) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(answer));
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pumpAndSettle();
    }

    TripGroup trip() => TripGroup.fromTrips(
      SavedTripsService.savedTripsListenable.value,
    ).single;

    List<String?> ridesOf(SavedTrip plan) => [
      for (final leg in plan.itinerary.legs)
        if (leg.isRide) leg.tripId,
    ];

    testWidgets('found from the trip, asks, and goes on with Plan A to where '
        'the trip goes', (tester) async {
      final a = await saveTrip();
      await tapSave(tester, bus(), AddPlan.to(a.group));

      expect(find.text('Add as Plan B?'), findsOneWidget);
      expect(only, findsOneWidget);
      // The rider is finding a plan for this very trip.
      expect(find.text('A new trip'), findsNothing);
      expect(find.text('Replace trip'), findsNothing);
      await pick(tester, 'Go on with Plan A');

      expect(ridesOf(trip().plans.last), ['bus', 're1']);
      expect(trip().plans.last.toName, potsdam.name);
      // What sharing it needs.
      expect(trip().plans.last.itinerary.id, isNotNull);
      expect(ridesOf(trip().main), ['s1', 're1']);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(trip().plans.single.id, a.id);
      await _letToastExpire(tester);
    });

    testWidgets('or ends there, and the next one is asked about again', (
      tester,
    ) async {
      final a = await saveTrip();
      await tapSave(tester, bus(), AddPlan.to(a.group));
      await pick(tester, 'Only to Alexanderplatz');
      expect(ridesOf(trip().plans.last), ['bus']);
      await _letToastExpire(tester);

      // Plan B ending there makes that no place the trip goes to.
      for (final task in [AddPlan.to(a.group), PlanTrip()]) {
        await tapSave(tester, bus(leaves: 3, tripId: 'tram'), task);
        expect(find.text('Add as Plan C?'), findsOneWidget);
        expect(find.text('Go on with Plan A'), findsOneWidget);
        await tester.tap(find.text('Cancel, save nothing'));
        await tester.pumpAndSettle();
        expect(trip().plans, hasLength(2));
      }
    });

    testWidgets('names each train the trip has from there', (tester) async {
      final a = await saveTrip([
        plan('s2', 're1'),
        plan('s3', 're7', leaves: 30),
      ]);
      await tapSave(tester, bus(), AddPlan.to(a.group));

      expect(find.text('Go on with Plan A'), findsOneWidget);
      expect(find.text('Go on with Plan B'), findsNothing);
      expect(find.textContaining('RE7'), findsOneWidget);
      await pick(tester, 'Go on with Plan C');

      expect(ridesOf(trip().plans.last), ['bus', 're7']);
      await _letToastExpire(tester);
    });

    testWidgets('there before the trip leaves, is asked about in a search of '
        'its own too', (tester) async {
      await saveTrip();
      await tapSave(tester, bus(leaves: -40), PlanTrip());

      expect(find.text('A new trip'), findsOneWidget);
      await pick(tester, 'Go on with Plan A');

      expect(ridesOf(trip().plans.last), ['bus', 're1']);
      await _letToastExpire(tester);
    });

    testWidgets('a whole way found from the trip is asked nothing', (
      tester,
    ) async {
      final a = await saveTrip();
      final whole = plan('s5', 're7', leaves: 5);
      await tapSave(tester, whole.itinerary, AddPlan.to(a.group));

      expect(find.text('Add as Plan B?'), findsNothing);
      expect(ridesOf(trip().plans.last), ['s5', 're7']);
      await _letToastExpire(tester);
    });

    testWidgets('a way from a change found from the trip can start with '
        'Plan A', (tester) async {
      final a = await saveTrip();
      final later = journey(
        departure: _nine.add(const Duration(minutes: 40)),
        rides: const [FixtureRide(alexanderplatz, potsdam, tripId: 're9')],
      );
      await tapSave(tester, later, AddPlan.to(a.group));

      expect(find.text('Only from Alexanderplatz'), findsOneWidget);
      await pick(tester, 'Start with Plan A');

      expect(ridesOf(trip().plans.last), ['s1', 're9']);
      await _letToastExpire(tester);
    });

    testWidgets('for a journey not saved yet, saves both, and Undo takes '
        'both back', (tester) async {
      final a = plan('s1', 're1');
      final task = AddPlan.asBackupFor(a);
      await tapSave(tester, bus(), task);
      await tester.tap(find.text('Cancel, save nothing'));
      await tester.pumpAndSettle();
      expect(await SavedTripsService.getSavedTrips(), isEmpty);

      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();
      await pick(tester, 'Go on with Plan A');

      expect(trip().plans.map(ridesOf), [
        ['s1', 're1'],
        ['bus', 're1'],
      ]);
      expect(task.savesInto.value, trip().id);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(await SavedTripsService.getSavedTrips(), isEmpty);
      await _letToastExpire(tester);
    });

    testWidgets('that can\'t be joined offline, can be saved as it is', (
      tester,
    ) async {
      final a = await saveTrip();
      TransitousClient.instance = TransitousClient(
        httpClient: MockClient(
          (_) async => throw http.ClientException('offline'),
        ),
      );
      await tapSave(tester, bus(), AddPlan.to(a.group));
      await pick(tester, 'Go on with Plan A');

      expect(trip().plans.single.id, a.id);
      expect(
        find.text('Could not check the change between them. Try again.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save as it is'));
      await tester.pumpAndSettle();

      expect(ridesOf(trip().plans.last), ['bus']);
      await _letToastExpire(tester);
    });
  });

  testWidgets('joined from its own screen, the whole trip opens', (
    tester,
  ) async {
    final trip = _toCafe();
    await SavedTripsService.saveTrip(trip);
    final on = _onToPotsdam(const Duration(hours: 1));
    final opened = <SavedTrip>[];

    await _pump(tester, SaveTripButton(itinerary: on, onJoined: opened.add));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Add to your trip to'));
    await tester.pumpAndSettle();

    expect(opened, hasLength(1));
    expect(opened.single.group, trip.group);
    expect(opened.single.toName, potsdam.name);
    await _letToastExpire(tester);
  });

  testWidgets('added to a journey not saved yet, the two are saved as one', (
    tester,
  ) async {
    final base = _toCafe();
    final on = _onToPotsdam(const Duration(hours: 1));

    await _pump(
      tester,
      SaveTripButton(itinerary: on),
      task: ExtendTrip(base, TripEnd.destination),
    );
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();

    final stored = await SavedTripsService.getSavedTrips();
    expect(stored, hasLength(1));
    expect(stored.single.fromName, base.fromName);
    expect(stored.single.toName, potsdam.name);
    expect(
      find.text('Trip saved: it now goes on to Potsdam Hauptbahnhof'),
      findsOneWidget,
    );
    await _letToastExpire(tester);
  });

  group('asked to take a trip further', () {
    // The planner plans what is joined; a search on finds nothing.
    setUp(() => TransitousClient.instance = plannerClient());

    /// A trip of two plans to the café, A at nine and B half an hour on.
    Future<List<SavedTrip>> twoPlans() async {
      final a = _toCafe();
      final b = _toCafe(after: const Duration(minutes: 30), tripId: 's2');
      await SavedTripsService.saveTrip(a);
      await SavedTripsService.saveTrip(b, into: a.group);
      return SavedTripsService.getSavedTrips();
    }

    testWidgets('a trip of one plan takes it unasked, and the task ends '
        'with it', (tester) async {
      final trip = _toCafe();
      await SavedTripsService.saveTrip(trip);
      final on = _onToPotsdam(const Duration(hours: 1));

      await _pump(
        tester,
        SaveTripButton(itinerary: on),
        task: ExtendTrip(trip, TripEnd.destination),
      );
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(find.byType(HostScreen), findsNothing, reason: 'task over');
      expect(
        find.text('Your trip now goes on to Potsdam Hauptbahnhof'),
        findsOneWidget,
      );
      final stored = await SavedTripsService.getSavedTrips();
      expect(stored.single.group, trip.group);
      expect(stored.single.toName, potsdam.name);
      expect((await _finished)?.id, stored.single.id);
      await _letToastExpire(tester);
    });

    testWidgets('only the plan picked takes it, unasked', (tester) async {
      final plans = await twoPlans();
      final on = _onToPotsdam(const Duration(hours: 2));

      await _pump(
        tester,
        SaveTripButton(itinerary: on),
        task: ExtendTrip(plans.last, TripEnd.destination),
      );
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(
        find.text('Plan B now goes on to Potsdam Hauptbahnhof'),
        findsOneWidget,
      );
      final stored = await SavedTripsService.getSavedTrips();
      expect(stored.map((t) => t.toName), [plans.first.toName, potsdam.name]);
      expect((await _finished)?.letter, 'B');
      await _letToastExpire(tester);
    });

    testWidgets('every plan takes it when that was picked', (tester) async {
      final plans = await twoPlans();
      final on = _onToPotsdam(const Duration(hours: 2));

      await _pump(
        tester,
        SaveTripButton(itinerary: on),
        task: ExtendTrip(plans.first, TripEnd.destination, everyPlan: true),
      );
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      final stored = await SavedTripsService.getSavedTrips();
      expect(stored.map((t) => t.toName), [potsdam.name, potsdam.name]);
      expect(stored.map((t) => t.letter), ['A', 'B']);
      expect((await _finished)?.letter, 'A');
      expect(
        find.text('Both plans now go on to Potsdam Hauptbahnhof'),
        findsOneWidget,
      );
      // The task's own screen shows them, not the Mesh.
      expect(find.text('Trip Mesh View'), findsNothing);
      await _letToastExpire(tester);
    });

    testWidgets('joining nothing, it says so and the rider stays', (
      tester,
    ) async {
      final trip = _toCafe();
      await SavedTripsService.saveTrip(trip);
      // Leaves before the trip gets in, and the planner can't be reached.
      final early = _onToPotsdam(Duration.zero);

      await _pump(
        tester,
        SaveTripButton(itinerary: early),
        task: ExtendTrip(trip, TripEnd.destination),
      );
      await tester.tap(find.byType(SaveTripButton));
      await tester.pumpAndSettle();

      expect(find.text('No way on from your trip to there.'), findsOneWidget);
      expect(find.byType(HostScreen), findsOneWidget);
      expect((await SavedTripsService.getSavedTrips()).single.id, trip.id);
      await _letToastExpire(tester);
    });
  });

  testWidgets('the way back joins only when asked for', (tester) async {
    final trip = _toCafe();
    await SavedTripsService.saveTrip(trip);
    final back = journey(
      departure: _nine.add(const Duration(hours: 2)),
      rides: const [FixtureRide(alexanderplatz, hauptbahnhof, tripId: 'b')],
      start: _cafe,
    );

    await _pump(tester, SaveTripButton(itinerary: back));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();

    expect(await SavedTripsService.getSavedTrips(), hasLength(2));
    await _letToastExpire(tester);
  });

  testWidgets('a trip\'s plans side by side open in the Mesh', (tester) async {
    final a = _toCafe();
    final b = _toCafe(after: const Duration(minutes: 30), tripId: 's2');
    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(b, into: a.group);
    final group = TripGroup.fromTrips(
      await SavedTripsService.getSavedTrips(),
    ).single;

    await _pump(
      tester,
      ItineraryListScreen.plansOf(group),
      task: AddPlan.to(group.id),
    );

    expect(find.text('Trip Mesh View'), findsOneWidget);
    // A trip is not a list of results.
    expect(find.byType(ResultsViewTabs), findsNothing);
    expect(find.text('Plan A'), findsWidgets);

    // The Mesh edits the trip: the bar removes the plan, with Undo...
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    expect(await SavedTripsService.getSavedTrips(), hasLength(1));
    expect(find.text('Plan A removed'), findsOneWidget);
    await _letToastExpire(tester);

    // ...and saves it again, as another plan of the same trip.
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    final trips = await SavedTripsService.getSavedTrips();
    expect(trips, hasLength(2));
    expect(trips.map((t) => t.group).toSet(), hasLength(1));
    await _letToastExpire(tester);
  });

  testWidgets('a join the planner cannot plan saves nothing and says so', (
    tester,
  ) async {
    // Joined at Alexanderplatz, the two rides need the walk between them
    // worked out, and the planner is out of reach.
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => throw http.ClientException('offline'),
      ),
    );
    final trip = _toCafe();
    await SavedTripsService.saveTrip(trip);
    final on = _onToPotsdam(const Duration(hours: 1));

    await _pump(tester, SaveTripButton(itinerary: on));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Add to your trip to'));
    await tester.pumpAndSettle();

    expect(
      find.text('Could not check the change between them. Try again.'),
      findsOneWidget,
    );
    final trips = await SavedTripsService.getSavedTrips();
    expect(trips.single.id, trip.id);
    await _letToastExpire(tester);
  });

  testWidgets('a join the planner turns down says so, with no try again', (
    tester,
  ) async {
    // The planner answers, but takes no such journey.
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => http.Response('{"error": "no such journey"}', 400),
      ),
    );
    final trip = _toCafe();
    await SavedTripsService.saveTrip(trip);
    final on = _onToPotsdam(const Duration(hours: 1));

    await _pump(tester, SaveTripButton(itinerary: on));
    await tester.tap(find.byType(SaveTripButton));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Add to your trip to'));
    await tester.pumpAndSettle();

    expect(find.text('The change between them doesn\'t work.'), findsOneWidget);
    expect(find.textContaining('Try again'), findsNothing);
    final trips = await SavedTripsService.getSavedTrips();
    expect(trips.single.id, trip.id);
    await _letToastExpire(tester);
  });
}
