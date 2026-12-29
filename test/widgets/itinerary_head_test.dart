import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_bars.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/itinerary_head.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/plan_tabs.dart';

import '../support/app_shell.dart';
import '../support/phone_zone.dart';
import '../support/plan_tabs_support.dart';
import '../support/trip_plans_fixture.dart';

Itinerary _empty(DateTime start, DateTime end) => Itinerary(
  duration: end.difference(start).inSeconds,
  startTime: start,
  endTime: end,
  transfers: 0,
  legs: const [],
);

void main() {
  Future<void> pumpBar(WidgetTester tester, ItineraryBar bar) =>
      pumpInAppShell(tester, Align(alignment: Alignment.topCenter, child: bar));

  group('the bar', () {
    testWidgets('says the day, over midnight both', (tester) async {
      await pumpBar(
        tester,
        ItineraryBar(
          itinerary: _empty(
            DateTime(2026, 12, 28, 23, 59),
            DateTime(2026, 12, 29),
          ),
          actions: const SizedBox(),
        ),
      );
      expect(find.text('Mon 28 – Tue 29 Dec'), findsOneWidget);
    });

    testWidgets('once it breaks, says the day of the way that carries on, and '
        'no more how long this one takes', (tester) async {
      await pumpBar(
        tester,
        ItineraryBar(
          itinerary: _empty(
            DateTime(2026, 12, 28, 20),
            DateTime(2026, 12, 28, 23, 50),
          ),
          actions: const SizedBox(),
          isLost: true,
          arrives: (at: DateTime(2026, 12, 29, 0, 40), tz: null),
        ),
      );
      expect(find.text('Mon 28 – Tue 29 Dec'), findsOneWidget);
      expect(find.text('3h 50m'), findsNothing);
    });
  });

  group('what stays while it scrolls', () {
    usePhoneZone('Europe/Berlin');

    Future<void> pumpPinned(
      WidgetTester tester, {
      PlanTabs? tabs,
      Widget? actions,
    }) {
      final itinerary = tripPlanA();
      return pumpInAppShell(
        tester,
        Align(
          alignment: Alignment.topCenter,
          child: ItineraryPinned(
            line: JourneyLine(itinerary, now: itinerary.startTime),
            tabs: tabs,
            actions: actions,
          ),
        ),
      );
    }

    testWidgets('has when it leaves and gets in, and its rides between', (
      tester,
    ) async {
      await pumpPinned(tester);
      final itinerary = tripPlanA();
      expect(
        find.text(formatTime(itinerary.startTime, tz: null)),
        findsOneWidget,
      );
      expect(
        find.text(formatTime(itinerary.endTime, tz: null)),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('S5, ICE 597, 4')), findsOneWidget);
    });

    testWidgets('leaves the times to the tabs where there are any', (
      tester,
    ) async {
      await pumpPinned(tester, tabs: planTabsOf([tripPlanA(), tripPlanB()]));
      expect(find.byType(PlanTabs), findsOneWidget);
      expect(find.byType(JourneyTime), findsNothing);
      // Nor does the strip repeat the names.
      expect(find.text('ICE 597'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('S5, ICE 597, 4')), findsOneWidget);
    });

    testWidgets('has room for the bar’s buttons', (tester) async {
      await pumpPinned(tester, actions: const SizedBox(width: 132, height: 44));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('alerts and calories are counted where there are any', (
    tester,
  ) async {
    await pumpInAppShell(tester, const JourneyCounts(alerts: 1, calories: 40));
    expect(find.text('1 alert'), findsOneWidget);
    expect(find.text('40 cal'), findsOneWidget);
  });

  testWidgets('with nothing to count nothing stands there', (tester) async {
    await pumpInAppShell(tester, const JourneyCounts(alerts: 0));
    expect(find.textContaining('alert'), findsNothing);
  });

  test('no ride on the strip is longer than one that takes longer', () {
    // One wide name on the shortest ride.
    double widthOf(String? name) => name == null ? 22 : 30.0 + name.length * 12;
    for (final itinerary in [tripPlanA(), tripPlanB(), tripPlanC()]) {
      for (final room in [150.0, 240.0, 360.0]) {
        final placed = [
          for (final bar in layOutToScale(
            [journeyBarsOf(itinerary)],
            room,
            widthOf,
          ).single.bars)
            if (bar.bar.stretches) bar,
        ]..sort((a, b) => a.bar.minutes.compareTo(b.bar.minutes));
        for (var i = 1; i < placed.length; i++) {
          expect(
            placed[i].width,
            greaterThanOrEqualTo(placed[i - 1].width - 1),
            reason: '${placed[i].bar.names} at $room',
          );
        }
      }
    }
  });
}
