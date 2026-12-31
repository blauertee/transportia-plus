import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/journey_locks_controller.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/journey_column_header.dart';
import 'package:transportia/widgets/journey/journey_graph_panel.dart';

import '../support/app_shell.dart';
import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart' show FixturePlace, zoo;
import '../support/trip_ways_fixture.dart';

/// What the Mesh shows of a train that doesn't run, or a change that is
/// missed or tight: what the itinerary and the trip's card do.

const _onA = [s5, ice597, re50];
const _onB = [s5, ice91, ic2447];

Map<String, Duration> _late(String ride, int minutes) => {
  ride: Duration(minutes: minutes),
};

/// Off the S5 at 08:32, after the ICE 597 has left at 08:30.
final _missed = _late('s5', 24);

/// Off the S5 at 08:26, with a walk of three minutes to the ICE 597.
final _tight = _late('s5', 18);

/// [journeys] in the Mesh as the panel shows them, the one [selected] picked;
/// saved as plans where [plans] are given.
Future<void> _pump(
  WidgetTester tester,
  List<Itinerary> journeys, {
  int selected = 0,
  List<SavedTrip> plans = const [],
  DateTime? now,
  Size size = const Size(400, 860),
}) async {
  final controller = JourneyLocksController(
    query: () => JourneyQuery(
      from: const PlannerPlace.at(52.5219, 13.4132),
      to: const PlannerPlace.at(51.0403, 13.7319),
      time: TimeSelection(dateTime: at(8, 0), isArriveBy: false),
    ),
    search: (_) async => const JourneyGraphPage([]),
  );
  addTearDown(controller.dispose);
  addTearDown(() => SavedTripsService.savedTripsListenable.value = const []);
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpInAppShell(
    tester,
    JourneyGraphPanel(
      controller: controller,
      results: journeys,
      opening: journeys[selected],
      onOpen: (_) {},
      now: () => now ?? at(7, 0),
    ),
    size: size,
  );
  SavedTripsService.savedTripsListenable.value = plans;
  await tester.pumpAndSettle();
}

/// The bar of the ride called [name].
Finder _bar(String name) => find.byWidgetPredicate(
  (widget) =>
      widget.runtimeType.toString() == '_RideBar' &&
      ((widget as dynamic).ride as GraphRide).leg.displayName == name,
);

Finder _on(Finder bar, String text) =>
    find.descendant(of: bar, matching: find.text(text));

bool _isStruck(WidgetTester tester, Finder text) =>
    tester.widget<Text>(text.first).style?.decoration ==
    TextDecoration.lineThrough;

/// Whether [what] is drawn as what nobody gets to any more.
bool _isLost(WidgetTester tester, Finder what) => find
    .ancestor(of: what.first, matching: find.byType(Opacity))
    .evaluate()
    .map((element) => (element.widget as Opacity).opacity)
    .followedBy(
      find
          .descendant(of: what.first, matching: find.byType(Opacity))
          .evaluate()
          .map((element) => (element.widget as Opacity).opacity),
    )
    .contains(kLostOpacity);

List<bool> _marks(WidgetTester tester) => [
  for (final mark in tester.widgetList<ChangeMark>(find.byType(ChangeMark)))
    mark.isMissed,
];

