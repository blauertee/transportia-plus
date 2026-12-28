import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/constants/mode_looks.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/theme/app_colors.dart';
import 'package:transportia/utils/duration_formatter.dart';
import 'package:transportia/utils/result_marks.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/plan_letter_tag.dart';

import '../support/phone_zone.dart';
import '../support/trip_plans_fixture.dart';

Future<void> _pump(
  WidgetTester tester,
  Itinerary itinerary, {
  double width = 400,
  double textScale = 1,
  Set<ResultMark> marks = const {},
}) => tester.pumpWidget(
  ChangeNotifierProvider(
    create: (_) => ThemeProvider(),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: ItineraryCard(itinerary: itinerary, marks: marks),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  usePhoneZoneHere('Europe/Berlin');

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.savedTripsListenable.value = const [];
  });

  testWidgets('a result is its rides as bars, between the times it leaves '
      'and gets in', (tester) async {
    final itinerary = tripPlanA();
    await _pump(tester, itinerary);

    final bars = tester.getRect(find.byType(JourneyBars));
    final start = tester.getRect(
      find.text(formatTime(itinerary.startTime, tz: null)),
    );
    final end = tester.getRect(
      find.text(formatTime(itinerary.endTime, tz: null)),
    );
    expect(start.right, lessThan(bars.left));
    expect(end.left, greaterThan(bars.right));
    expect(start.center.dy, closeTo(bars.center.dy, 1));
    expect(end.center.dy, closeTo(bars.center.dy, 1));

    // Each ride with its icon.
    final train = find.descendant(
      of: find.byType(JourneyBars),
      matching: find.byIcon(lookOf(TransitMode.highspeedRail).icon),
    );
    expect(train, findsOneWidget);
    expect(find.textContaining('597'), findsOneWidget);
    expect(find.bySemanticsLabel('S5, ICE 597, 4'), findsOneWidget);
    expect(find.bySemanticsLabel('2 changes'), findsOneWidget);
  });

  testWidgets('what it is best at is in the accent, with an icon', (
    tester,
  ) async {
    final itinerary = tripPlanA();
    Color? colorOf(String text) =>
        tester.widget<Text>(find.text(text)).style!.color;
    final duration = formatDuration(itinerary.duration);
    final arrival = formatTime(itinerary.endTime, tz: null);

    await _pump(tester, itinerary);
    final accent = AppColors.accentOf(
      tester.element(find.byType(ItineraryCard)),
    );
    expect(colorOf(duration), isNot(accent));
    expect(colorOf(arrival), isNot(accent));
    expect(colorOf('2'), isNot(accent));
    expect(find.byIcon(ResultMark.shortest.icon), findsNothing);
    expect(find.byIcon(ResultMark.earliest.icon), findsNothing);

    await _pump(tester, itinerary, marks: ResultMark.values.toSet());
    expect(colorOf(duration), accent);
    expect(colorOf(arrival), accent);
    expect(colorOf('2'), accent);
    expect(find.bySemanticsLabel('Shortest trip'), findsOneWidget);
    expect(find.bySemanticsLabel('First to arrive'), findsOneWidget);
    expect(find.bySemanticsLabel('2 changes, the fewest'), findsOneWidget);
    // The icons are right of the countdown, before the changes.
    final changes = tester.getRect(find.byIcon(ResultMark.fewestChanges.icon));
    final flag = tester.getRect(find.byIcon(ResultMark.earliest.icon));
    expect(flag.right, lessThan(changes.left));
    expect(flag.left, greaterThan(200));
  });

  testWidgets('a cancelled ride is struck through', (tester) async {
    await _pump(tester, tripPlanBCancelled());
    final names = tester.widgetList<Text>(
      find.descendant(
        of: find.byType(JourneyBars),
        matching: find.byType(Text),
      ),
    );
    expect(
      [
        for (final name in names)
          if (name.style!.decoration == TextDecoration.lineThrough) name.data,
      ],
      [contains('373')],
    );
    expect(
      find.bySemanticsLabel(RegExp('ICE 373 cancelled, IC 2235')),
      findsOneWidget,
    );
  });

  testWidgets('counts the legs off schedule', (tester) async {
    await _pump(tester, tripPlanALate(6));
    expect(find.bySemanticsLabel(RegExp(r'^\d off schedule$')), findsOneWidget);
    await _pump(tester, tripPlanA());
    expect(find.bySemanticsLabel(RegExp('off schedule')), findsNothing);
  });

  testWidgets('fits a narrow phone with large text', (tester) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The test font is twice as wide as a real one.
    for (final textScale in [1.0, 1.5]) {
      await _pump(tester, tripPlanB(), width: 360, textScale: textScale);
      expect(tester.takeException(), isNull);
      // Large text has the times over the bars, which get the whole width.
      final bars = tester.getRect(find.byType(JourneyBars));
      final start = tester.getRect(
        find.text(formatTime(tripPlanB().startTime, tz: null)),
      );
      expect(start.bottom <= bars.top, textScale > 1.35);
    }
  });

  group('a plan of a saved trip', () {
    /// Plan A and Plan B of one trip, saved.
    Future<void> savePlans() async {
      final main = SavedTrip.fromItinerary(itinerary: tripPlanA());
      await SavedTripsService.saveTrip(main);
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: tripPlanB()),
        into: main.group,
      );
    }

    testWidgets('has its letter before the times, as on the trip\'s card', (
      tester,
    ) async {
      await savePlans();
      final itinerary = tripPlanB();
      await _pump(tester, itinerary);

      expect(find.bySemanticsLabel('Plan B'), findsOne);
      final letter = tester.getRect(find.byType(PlanLetterTag));
      final start = tester.getRect(
        find.text(formatTime(itinerary.startTime, tz: null)),
      );
      expect(letter.right, lessThan(start.left));
      expect(letter.center.dy, closeTo(start.center.dy, 1));
    });

    testWidgets('has it as soon as it is one', (tester) async {
      // Saved on its own: no plan yet, its bookmark says it is saved.
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: tripPlanA()),
      );
      await _pump(tester, tripPlanA());
      expect(find.byType(PlanLetterTag), findsNothing);

      await savePlans();
      await tester.pump();
      expect(find.bySemanticsLabel('Plan A'), findsOne);
    });

    testWidgets('goes by the plan saved as it, not one it is a part of', (
      tester,
    ) async {
      final b = SavedTrip.fromItinerary(itinerary: tripPlanB());
      final main = SavedTrip.fromItinerary(
        itinerary: tripPlanA(),
        parts: [b.id, SavedTrip.idOf(tripPlanU5())!],
      );
      await SavedTripsService.saveTrip(main);
      await SavedTripsService.saveTrip(b, into: main.group);

      await _pump(tester, tripPlanB());
      expect(find.bySemanticsLabel('Plan B'), findsOne);
      await _pump(tester, tripPlanU5());
      expect(find.bySemanticsLabel('Plan A'), findsOne);
    });

    testWidgets('has none when only others are', (tester) async {
      await savePlans();
      await _pump(tester, tripPlanU5());
      expect(find.byType(PlanLetterTag), findsNothing);
    });

    testWidgets('changes it with the journey shown', (tester) async {
      await savePlans();
      await _pump(tester, tripPlanA());
      await _pump(tester, tripPlanB());
      expect(find.bySemanticsLabel('Plan B'), findsOne);
      expect(find.bySemanticsLabel('Plan A'), findsNothing);
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      await savePlans();
      await _pump(tester, tripPlanB(), width: 320, textScale: 2);
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('Plan B'), findsOne);
    });
  });
}
