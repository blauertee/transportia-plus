import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/providers/journey_locks_controller.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/widgets/journey/itinerary_strip.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/journey_graph_panel.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/journey/plan_tabs.dart';
import 'package:transportia/widgets/saved_trip_card.dart';

import 'support/app_shell.dart';
import 'support/journey_fixtures.dart';
import 'support/trip_ways_fixture.dart';

/// Whether the first train can still be reached is said alike by the
/// itinerary, the trip's card and the Mesh: each is asked about one trip at one
/// time.

const _home = FixturePlace('Home', 52.5245, 13.4132);

/// What a screen says of Plan A.
typedef _Said = ({
  /// The rides nobody gets to any more.
  Set<String> lost,
  bool isArrivalLost,

  /// The rides with a mark in front of them.
  String? missed,
  String? tight,

  /// The other plans that still work; null where the screen doesn't say.
  Set<String>? open,
});

const _Said _allWell = (
  lost: {},
  isArrivalLost: false,
  missed: null,
  tight: null,
  open: null,
);

/// Plan A from home, five minutes on foot from the S5, which leaves [by] off
/// its time.
Itinerary _a({
  Duration by = Duration.zero,
  Set<String> cancelled = const {},
  FixturePlace? start = _home,
}) => timed(
  const [s5, ice597, re50],
  start: start,
  late: {'s5': by},
  cancelled: cancelled,
);

/// From the same stop, on trains of its own.
final _b = timed(const [re1, ice91, ic2447], start: _home);

/// Back on the ICE 597 of Plan A.
final _backOnA = timed(const [re1, ice597, ic2447], start: _home);

/// [journey] with its S5 as another timetable has it, by the trip id [id]. One
/// train by its number, whichever of them knows how it runs.
Itinerary _s5By(String id, Itinerary journey) {
  final json = journey.sourceJson!;
  for (final leg in (json['legs'] as List).cast<Map<String, dynamic>>()) {
    if (leg['displayName'] != 'S5') continue;
    leg['tripId'] = id;
    leg['mode'] = 'SUBURBAN';
    leg['tripShortName'] = '5548';
  }
  return Itinerary.fromJson(json);
}

String? _named(JourneyBarRow row, String? key) => row.bars
    .where((bar) => bar.bar.key == key)
    .firstOrNull
    ?.bar
    .leg
    .displayName;

Set<String> _ridesOf(Iterable<Leg> legs) => {
  for (final leg in legs)
    if (leg.isRide) leg.displayName!,
};

