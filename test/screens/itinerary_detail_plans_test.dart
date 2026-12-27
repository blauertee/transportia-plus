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
import 'package:transportia/utils/duration_formatter.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/plan_actions_sheet.dart';
import 'package:transportia/widgets/share_trip_sheet.dart';

import '../support/evening_plans_fixture.dart';
import '../support/shared_train_plans_fixture.dart';
import '../support/trip_plans_fixture.dart';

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
            now: now,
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

/// [letter]'s segment in the switcher.
Finder _tab(String letter) =>
    find.bySemanticsLabel(RegExp('^Plan $letter, \\d'));

/// [title]'s row in the plan's sheet.
Finder _sheetOption(String title) => find.descendant(
  of: find.byType(PlanActionsSheet),
  matching: find.text(title),
);

final _shareSheet = find.byType(ShareTripSheet);

/// The plan the screen now shows.
SavedTrip? _onScreen(WidgetTester tester) => tester
    .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
    .savedTrip;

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

  testWidgets('Plan A shows its other plans where they part', (tester) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

    expect(find.text('Plan C, if you miss this change'), findsOneWidget);
    expect(
      find.text('Plan B also leaves from here, via Halle Hbf'),
      findsOneWidget,
    );
    // Both part at Berlin Hbf, so that change has no link of its own; the
    // change at Leipzig keeps its.
    expect(find.bySemanticsLabel(_backupLink), findsOneWidget);
  });

  testWidgets('a plan leaving the start at another time shows where the '
      'other rejoins it, not that it leaves from the start', (tester) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'B'));

    expect(find.textContaining('also leaves from here'), findsNothing);
    // A comes back on to B's way at Berlin Hbf, where it changes; never at
    // Leipzig, where both end.
    expect(find.text('Plan A rejoins here'), findsOneWidget);
    // A's ICE 597 left Berlin Hbf long before B gets there: the card says
    // so, not as a switch still to make.
    expect(
      find.textContaining(RegExp(r'· arr .* · .* earlier$')),
      findsWidgets,
    );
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

  testWidgets('the switcher names every plan, by letter', (tester) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'A'));

    final segments = find.bySemanticsLabel(RegExp(r'^Plan [ABC], \d'));
    expect(segments, findsNWidgets(3));
    final labels = [
      for (final e in segments.evaluate())
        tester.getSemantics(find.byWidget(e.widget)).label,
    ];
    expect(labels.map((l) => l.substring(0, 6)), [
      'Plan A',
      'Plan B',
      'Plan C',
    ]);
  });

  testWidgets('Plan C says what it is for and where Plan A goes on', (
    tester,
  ) async {
    final plans = await _saveTrip();
    await _open(tester, plans.firstWhere((p) => p.letter == 'C'));

    expect(find.text('If you miss the change at Berlin Hbf'), findsOneWidget);
    expect(find.text('Same as Plan A until Berlin Hbf'), findsOneWidget);
    expect(find.text('Plan A goes on from here'), findsOneWidget);
  });

  testWidgets('a broken plan says so, and lists what still works', (
    tester,
  ) async {
    final plans = await _saveTrip();
    final a = plans.firstWhere((p) => p.letter == 'A');
    final late = tripPlanALate(6);
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: ItineraryDetailScreen(
            itinerary: late,
            savedTrip: a,
            // On the S5, before Berlin Hbf: Plan C's ICE 91 hasn't left.
            now: tripPlanA().startTime.add(const Duration(minutes: 8)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(
      find.textContaining(
        'S5 is 6 min late: you’ll likely miss ICE 597 at Berlin Hbf.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('no longer works'), findsNothing);
    // The other plans in a sentence, not as cards: their branch cards in
    // the timeline say where and when.
    expect(
      find.textContaining(
        RegExp(
          r'(Plan [A-Z] still works|Plans [A-Z, ]+ and [A-Z] still work)\.$',
        ),
      ),
      findsOneWidget,
    );
    // The generic banner doesn't say it a second time.
    expect(find.textContaining('likely miss the change at'), findsNothing);
    // And the arrival it was going to make is struck through.
    expect(
      find.bySemanticsLabel(
        RegExp('^Arrival ${formatTime(late.endTime)}, likely missed'),
      ),
      findsOneWidget,
    );
    // So is how long it takes, with how long Plan C's way takes.
    final c = plans.firstWhere((p) => p.letter == 'C');
    expect(
      find.bySemanticsLabel(
        'Plan C takes '
        '${formatDuration(c.arrivalTime.difference(late.startTime).inSeconds)}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a cancelled train is struck through, and said once above', (
    tester,
  ) async {
    final plans = await _saveTrip();
    final a = plans.firstWhere((p) => p.letter == 'A');
    final json = tripPlanA().sourceJson!;
    final ice = (json['legs'] as List)[3] as Map<String, dynamic>;
    ice['cancelled'] = true;
    ice['realTime'] = true;
    final cancelled = Itinerary.fromJson(json);
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: ItineraryDetailScreen(
            itinerary: cancelled,
            savedTrip: a,
            now: tripPlanA().startTime.subtract(const Duration(minutes: 40)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    bool isStruck(String text) =>
        tester.widget<Text>(find.text(text)).style!.decoration ==
        TextDecoration.lineThrough;
    expect(isStruck('ICE 597'), isTrue);
    expect(isStruck('S5'), isFalse);
    // When it would have left, and got in.
    expect(isStruck(formatTime(cancelled.legs[3].startTime)), isTrue);
    expect(isStruck(formatTime(cancelled.legs[3].endTime)), isTrue);
    expect(isStruck(formatTime(cancelled.legs[1].endTime)), isFalse);
    expect(find.bySemanticsLabel(RegExp(', cancelled')), findsOneWidget);

    expect(find.textContaining('ICE 597 is cancelled.'), findsOneWidget);
    expect(find.text('This connection has changed.'), findsNothing);
    // There is no change to miss any more.
    expect(find.text('Plan C goes on from here'), findsOneWidget);
    expect(find.textContaining('if you miss this change'), findsNothing);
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

    expect(
      find.textContaining('ICE 373 is cancelled. Plans B and C still work.'),
      findsOneWidget,
    );
    expect(find.textContaining('no longer works'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Plan B arrives 00:22')),
      findsOneWidget,
    );
    // From when it leaves itself, 22:55, not from when Plan A would.
    expect(
      find.bySemanticsLabel('Plan B takes ${formatDuration(87 * 60)}'),
      findsOneWidget,
    );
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

        expect(
          find.textContaining(
            'RE50 is cancelled. Plan B still works from Leipzig Hbf.',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('no longer works'), findsNothing);
        // At Leipzig Hbf with its IC, not at the start with its RE1.
        expect(find.text('Plan B goes on from here'), findsOneWidget);
        expect(find.textContaining('12:16 · arr 13:26'), findsOneWidget);
        expect(find.textContaining('rejoins here'), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp('Plan B arrives 13:26')),
          findsOneWidget,
        );
        // From when Plan A leaves, 10:20: Plan B's 10:15 doesn't run.
        expect(
          find.bySemanticsLabel('Plan B takes ${formatDuration(186 * 60)}'),
          findsOneWidget,
        );
      });
    }

    testWidgets('is named beside one that works whole', (tester) async {
      await open(tester, letter: 'A', now: morning(9, 50), c: ownTrainPlan());
      expect(
        find.textContaining('Plans B (from Leipzig Hbf) and C still work.'),
        findsOneWidget,
      );
    });

    testWidgets('no longer works with its way on cancelled too', (
      tester,
    ) async {
      await open(
        tester,
        letter: 'A',
        now: morning(11, 0),
        cancelledOfB: const {re1, ic2447},
      );
      expect(
        find.textContaining('None of the other plans still works.'),
        findsOneWidget,
      );
      expect(find.text('Plan B no longer works'), findsOneWidget);
      expect(find.textContaining('IC 2447 is cancelled'), findsOneWidget);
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
      expect(
        find.textContaining(
          'IC 2447 is cancelled. Plan A still works from Leipzig Hbf.',
        ),
        findsOneWidget,
      );
      expect(find.text('Plan A goes on from here'), findsOneWidget);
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

  testWidgets('a plan whose train has gone says so where it branches off', (
    tester,
  ) async {
    final plans = await _saveTrip();
    final a = plans.firstWhere((p) => p.letter == 'A');
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(
          home: ItineraryDetailScreen(
            itinerary: tripPlanALate(6),
            savedTrip: a,
            // Past ICE 91's departure, before Plan B's S3.
            now: tripPlanB().startTime.add(const Duration(minutes: -10)),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Plan C no longer works'), findsOneWidget);
    expect(find.textContaining('ICE 91 left at'), findsOneWidget);
    expect(find.text('Plan B no longer works'), findsNothing);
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
}