void main() {
  group('a cancelled ride', () {
    final journeys = [
      timed(_onA, cancelled: {'ice 597'}),
      timed(_onB),
    ];

    testWidgets('is struck, what comes after it faint, and so the arrival', (
      tester,
    ) async {
      await _pump(tester, journeys);

      expect(_isStruck(tester, _on(_bar('ICE 597'), '597')), isTrue);
      expect(_isLost(tester, _bar('ICE 597')), isFalse);
      expect(_isLost(tester, _bar('RE50')), isTrue);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
        isTrue,
      );
      // What still runs is as it was.
      expect(_isLost(tester, _bar('S5')), isFalse);
      expect(_isStruck(tester, _on(_bar('ICE 91'), '91')), isFalse);
      expect(_isLost(tester, _bar('IC 2447')), isFalse);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 45), tz: null))),
        isFalse,
      );
      expect(_marks(tester), isEmpty);
    });

    testWidgets('is so too while another journey is picked', (tester) async {
      await _pump(tester, journeys, selected: 1);

      expect(_isStruck(tester, _on(_bar('ICE 597'), '597')), isTrue);
      expect(_isLost(tester, _bar('RE50')), isTrue);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
        isTrue,
      );
    });

    /// Every fill the bar of [name] is drawn with.
    List<BoxDecoration> fillsOf(WidgetTester tester, String name) => [
      for (final box in tester.widgetList<DecoratedBox>(
        find.descendant(of: _bar(name), matching: find.byType(DecoratedBox)),
      ))
        if (box.decoration case final BoxDecoration fill
            when fill.color != null || fill.gradient != null)
          fill,
    ];

    testWidgets('has its outline picked or not, never the edge of a train '
        'that runs', (tester) async {
      for (final selected in [0, 1]) {
        await _pump(tester, journeys, selected: selected);
        final fill = fillsOf(tester, 'ICE 597').single;
        expect(fill.border, isNotNull, reason: 'column $selected');
        expect(fill.gradient, isNull, reason: 'column $selected');
      }
      // Only what runs has the edge, off the journey picked.
      expect(fillsOf(tester, 'S5').single.border, isNull);
      await _pump(tester, journeys);
      final running = fillsOf(tester, 'ICE 91').single;
      expect(running.gradient, isNotNull);
      expect(running.border, isNull);
    });

    testWidgets('has its outline around all of a bar only partly picked', (
      tester,
    ) async {
      // One gets on at Berlin Hbf, the other twenty minutes later.
      const later = Timed('ice 597', zoo, (8, 50), leipzig, (9, 45));
      for (final selected in [0, 1]) {
        await _pump(tester, [
          timed(const [s5, ice597], cancelled: {'ice 597'}),
          timed(const [later], cancelled: {'ice 597'}),
        ], selected: selected);

        final fills = fillsOf(tester, 'ICE 597');
        expect(fills, hasLength(selected == 0 ? 1 : 2));
        for (final fill in fills) {
          expect(fill.border, isNotNull);
          expect(fill.gradient, isNull);
        }
      }
    });

    testWidgets('is read out', (tester) async {
      await _pump(tester, journeys);

      expect(find.bySemanticsLabel('ICE 597 cancelled'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('ICE 597 is cancelled')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '${formatTime(at(11, 35), tz: null)}, likely missed',
        ),
        findsOneWidget,
      );
    });

    testWidgets('changes nothing once the journey is over', (tester) async {
      await _pump(tester, journeys, now: at(20, 0));

      expect(_isStruck(tester, _on(_bar('ICE 597'), '597')), isTrue);
      expect(_isLost(tester, _bar('RE50')), isFalse);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
        isFalse,
      );
    });
  });

  group('a missed change', () {
    testWidgets('has the cross, and what comes after it is faint', (
      tester,
    ) async {
      await _pump(tester, [
        timed(_onA, late: _missed),
        timed(_onB, late: _missed),
      ]);

      expect(_marks(tester), [true]);
      expect(_isLost(tester, _bar('ICE 597')), isTrue);
      expect(_isLost(tester, _bar('RE50')), isTrue);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
        isTrue,
      );
      // The other plan, off the same S5, gets its train.
      expect(_isLost(tester, _bar('S5')), isFalse);
      expect(_isLost(tester, _bar('ICE 91')), isFalse);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 45), tz: null))),
        isFalse,
      );
      expect(
        find.bySemanticsLabel(RegExp('S5 is 24 min late: .* miss ICE 597')),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Change likely missed'), findsOneWidget);
    });

    testWidgets('stands beside the train that gets in too late, not on it', (
      tester,
    ) async {
      // The ICE gets in at 09:57, the tram ran from 09:50 to 09:53.
      const tram = Timed('11', leipzig, (9, 50), dresden, (9, 53));
      for (final size in [const Size(400, 860), const Size(360, 420)]) {
        await _pump(tester, [
          timed([s5, ice597, tram], late: _late('ice 597', 12)),
        ], size: size);

        final ice = tester.getRect(_bar('ICE 597'));
        final gone = tester.getRect(_bar('11'));
        expect(gone.left, greaterThan(ice.right));
        final cross = tester.getRect(find.byType(ChangeMark));
        expect(cross.center.dx, inExclusiveRange(ice.right, gone.left));
        expect(cross.center.dy, inInclusiveRange(gone.top, gone.bottom));
      }
    });

    testWidgets('has room for the cross where the train is still there', (
      tester,
    ) async {
      // Off the S5 at 08:29, a minute before the ICE leaves.
      await _pump(tester, [timed(_onA, late: _late('s5', 21))]);

      expect(_marks(tester), [true]);
      final cross = tester.getRect(find.byType(ChangeMark));
      expect(cross.top, greaterThan(tester.getRect(_bar('S5')).bottom + 14));
      expect(
        cross.bottom,
        lessThanOrEqualTo(tester.getRect(_bar('ICE 597')).top),
      );
    });

    testWidgets('leaves the train to the journey that gets it', (tester) async {
      final journeys = [
        timed(_onA, late: _missed),
        timed(const [re1, ice597, ic2447]),
      ];

      await _pump(tester, journeys, selected: 1);
      expect(_marks(tester), [true]);
      expect(_isLost(tester, _bar('ICE 597')), isFalse);
      expect(_isLost(tester, _bar('RE50')), isTrue);
      expect(_isLost(tester, _bar('IC 2447')), isFalse);

      // To the one picked it is gone.
      await _pump(tester, journeys);
      expect(_marks(tester), [true]);
      expect(_isLost(tester, _bar('ICE 597')), isTrue);
      expect(_isLost(tester, _bar('IC 2447')), isFalse);
    });

    testWidgets('the rider gets anyway keeps the cross and loses nothing', (
      tester,
    ) async {
      final journeys = [timed(_onA, late: _missed), timed(_onB, late: _missed)];
      final plans = plansOf(journeys);
      await _pump(
        tester,
        journeys,
        plans: [plans.first.takingAnyway('ice 597'), plans.last],
      );

      expect(_marks(tester), [true]);
      expect(_isLost(tester, _bar('ICE 597')), isFalse);
      expect(_isLost(tester, _bar('RE50')), isFalse);
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
        isFalse,
      );
    });
  });

  group('a first train that leaves too early', () {
    const home = FixturePlace('Home', 52.5245, 13.4132);
    Itinerary early(Duration by) => timed(_onA, start: home, late: {'s5': -by});

    testWidgets('has the cross on the way to it, and all of it is faint', (
      tester,
    ) async {
      await _pump(tester, [early(const Duration(minutes: 3))], now: at(7, 56));

      expect(_marks(tester), [true]);
      final s5Bar = tester.getRect(_bar('S5'));
      final cross = tester.getRect(find.byType(ChangeMark));
      // Clear of the station's name over the bar.
      expect(cross.bottom, lessThan(s5Bar.top - 14));
      expect(cross.center.dx, closeTo(s5Bar.center.dx, 1));
      expect(cross.overlaps(tester.getRect(find.text('5m'))), isFalse);
      for (final ride in ['S5', 'ICE 597', 'RE50']) {
        expect(_isLost(tester, _bar(ride)), isTrue, reason: ride);
      }
      expect(
        _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
        isTrue,
      );
      expect(find.bySemanticsLabel('First ride likely missed'), findsOneWidget);
    });

    testWidgets('has it beside the bar where it leaves before the walk', (
      tester,
    ) async {
      await _pump(tester, [
        early(const Duration(minutes: 7)),
        timed(_onB, start: home),
      ], now: at(7, 56));

      expect(_marks(tester), [true]);
      final cross = tester.getRect(find.byType(ChangeMark));
      for (final ride in ['S5', 'ICE 597', 'ICE 91']) {
        expect(
          cross.overlaps(tester.getRect(_bar(ride).first)),
          isFalse,
          reason: ride,
        );
      }
    });

    testWidgets('has the mark of a tight one where it can be made', (
      tester,
    ) async {
      await _pump(tester, [early(const Duration(seconds: 30))], now: at(7, 56));

      expect(_marks(tester), [false]);
      expect(_isLost(tester, _bar('S5')), isFalse);
      expect(find.bySemanticsLabel('Tight for the first ride'), findsOneWidget);
    });
  });

  testWidgets('a tight change has the mark of one at risk', (tester) async {
    await _pump(tester, [timed(_onA, late: _tight), timed(_onB, late: _tight)]);

    expect(_marks(tester), [false]);
    expect(_isLost(tester, _bar('ICE 597')), isFalse);
    expect(
      _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
      isFalse,
    );
    expect(find.bySemanticsLabel('Tight change'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('min left to change at Berlin Hbf')),
      findsOneWidget,
    );
  });

  testWidgets('a plan another one of the trip leads back on to holds', (
    tester,
  ) async {
    // Without its S5, Plan A still gets in as planned by the RE1 of Plan B.
    final journeys = [
      timed(_onA, cancelled: {'s5'}),
      timed(const [re1, ice597, ic2447]),
    ];
    await _pump(tester, journeys, plans: plansOf(journeys));

    expect(_isLost(tester, _bar('ICE 597')), isFalse);
    expect(_isLost(tester, _bar('RE50')), isFalse);
    expect(
      _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
      isFalse,
    );

    // Two journeys nobody saved together are no trip.
    await _pump(tester, journeys);
    expect(_isLost(tester, _bar('RE50')), isTrue);
    expect(
      _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
      isTrue,
    );
  });

  testWidgets('all is drawn as before where all is well', (tester) async {
    await _pump(tester, [timed(_onA), timed(_onB)]);

    expect(find.byType(ChangeMark), findsNothing);
    expect(_isLost(tester, _bar('RE50')), isFalse);
    expect(find.byType(JourneyColumnHeader), findsNWidgets(2));
    expect(
      _isStruck(tester, find.text(formatTime(at(11, 35), tz: null))),
      isFalse,
    );
  });
}