Future<_Said> _onItinerary(
  WidgetTester tester,
  List<SavedTrip> plans,
  DateTime now,
) async {
  tester.view.physicalSize = const Size(400, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        home: ItineraryDetailScreen(
          itinerary: plans.first.itinerary,
          savedTrip: plans.first,
          now: now,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
  // Once storage, which is empty, has been read.
  SavedTripsService.savedTripsListenable.value = plans;
  await tester.pump(const Duration(milliseconds: 200));
  final strip = find.byType(ItineraryStrip).first;
  final line = tester.widget<ItineraryStrip>(strip).line;
  final row = tester.widget<JourneyBarRow>(
    find.descendant(of: strip, matching: find.byType(JourneyBarRow)).first,
  );
  final tabs = tester.widgetList<PlanTabs>(find.byType(PlanTabs)).firstOrNull;
  return (
    lost: _ridesOf(
      line.itinerary.legs.where((leg) => line.isLegLost(leg) && !leg.cancelled),
    ),
    isArrivalLost: line.isOff,
    missed: line.isFolded ? _named(row, row.look?.missed) : null,
    tight: line.isFolded ? null : _named(row, row.look?.atRisk),
    open: tabs == null
        ? null
        : {
            for (final tab in tabs.tabs.skip(1))
              if (!tab.isOff) tab.plan!.letter!,
          },
  );
}

Future<_Said> _onCard(
  WidgetTester tester,
  List<SavedTrip> plans,
  DateTime now,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpInAppShell(
    tester,
    SingleChildScrollView(
      child: SavedTripCard(
        group: TripGroup.fromTrips(plans).single.asItRuns,
        now: now,
      ),
    ),
  );
  final rows = tester.widgetList<JourneyBarRow>(find.byType(JourneyBarRow));
  final row = rows.first;
  final arrival = tester
      .widgetList<JourneyTime>(find.byType(JourneyTime))
      .elementAt(1);
  // Its mark is drawn, wherever the row has one.
  expect(find.byType(ChangeMark), findsNWidgets(row.look?.marked.length ?? 0));
  return (
    lost: _ridesOf([
      for (final bar in row.bars)
        if (row.look?.lost.contains(bar.bar.key) ?? false) bar.bar.leg,
    ]),
    isArrivalLost: arrival.isMissed,
    missed: _named(row, row.look?.missed),
    tight: _named(row, row.look?.atRisk),
    open: plans.length == 1
        ? null
        : {
            for (final plan in plans.skip(1))
              if (find
                  .bySemanticsLabel(
                    RegExp('^Plan ${plan.letter}, No longer works'),
                  )
                  .evaluate()
                  .isEmpty)
                plan.letter!,
          },
  );
}

Future<_Said> _onMesh(
  WidgetTester tester,
  List<SavedTrip> plans,
  DateTime now,
) async {
  final controller = JourneyLocksController(
    query: () => JourneyQuery(
      from: const PlannerPlace.at(52.5245, 13.4132),
      to: const PlannerPlace.at(51.0403, 13.7319),
      time: TimeSelection(dateTime: at(8, 0), isArriveBy: false),
    ),
    search: (_) async => const JourneyGraphPage([]),
  );
  addTearDown(controller.dispose);
  final journeys = ItineraryListScreen.plansOf(
    TripGroup.fromTrips(plans).single,
  ).plans!;
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpInAppShell(
    tester,
    JourneyGraphPanel(
      controller: controller,
      results: journeys,
      opening: journeys.first,
      onOpen: (_) {},
      now: () => now,
    ),
  );
  SavedTripsService.savedTripsListenable.value = plans;
  await tester.pumpAndSettle();
  final view = tester.widget<JourneyGraphView>(find.byType(JourneyGraphView));
  final trouble =
      view.troubles[view.graph.itineraries.indexOf(journeys.first)]!;
  final isBroken = trouble.broken != null;
  if (isBroken) {
    final marks = tester.widgetList<ChangeMark>(find.byType(ChangeMark));
    expect(
      marks.where((mark) => mark.isMissed),
      hasLength(trouble.missed == null ? 0 : 1),
    );
  }
  return (
    lost: _ridesOf(trouble.lost),
    isArrivalLost: trouble.isArrivalLost,
    missed: isBroken ? trouble.missed?.displayName : null,
    tight: isBroken ? null : trouble.tight.firstOrNull?.departing?.displayName,
    open: null,
  );
}

/// Expects [said], with [open] of the other plans, of all three.
Future<void> _expectSaid(
  WidgetTester tester,
  List<SavedTrip> plans,
  DateTime now,
  _Said said, {
  Set<String>? open,
}) async {
  final (:lost, :isArrivalLost, :missed, :tight, open: _) = said;
  Matcher isSaid(Set<String>? open) => equals(
    (
      lost: lost,
      isArrivalLost: isArrivalLost,
      missed: missed,
      tight: tight,
      open: open,
    ).toString(),
  );
  final onItinerary = await _onItinerary(tester, plans, now);
  final onCard = await _onCard(tester, plans, now);
  final onMesh = await _onMesh(tester, plans, now);
  expect(onItinerary.toString(), isSaid(open), reason: 'the itinerary');
  expect(onCard.toString(), isSaid(open), reason: 'the card');
  expect(onMesh.toString(), isSaid(null), reason: 'the Mesh');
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
  tearDown(() {
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = TransitousClient();
  });

  const early = Duration(minutes: -4);

  /// On the way to the S5.
  final onTheWay = at(7, 56);

  const _Said s5Missed = (
    lost: {'S5', 'ICE 597', 'RE50'},
    isArrivalLost: true,
    missed: 'S5',
    tight: null,
    open: null,
  );

  for (final (name, journey, now, said) in [
    ('leaves before anyone can be there', _a(by: early), onTheWay, s5Missed),
    (
      'leaves before that, and nobody has set off yet',
      _a(by: early),
      at(7, 50),
      _allWell,
    ),
    (
      'can only just be made',
      _a(by: const Duration(seconds: -30)),
      onTheWay,
      (
        lost: const <String>{},
        isArrivalLost: false,
        missed: null,
        tight: 'S5',
        open: null,
      ),
    ),
    (
      'is cancelled',
      _a(cancelled: {'s5'}),
      onTheWay,
      (
        lost: const {'ICE 597', 'RE50'},
        isArrivalLost: true,
        missed: null,
        tight: null,
        open: null,
      ),
    ),
    (
      'is late, and so can be reached again',
      _a(by: const Duration(minutes: 3)),
      onTheWay,
      _allWell,
    ),
    (
      'leaves where the journey starts',
      _a(by: early, start: null),
      onTheWay,
      _allWell,
    ),
    ('has been taken', _a(), at(8, 20), _allWell),
    ('was missed, and the trip is over', _a(by: early), at(20, 0), _allWell),
  ]) {
    testWidgets('one plan whose first train $name', (tester) async {
      await _expectSaid(tester, plansOf([journey]), now, said);
    });

    testWidgets('several plans, the first train of A $name', (tester) async {
      await _expectSaid(tester, plansOf([journey, _b]), now, said, open: {'B'});
    });
  }

  for (final ride in ['s5', 'ice 597']) {
    testWidgets('too late for it, but the rider gets the $ride anyway', (
      tester,
    ) async {
      final plans = plansOf([_a(by: early), _b]);
      await _expectSaid(
        tester,
        [plans.first.takingAnyway(ride), plans.last],
        onTheWay,
        _allWell,
        open: {'B'},
      );
    });
  }

  testWidgets('too late for it, and another plan gets back on to A', (
    tester,
  ) async {
    await _expectSaid(
      tester,
      plansOf([_a(by: early), _backOnA]),
      onTheWay,
      (
        lost: {'S5'},
        isArrivalLost: false,
        missed: 'S5',
        tight: null,
        open: null,
      ),
      open: {'B'},
    );
  });

  testWidgets('too late for it, and so for the plan that shares it', (
    tester,
  ) async {
    final onS5 = timed(
      const [s5, ice91, ic2447],
      start: _home,
      late: {'s5': early},
    );
    await _expectSaid(
      tester,
      plansOf([_a(by: early), onS5, _b]),
      onTheWay,
      s5Missed,
      open: {'C'},
    );
  });

  group('the first train is in two timetables, and only Plan B’s', () {
    final others = timed(const [re1, ice91, ic2447], start: _home);

    /// Plan A, whose S5 nobody reports on, Plan B on the same S5, which runs [by]
    /// off its time or is [cancelled] there and was checked [bAgo] before Plan A,
    /// and Plan C on other trains. Whoever gets A's S5 can go on by Plan B from
    /// Berlin Hbf.
    List<SavedTrip> plans({
      Duration by = Duration.zero,
      Set<String> cancelled = const {},
      Duration bAgo = Duration.zero,
    }) {
      final b = timed(
        const [s5, ice91, ic2447],
        start: _home,
        late: {if (by != Duration.zero) 's5': by},
        cancelled: cancelled,
      );
      final checked = DateTime.now();
      return [
        for (final (i, plan) in plansOf([
          _s5By('silent', timed(const [s5, ice597, re50], start: _home)),
          _s5By('live', b),
          others,
        ]).indexed)
          plan.withLiveItinerary(
            plan.itinerary,
            at: i == 1 ? checked.subtract(bAgo) : checked,
          ),
      ];
    }

    testWidgets('knows that it leaves early: A misses it, and so does B', (
      tester,
    ) async {
      await _expectSaid(
        tester,
        plans(by: early),
        onTheWay,
        s5Missed,
        open: {'C'},
      );
    });

    testWidgets('knows so before anyone is to set off', (tester) async {
      await _expectSaid(
        tester,
        plans(by: early),
        at(7, 50),
        _allWell,
        open: {'B', 'C'},
      );
    });

    testWidgets('knew so an hour ago: A goes by its timetable', (tester) async {
      await _expectSaid(
        tester,
        plans(by: early, bAgo: const Duration(hours: 1)),
        onTheWay,
        _allWell,
        open: {'B', 'C'},
      );
    });

    testWidgets('has it cancelled: A may still get it', (tester) async {
      await _expectSaid(
        tester,
        plans(cancelled: {'s5'}),
        onTheWay,
        _allWell,
        open: {'B', 'C'},
      );
    });

    testWidgets('knows so, but the rider gets it anyway', (tester) async {
      final [a, b, c] = plans(by: early);
      await _expectSaid(
        tester,
        [a.takingAnyway('silent'), b, c],
        onTheWay,
        _allWell,
        open: {'B', 'C'},
      );
    });
  });

  testWidgets('the card and the Mesh say so once the rider should set off', (
    tester,
  ) async {
    final plans = plansOf([_a(by: early)]);
    for (final (now, said) in [
      (at(7, 54), _allWell),
      (at(7, 55), s5Missed),
      (at(7, 57), s5Missed),
    ]) {
      await _expectSaid(tester, plans, now, said);
    }
  });
}
