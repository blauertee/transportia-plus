import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/providers/trip_task.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/itinerary_head.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/plan_actions_sheet.dart';
import 'package:transportia/widgets/share_trip_sheet.dart';

import '../support/evening_plans_fixture.dart';
import '../support/journey_fixtures.dart';
import '../support/phone_zone.dart';
import '../support/shared_train_plans_fixture.dart';
import '../support/trip_plans_fixture.dart';
import '../support/trip_ways_fixture.dart' as ways;

const _backupLink = 'Backup from here: other ways on from this change';

/// A, B and C of one trip, saved in that order so they get those letters.
Future<List<SavedTrip>> _saveTrip() async {
  final a = SavedTrip.fromItinerary(itinerary: tripPlanA());
  await SavedTripsService.saveTrip(a);
  for (final plan in [tripPlanB(), tripPlanC()]) {
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: plan),
      into: a.group,
    );
  }
  return SavedTripsService.getSavedTrips();
}

Future<void> _open(
  WidgetTester tester,
  SavedTrip plan, {
  DateTime? now,
  bool saved = true,
  RoutingOptions? options,
}) async {
  tester.view.physicalSize = const Size(400, 2400);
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
  // Opened as the app opens it, so a plan switch can take its place.
  unawaited(
    tester
        .element(find.text('home'))
        .open(
          ItineraryDetailScreen(
            itinerary: plan.itinerary,
            savedTrip: saved ? plan : null,
            options: options,
            // The day before, whatever day the tests run on.
            now: now ?? plan.departureTime.subtract(const Duration(days: 1)),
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

/// [letter]'s tab.
Finder _tab(String letter) =>
    find.bySemanticsLabel(RegExp('^Plan $letter, .* to \\d\\d:\\d\\d'));

/// The row of another way, by what it says first.
Finder _way(String says) => find.bySemanticsLabel(RegExp('^$says'));

String _said(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).label;

bool _isStruck(WidgetTester tester, String text) => tester
    .widgetList<Text>(find.text(text))
    .every((it) => it.style!.decoration == TextDecoration.lineThrough);

/// [itinerary] on screen as [plan] now runs.
Future<void> _openAsItRuns(
  WidgetTester tester,
  Itinerary itinerary, {
  required SavedTrip plan,
  required DateTime now,
}) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        home: ItineraryDetailScreen(
          itinerary: itinerary,
          savedTrip: plan,
          now: now,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

/// [journeys] as the plans of one trip, [letter] on screen at [now].
Future<void> _openTrip(
  WidgetTester tester,
  List<Itinerary> journeys, {
  required DateTime now,
  String letter = 'A',
}) async {
  final a = SavedTrip.fromItinerary(itinerary: journeys.first);
  await SavedTripsService.saveTrip(a);
  for (final plan in journeys.skip(1)) {
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: plan),
      into: a.group,
    );
  }
  final plans = await SavedTripsService.getSavedTrips();
  await _open(tester, plans.firstWhere((p) => p.letter == letter), now: now);
}

/// [title]'s row in the plan's sheet.
Finder _sheetOption(String title) => find.descendant(
  of: find.byType(PlanActionsSheet),
  matching: find.text(title),
);

/// When Plan C's own train leaves.
final DateTime _ice91Leaves = tripPlanC().legs
    .firstWhere((leg) => leg.displayName == 'ICE 91')
    .startTime;

const _bookmarkSaved = 'Saved, tap to remove';

final _shareSheet = find.byType(ShareTripSheet);

/// The plan the screen now shows.
SavedTrip? _onScreen(WidgetTester tester) => tester
    .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
    .savedTrip;

void main() {
  usePhoneZoneHere('Europe/Berlin');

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

  testWidgets('a backup is searched as the journey was', (tester) async {
    const options = RoutingOptions(
      via: [ViaStopOption(stopId: 'de:1', name: 'Halle Hbf')],
    );
    await _open(
      tester,
      SavedTrip.fromItinerary(itinerary: tripPlanA()),
      saved: false,
      options: options,
    );

    await tester.tap(find.bySemanticsLabel(_backupLink).first);
    await _settle(tester);

    final results = tester.widget<ItineraryListScreen>(
      find.byType(ItineraryListScreen),
    );
    expect(results.lockedUpTo, isNotNull);
    expect(results.params.options, options);
  });

  test('a result keeps what it was searched with, saved or not', () async {
    const options = RoutingOptions(
      via: [ViaStopOption(stopId: 'de:1', name: 'Halle Hbf')],
    );
    final unsaved = ItineraryDetailScreen.ofResult(
      tripPlanA(),
      options: options,
    );
    expect(unsaved.savedTrip, isNull);
    expect(unsaved.options, options);

    await _saveTrip();
    final saved = ItineraryDetailScreen.ofResult(tripPlanA(), options: options);
    expect(saved.savedTrip?.letter, 'A');
    expect(saved.options, options);
  });

  testWidgets('switching to another plan keeps the search options', (
    tester,
  ) async {
    const options = RoutingOptions(
      via: [ViaStopOption(stopId: 'de:1', name: 'Halle Hbf')],
    );
    final plans = await _saveTrip();
    await _open(
      tester,
      plans.firstWhere((p) => p.letter == 'A'),
      options: options,
    );
    await tester.tap(_tab('B'));
    await _settle(tester);

    expect(_onScreen(tester)?.letter, 'B');
    expect(
      tester
          .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
          .options,
      options,
    );
  });

  testWidgets('Plan A shows where another leaves it, and what for', (
    tester,
  ) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

    final c = _way('Or take ICE 91, ');
    expect(c, findsOneWidget);
    expect(_said(tester, c), endsWith('Plan C'));
    // Plan B has no train in common: it is a trip of its own, and in its tab.
    expect(find.bySemanticsLabel(RegExp('Plan B\$')), findsNothing);
    expect(_tab('B'), findsOneWidget);
    // At Berlin Hbf another leaves, so that change has no link of its own; the
    // change at Leipzig keeps its.
    expect(find.bySemanticsLabel(_backupLink), findsOneWidget);

    await tester.tap(c);
    await _settle(tester);
    expect(_onScreen(tester)?.letter, 'C');
    // The other way round, and sooner: the way back is a tap too.
    expect(_said(tester, _way('Or take ICE 597, ')), endsWith('Plan A'));
  });

  testWidgets('switching keeps the place both leave where it stands', (
    tester,
  ) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));
    // A phone, so that there is something to scroll.
    tester.view.physicalSize = const Size(400, 700);
    await _settle(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -260));
    await _settle(tester);
    final place = find.text('Berlin Hbf');
    final before = tester.getTopLeft(place.first).dy;

    await tester.tap(_way('Or take ICE 91, '));
    await _settle(tester);
    expect(_onScreen(tester)?.letter, 'C');
    expect(tester.getTopLeft(place.first).dy, closeTo(before, 1));
  });

  testWidgets('switching never leaves the bar on top cut in two', (
    tester,
  ) async {
    final plans = await _saveTrip();
    for (final by in [15.0, 30.0, 50.0, 65.0]) {
      await _open(tester, plans.firstWhere((p) => p.letter == 'A'));
      tester.view.physicalSize = const Size(400, 900);
      await _settle(tester);
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byType(CustomScrollView),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position;
      position().jumpTo(by);
      await _settle(tester);
      final bar = tester.getSize(find.byType(ItineraryBar)).height;
      expect(by, lessThan(bar));

      await tester.tap(_way('Or take ICE 91, '));
      await _settle(tester);
      expect(_onScreen(tester)?.letter, 'C');
      expect(
        position().pixels,
        anyOf(0, greaterThanOrEqualTo(bar)),
        reason: 'from $by',
      );
      // As little as that allows.
      expect((position().pixels - by).abs(), lessThanOrEqualTo(bar / 2 + 6));
    }
  });

  testWidgets('the Mesh button shows the whole trip in the Mesh', (
    tester,
  ) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

    await tester.tap(find.bySemanticsLabel('View the whole trip in the Mesh'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Trip Mesh View'), findsOneWidget);
  });

  testWidgets('the Mesh opens on the plan the rider comes from', (
    tester,
  ) async {
    final plans = await _saveTrip();
    for (final plan in plans) {
      await _open(tester, plan);
      await tester.tap(
        find.bySemanticsLabel('View the whole trip in the Mesh'),
      );
      await _settle(tester);
      final view = tester.widget<JourneyGraphView>(
        find.byType(JourneyGraphView),
      );
      expect(
        SavedTrip.idOf(view.graph.itineraries[view.selected]),
        plan.id,
        reason: plan.letter,
      );
    }
  });

  testWidgets('too late for the first train, the next from there carries on', (
    tester,
  ) async {
    final a = SavedTrip.fromItinerary(itinerary: sharedTrainPlanA());
    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: sharedTrainPlanB()),
      into: a.group,
    );
    // It rides the same RE1, and other trains from there.
    final onRe1 = sharedTrainPlanB().sourceJson!;
    final others = ownTrainPlan().sourceJson!['legs'] as List;
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(
        itinerary: Itinerary.fromJson({
          ...onRe1,
          'legs': [(onRe1['legs'] as List).first, ...others.skip(1)],
        }),
      ),
      into: a.group,
    );
    final plans = await SavedTripsService.getSavedTrips();
    // Plan B's RE1 leaves first, and now it leaves six minutes early.
    final json = sharedTrainPlanB(
      late: const {re1: Duration(minutes: -6)},
    ).sourceJson!;
    final legs = json['legs'] as List;
    final walk = {
      'mode': 'WALK',
      'startTime': morning(10, 8).toUtc().toIso8601String(),
      'endTime': morning(10, 15).toUtc().toIso8601String(),
      'duration': 420,
      'distance': 480.0,
      'from': {'name': 'START', 'lat': 52.5250, 'lon': 13.4100},
      'to': (legs.first as Map)['from'],
    };
    await _openAsItRuns(
      tester,
      Itinerary.fromJson({
        ...json,
        'startTime': walk['startTime'],
        'legs': [walk, ...legs],
      }),
      plan: plans.firstWhere((p) => p.letter == 'B'),
      now: morning(10, 10),
    );

    expect(find.textContaining('for a 7'), findsOneWidget);
    expect(_way('Plan A carries on'), findsOneWidget);
    expect(_way('Next, with Plan A, 10:20'), findsOneWidget);
    expect(_said(tester, _tab('A')), isNot(endsWith('out of reach')));
    expect(_said(tester, _tab('C')), endsWith('out of reach'));
  });

  group('a trip of one plan in the Mesh, to look round it for others:', () {
    Future<ItineraryListScreen> openMesh(WidgetTester tester) async {
      await tester.tap(
        find.bySemanticsLabel('View the whole trip in the Mesh'),
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Trip Mesh View'), findsOneWidget);
      return tester.widget(find.byType(ItineraryListScreen));
    }

    testWidgets('saved, its saves are plans of it', (tester) async {
      final journey = SavedTrip.fromItinerary(itinerary: tripPlanA());
      await SavedTripsService.saveTrip(journey);
      final saved = (await SavedTripsService.getSavedTrips()).single;
      await _open(tester, saved);

      final mesh = await openMesh(tester);
      expect(mesh.plans, hasLength(1));
      final task = tester
          .element(find.byType(ItineraryListScreen))
          .task<TripTask>();
      expect(task, isA<AddPlan>());
      expect(task!.savesInto.value, saved.group);
    });

    testWidgets('not saved, a save from there keeps it as Plan A', (
      tester,
    ) async {
      final journey = SavedTrip.fromItinerary(itinerary: tripPlanA());
      await _open(tester, journey, saved: false);

      final mesh = await openMesh(tester);
      expect(mesh.plans, hasLength(1));
      expect(SavedTrip.idOf(mesh.plans!.single), journey.id);
      final task = tester
          .element(find.byType(ItineraryListScreen))
          .task<TripTask>();
      expect((task! as AddPlan).backupFor?.id, journey.id);
      expect(task.savesInto.value, isNull);
    });
  });

  testWidgets('the tabs name every plan, by letter', (tester) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));
    for (final letter in ['A', 'B', 'C']) {
      expect(_tab(letter), findsOneWidget);
    }
    expect(_said(tester, _tab('A')), contains('ICE 597'));
    expect(_said(tester, _tab('C')), contains('ICE 91'));
  });

  testWidgets('once a plan breaks, the one that is there first carries on', (
    tester,
  ) async {
    final plans = await _saveTrip();
    final late = tripPlanALate(6);
    await _openAsItRuns(
      tester,
      late,
      plan: plans.firstWhere((p) => p.letter == 'A'),
      // On the S5, before Berlin Hbf: Plan C's ICE 91 hasn't left.
      now: tripPlanA().startTime.add(const Duration(minutes: 8)),
    );

    expect(find.textContaining('too late'), findsOneWidget);
    expect(_way('Plan C carries on'), findsOneWidget);
    expect(_way('Next, with Plan C'), findsOneWidget);
    // Said where it is, and in no box above.
    expect(find.textContaining('likely miss'), findsNothing);
    // The arrival it was going to make is struck, here and in its tab.
    expect(_isStruck(tester, formatTime(late.endTime, tz: null)), isTrue);
    expect(_said(tester, _tab('A')), endsWith('out of reach'));
    expect(_said(tester, _tab('C')), isNot(endsWith('out of reach')));
  });

  testWidgets('a missed ride taken all the same stays on screen, and is kept '
      'with the plan', (tester) async {
    final plans = await _saveTrip();
    final a = plans.firstWhere((p) => p.letter == 'A');
    final now = tripPlanA().startTime.add(const Duration(minutes: 8));
    await _openAsItRuns(tester, tripPlanALate(6), plan: a, now: now);

    await tester.tap(find.textContaining('too late'));
    await _settle(tester);
    expect(_way('Plan C carries on'), findsNothing);
    expect(
      _isStruck(tester, formatTime(tripPlanALate(6).endTime, tz: null)),
      isFalse,
    );
    final stored = SavedTripsService.savedTripsListenable.value.firstWhere(
      (p) => p.id == a.id,
    );
    expect(stored.takenAnyway, tripPlanA().legs[3].tripId);

    // The next time it opens as it was left.
    await tester.pumpWidget(const SizedBox.shrink());
    await _openAsItRuns(tester, tripPlanALate(6), plan: stored, now: now);
    expect(_way('Plan C carries on'), findsNothing);
  });

  testWidgets('past a missed ride taken all the same, the next break is told', (
    tester,
  ) async {
    // Too late for the ICE 597 at Berlin Hbf, and that for the RE50.
    const late = {
      's5': Duration(minutes: 40),
      'ice 597': Duration(minutes: 12),
    };
    await _openTrip(tester, [
      ways.timed([ways.s5, ways.ice597, ways.re50], late: late),
      ways.timed([ways.s5, ways.ice597, ways.ic2447], late: late),
    ], now: ways.at(8, 41));
    expect(_way('Plan B carries on'), findsNothing);

    await tester.tap(find.text('6m too late'));
    await _settle(tester);
    expect(_way('Plan B carries on'), findsOneWidget);

    await tester.tap(find.text('2m too late'));
    await _settle(tester);
    expect(_way('Plan B carries on'), findsNothing);
    expect(find.text('ICE 597'), findsOneWidget);

    // The last ride they get is kept, and settles the one before it too.
    SavedTrip stored() => SavedTripsService.savedTripsListenable.value
        .firstWhere((plan) => plan.letter == 'A');
    expect(stored().takenAnyway, 're50');
    await _open(tester, stored(), now: ways.at(8, 41));
    expect(find.textContaining('6m too late'), findsNothing);
    expect(find.textContaining('2m too late'), findsOneWidget);
    expect(_way('Plan B carries on'), findsNothing);

    // Folded there again, they still get the ICE 597.
    await tester.tap(find.textContaining('2m too late'));
    await _settle(tester);
    await tester.tap(find.text('Hide the rest again'));
    await _settle(tester);
    expect(stored().takenAnyway, 'ice 597');
    expect(_way('Plan B carries on'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancelled train is struck through, and said once', (
    tester,
  ) async {
    final plans = await _saveTrip();
    final json = tripPlanA().sourceJson!;
    final ice = (json['legs'] as List)[3] as Map<String, dynamic>;
    ice['cancelled'] = true;
    ice['realTime'] = true;
    final cancelled = Itinerary.fromJson(json);
    await _openAsItRuns(
      tester,
      cancelled,
      plan: plans.firstWhere((p) => p.letter == 'A'),
      now: tripPlanA().startTime.subtract(const Duration(minutes: 40)),
    );

    expect(_isStruck(tester, 'ICE 597'), isTrue);
    expect(_isStruck(tester, 'S5'), isFalse);
    // When it would have left, and got in.
    expect(
      _isStruck(tester, formatTime(cancelled.legs[3].startTime, tz: null)),
      isTrue,
    );
    expect(
      _isStruck(tester, formatTime(cancelled.legs[3].endTime, tz: null)),
      isTrue,
    );
    expect(
      _isStruck(tester, formatTime(cancelled.legs[1].endTime, tz: null)),
      isFalse,
    );
    expect(find.textContaining('Cancelled'), findsOneWidget);
    expect(find.text('This connection has changed.'), findsNothing);
    expect(_way('Plan C carries on'), findsOneWidget);
  });

  testWidgets('a plan leaving before a broken one still works', (tester) async {
    final a = SavedTrip.fromItinerary(itinerary: eveningPlanA());
    await SavedTripsService.saveTrip(a);
    for (final plan in [eveningPlanC(), eveningPlanE()]) {
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: plan),
        into: a.group,
      );
    }
    final plans = await SavedTripsService.getSavedTrips();
    await _open(
      tester,
      plans.firstWhere((p) => p.letter == 'A'),
      now: evening(22, 20),
    );

    expect(_way('Plan B carries on'), findsOneWidget);
    expect(find.textContaining('no longer works'), findsNothing);
    // From when it leaves itself, not from when Plan A would.
    expect(find.text('22:55'), findsWidgets);
    expect(_way('00:22, .*Arrive at'), findsOneWidget);
  });

  group('a plan whose way to a shared train is cancelled', () {
    Future<void> open(
      WidgetTester tester, {
      required String letter,
      required DateTime now,
      Set<String> cancelledOfA = const {re50},
      Set<String> cancelledOfB = const {re1},
      Itinerary? c,
    }) async {
      final a = SavedTrip.fromItinerary(
        itinerary: sharedTrainPlanA(cancelled: cancelledOfA),
      );
      await SavedTripsService.saveTrip(a);
      for (final plan in [sharedTrainPlanB(cancelled: cancelledOfB), ?c]) {
        await SavedTripsService.saveTrip(
          SavedTrip.fromItinerary(itinerary: plan),
          into: a.group,
        );
      }
      final plans = await SavedTripsService.getSavedTrips();
      await _open(
        tester,
        plans.firstWhere((p) => p.letter == letter),
        now: now,
      );
    }

    for (final (state, now) in [
      ('before leaving', morning(9, 50)),
      ('on the train', morning(11, 0)),
    ]) {
      testWidgets('still works from where it leaves it, $state', (
        tester,
      ) async {
        await open(tester, letter: 'A', now: now);

        // At Leipzig Hbf with its IC, not at the start with its RE1.
        expect(_way('Plan B carries on, 25 min to change'), findsOneWidget);
        expect(find.text('12:16'), findsOneWidget);
        expect(find.text('IC 2447'), findsOneWidget);
        expect(find.text('RE1'), findsNothing);
        expect(_way('13:26, .*Arrive at'), findsOneWidget);
        expect(_isStruck(tester, 'RE50'), isTrue);
      });
    }

    testWidgets('no longer works with its way on cancelled too', (
      tester,
    ) async {
      await open(
        tester,
        letter: 'A',
        now: morning(11, 0),
        cancelledOfB: const {re1, ic2447},
      );
      expect(_way('Plan B no longer works, IC 2447 cancelled'), findsOneWidget);
      expect(_way('Plan B carries on'), findsNothing);
      expect(find.bySemanticsLabel(_backupLink), findsOneWidget);
      expect(
        find.bySemanticsLabel('Other ways from where you are'),
        findsOneWidget,
      );
    });

    testWidgets('works the same for Plan A from an open Plan B', (
      tester,
    ) async {
      await open(
        tester,
        letter: 'B',
        now: morning(11, 0),
        cancelledOfA: const {s5},
        cancelledOfB: const {ic2447},
      );
      expect(_way('Plan A carries on'), findsOneWidget);
    });
  });

  group('a plan that has no ride to miss', () {
    bool isTabStruck(WidgetTester tester, String letter) =>
        _said(tester, _tab(letter)).contains('out of reach');

    testWidgets('from the shared train on carries on', (tester) async {
      const late = {'ice 597': Duration(minutes: 10)};
      await _openTrip(tester, [
        ways.timed([ways.s5, ways.ice597, ways.tram11], late: late),
        ways.timed([ways.s5, ways.ice597], end: ways.augustusplatz, late: late),
      ], now: ways.at(9, 0));

      expect(_way('Plan B carries on, 5 min walk'), findsOneWidget);
      expect(isTabStruck(tester, 'A'), isTrue);
      expect(isTabStruck(tester, 'B'), isFalse);
      expect(find.text('Backup from here'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('and one with a train leave each other open', (tester) async {
      const home = FixturePlace('Home', 52.5174, 13.4132);
      const there = FixturePlace('There', 52.5251, 13.3700);
      const s7 = ways.Timed(
        's7',
        alexanderplatz,
        (8, 10),
        hauptbahnhof,
        (8, 18),
      );
      final journeys = [
        ways.underOwnSteam(home, there, leaves: ways.at(8, 0), minutes: 40),
        ways.timed([s7], start: home, end: there),
      ];
      for (final letter in ['A', 'B']) {
        await _openTrip(tester, journeys, now: ways.at(8, 2), letter: letter);
        expect(isTabStruck(tester, 'A'), isFalse, reason: 'on Plan $letter');
        expect(isTabStruck(tester, 'B'), isFalse, reason: 'on Plan $letter');
      }
    });
  });

  group('a way put together from two plans', () {
    Future<List<SavedTrip>> save() async {
      final a = SavedTrip.fromItinerary(itinerary: sharedTrainPlanA());
      await SavedTripsService.saveTrip(a);
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: sharedTrainPlanB()),
        into: a.group,
      );
      return SavedTripsService.getSavedTrips();
    }

    Future<List<SavedTrip>> openWay(WidgetTester tester) async {
      final plans = await save();
      await _open(
        tester,
        plans.firstWhere((p) => p.letter == 'A'),
        now: morning(9, 50),
      );
      await tester.tap(_way('Or take IC 2447, '));
      await _settle(tester);
      return plans;
    }

    testWidgets('opens as any other, in a tab of its own', (tester) async {
      await openWay(tester);
      expect(_onScreen(tester), isNull);
      expect(find.bySemanticsLabel(RegExp('^Not saved, ')), findsOneWidget);
      expect(_tab('A'), findsOneWidget);
      expect(_tab('B'), findsOneWidget);
      expect(find.text('S5'), findsOneWidget);
      expect(find.text('IC 2447'), findsOneWidget);
      // Longer only once it is a plan.
      expect(find.bySemanticsLabel(RegExp('^Plan to get')), findsNothing);
      // And back to the plan the stretch was taken from.
      expect(_said(tester, _way('Or take RE50, ')), endsWith('Plan A'));
    });

    testWidgets('is kept as the next plan by its tab, out of reach of the '
        'planner too', (tester) async {
      final plans = await openWay(tester);
      await tester.tap(find.bySemanticsLabel(RegExp('^Not saved, ')));
      await _settle(tester);
      final stored = SavedTripsService.savedTripsListenable.value;
      expect(stored, hasLength(3));
      final kept = stored.firstWhere((p) => p.letter == 'C');
      expect(kept.group, plans.first.group);
      expect(_onScreen(tester)?.id, kept.id);
      expect(find.bySemanticsLabel(RegExp('^Not saved, ')), findsNothing);
      await _letToastExpire(tester);
    });

    testWidgets('is not kept when the planner turns it down, and says why', (
      tester,
    ) async {
      final asked = <String>[];
      TransitousClient.instance = TransitousClient(
        httpClient: MockClient((request) async {
          asked.add(request.url.path);
          if (!request.url.path.contains('refresh')) {
            throw http.ClientException('offline');
          }
          return http.Response('{}', 422);
        }),
      );
      await openWay(tester);
      asked.clear();
      await tester.tap(find.bySemanticsLabel('Save as another plan'));
      await _settle(tester);
      // One it turns down would open in no other app: it isn't kept.
      expect(asked, isNotEmpty);
      expect(SavedTripsService.savedTripsListenable.value, hasLength(2));
      expect(
        find.textContaining('the planner doesn’t take it as one trip'),
        findsOneWidget,
      );
      await _letToastExpire(tester);
    });

    testWidgets('the sign of the way back says what it means', (tester) async {
      final plans = await save();
      await _open(
        tester,
        plans.firstWhere((p) => p.letter == 'A'),
        now: morning(9, 50),
      );
      await tester.tap(find.bySemanticsLabel('Gets back on ICE 597'));
      await _settle(tester);
      expect(
        find.textContaining(
          'RE1 gets to Berlin Hbf at 10:21, in time for the '
          'same ICE 597 at 10:36.',
        ),
        findsOneWidget,
      );
      // The sheet's, over the one at the end of the page.
      await tester.tap(find.text('All signs').last);
      await _settle(tester);
      expect(find.text('Back on your train'), findsOneWidget);
    });
  });

  testWidgets('a trip is not over while a later plan still travels', (
    tester,
  ) async {
    final plans = await _saveTrip();
    final a = plans.firstWhere((p) => p.letter == 'A');
    final b = plans.firstWhere((p) => p.letter == 'B');
    await _open(
      tester,
      a,
      // Plan A is in, but a rider who took Plan B is still on the way.
      now: a.arrivalTime.add(const Duration(minutes: 10)),
    );
    expect(b.arrivalTime.isAfter(a.arrivalTime), isTrue);
    expect(find.text('This trip has already happened.'), findsNothing);

    await _open(tester, a, now: b.arrivalTime.add(const Duration(minutes: 1)));
    expect(find.text('This trip has already happened.'), findsOneWidget);
  });

  testWidgets('a plan whose train has gone says so where it was to be taken', (
    tester,
  ) async {
    final plans = await _saveTrip();
    await _openAsItRuns(
      tester,
      tripPlanALate(6),
      plan: plans.firstWhere((p) => p.letter == 'A'),
      // Past ICE 91's departure, before Plan B's S3.
      now: tripPlanB().startTime.add(const Duration(minutes: -10)),
    );
    expect(
      _way(
        'Plan C no longer works, ICE 91 left ${formatTime(_ice91Leaves, tz: null)}',
      ),
      findsOneWidget,
    );
    expect(_way('Plan B no longer works'), findsNothing);
  });

  testWidgets('a short tap on a plan\'s tab switches to it at once', (
    tester,
  ) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

    await tester.tap(_tab('B'));
    await _settle(tester);
    expect(find.byType(PlanActionsSheet), findsNothing);
    expect(_onScreen(tester)?.letter, 'B');
  });

  group('a plan\'s tab, held, opens its actions:', () {
    testWidgets('while still held; lifting the finger does nothing more', (
      tester,
    ) async {
      final plans = await _saveTrip();
      await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

      for (final letter in ['A', 'B']) {
        final finger = await tester.startGesture(
          tester.getCenter(_tab(letter)),
        );
        await tester.pump(kLongPressTimeout);
        await _settle(tester);
        expect(find.byType(PlanActionsSheet), findsOneWidget);

        await finger.up();
        await _settle(tester);
        expect(find.byType(PlanActionsSheet), findsOneWidget);
        expect(_onScreen(tester)?.letter, 'A');

        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(find.byType(PlanActionsSheet), findsNothing);
      }
    });

    testWidgets('another plan\'s Open shows that plan', (tester) async {
      final plans = await _saveTrip();
      await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

      await tester.longPress(_tab('B'));
      await _settle(tester);
      expect(find.byType(PlanActionsSheet), findsOneWidget);
      expect(_sheetOption('Make it Plan A'), findsOneWidget);

      await tester.tap(_sheetOption('Open'));
      await _settle(tester);
      expect(find.byType(PlanActionsSheet), findsNothing);
      expect(_onScreen(tester)?.letter, 'B');
    });

    testWidgets('the plan on screen has no Open, and can be made Plan A', (
      tester,
    ) async {
      final plans = await _saveTrip();
      final b = plans.firstWhere((p) => p.letter == 'B');
      await _open(tester, b);

      await tester.longPress(_tab('B'));
      await _settle(tester);
      expect(_sheetOption('Open'), findsNothing);

      await tester.tap(_sheetOption('Make it Plan A'));
      await _settle(tester);
      final stored = SavedTripsService.savedTripsListenable.value;
      expect(stored.firstWhere((p) => p.id == b.id).letter, 'A');
      expect(find.text('Plan B is now Plan A'), findsOneWidget);
      // Still the same connection, now under its new letter.
      expect(_onScreen(tester)?.id, b.id);
      await _letToastExpire(tester);
    });

    testWidgets('the share sheet names the plan by the letter it has now', (
      tester,
    ) async {
      final plans = await _saveTrip();
      await _open(tester, plans.firstWhere((p) => p.letter == 'B'));

      Future<void> pick(String letter, String option) async {
        // The tabs scroll, and the last may be out of view.
        await tester.ensureVisible(_tab(letter));
        await _settle(tester);
        await tester.longPress(_tab(letter));
        await _settle(tester);
        await tester.tap(_sheetOption(option));
        await _settle(tester);
        await _letToastExpire(tester);
      }

      Future<void> expectShareTitle(String title) async {
        await tester.tap(find.text(ShareTripSheet.title));
        await _settle(tester);
        expect(tester.widget<ShareTripSheet>(_shareSheet).routeLabel, title);
        await tester.binding.handlePopRoute();
        await _settle(tester);
        expect(_shareSheet, findsNothing);
      }

      await expectShareTitle('Share Plan B');
      await pick('B', 'Make it Plan A');
      await expectShareTitle('Share Plan A');
      // Another plan made Plan A takes the letter from this one.
      await pick('C', 'Make it Plan A');
      await expectShareTitle('Share Plan C');
      // Alone, the trip has no letters.
      await pick('C', 'Keep only this plan');
      await expectShareTitle(ShareTripSheet.title);
    });

    testWidgets('removing the plan on screen shows what is left of the trip', (
      tester,
    ) async {
      final plans = await _saveTrip();
      final a = plans.firstWhere((p) => p.letter == 'A');
      await _open(tester, a);

      await tester.longPress(_tab('A'));
      await _settle(tester);
      await tester.tap(_sheetOption('Remove'));
      await _settle(tester);

      final stored = SavedTripsService.savedTripsListenable.value;
      expect(stored.map((p) => p.id), isNot(contains(a.id)));
      expect(stored, hasLength(2));
      final shown = _onScreen(tester);
      expect(shown?.id, isNot(a.id));
      expect(stored.firstWhere((p) => p.id == shown?.id).isMainPlan, isTrue);

      // Undo puts the trip back exactly as it was.
      await tester.tap(find.text('Undo'));
      await _settle(tester);
      final back = SavedTripsService.savedTripsListenable.value;
      expect(
        {for (final p in back) p.id: p.letter},
        {for (final p in plans) p.id: p.letter},
      );
      await _letToastExpire(tester);
    });
  });

  group('the open plan goes the same way', () {
    Future<void> byBookmark(WidgetTester tester, String _) async {
      await tester.tap(find.bySemanticsLabel(_bookmarkSaved));
      await _settle(tester);
    }

    Future<void> byItsTab(WidgetTester tester, String letter) async {
      await tester.ensureVisible(_tab(letter));
      await _settle(tester);
      await tester.longPress(_tab(letter));
      await _settle(tester);
      await tester.tap(_sheetOption('Remove'));
      await _settle(tester);
    }

    Map<String, String?> stored() => {
      for (final plan in SavedTripsService.savedTripsListenable.value)
        plan.id: plan.letter,
    };

    for (final (how, remove) in [
      ('by its bookmark', byBookmark),
      ('by its tab', byItsTab),
    ]) {
      for (final letter in ['A', 'B', 'C']) {
        testWidgets('$how: Plan $letter of three', (tester) async {
          final plans = await _saveTrip();
          final removed = plans.firstWhere((p) => p.letter == letter);
          await _open(tester, removed);
          final before = stored();

          await remove(tester, letter);
          expect(stored().keys, isNot(contains(removed.id)));
          expect(stored(), hasLength(2));
          expect(stored()[_onScreen(tester)!.id], 'A');
          expect(_tab('A'), findsOneWidget);
          // The letters of the others stay; only a new Plan A changes its.
          expect(_tab(letter == 'C' ? 'B' : 'C'), findsOneWidget);
          expect(find.text('Plan $letter removed'), findsOneWidget);

          final shown = _onScreen(tester)!.id;
          await tester.tap(find.text('Undo'));
          await _settle(tester);
          expect(stored(), before);
          expect(_onScreen(tester)!.id, shown);
          for (final letter in ['A', 'B', 'C']) {
            expect(_tab(letter), findsOneWidget);
          }
          await _letToastExpire(tester);
        });
      }

      for (final letter in ['A', 'B']) {
        testWidgets('$how: Plan $letter of two', (tester) async {
          final a = SavedTrip.fromItinerary(itinerary: tripPlanA());
          await SavedTripsService.saveTrip(a);
          await SavedTripsService.saveTrip(
            SavedTrip.fromItinerary(itinerary: tripPlanB()),
            into: a.group,
          );
          final plans = await SavedTripsService.getSavedTrips();
          final left = plans.firstWhere((p) => p.letter != letter);
          await _open(tester, plans.firstWhere((p) => p.letter == letter));
          final before = stored();

          await remove(tester, letter);
          // A trip of one plan has no letters, and no tabs.
          expect(stored(), {left.id: null});
          expect(_onScreen(tester)!.id, left.id);
          expect(_tab('A'), findsNothing);
          expect(find.bySemanticsLabel(_bookmarkSaved), findsOneWidget);

          await tester.tap(find.text('Undo'));
          await _settle(tester);
          expect(stored(), before);
          expect(_onScreen(tester)!.id, left.id);
          expect(_tab('A'), findsOneWidget);
          expect(_tab('B'), findsOneWidget);
          await _letToastExpire(tester);
        });
      }
    }

    testWidgets('but the only one stays on screen, to save again', (
      tester,
    ) async {
      final a = SavedTrip.fromItinerary(itinerary: tripPlanA());
      await SavedTripsService.saveTrip(a);
      await _open(tester, a);
      final before = stored();

      await byBookmark(tester, '');
      expect(stored(), isEmpty);
      expect(_onScreen(tester)!.id, a.id);
      expect(find.text('Trip removed'), findsOneWidget);
      expect(find.bySemanticsLabel('Save this trip'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await _settle(tester);
      expect(stored(), before);
      expect(find.bySemanticsLabel(_bookmarkSaved), findsOneWidget);
      await _letToastExpire(tester);
    });
  });
}
