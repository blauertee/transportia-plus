import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/plan_branch.dart';
import 'package:transportia/widgets/plan_letter_tag.dart';

import '../support/trip_plans_fixture.dart';

final _itineraries = [tripPlanA(), tripPlanB(), tripPlanC(), tripPlanU5()];

/// [count] plans of one trip, lettered from A, each with its letter as id.
List<SavedTrip> _plans(int count) => [
  for (var i = 0; i < count; i++)
    SavedTrip.fromJson({
      ...SavedTrip.fromItinerary(
        itinerary: _itineraries[i % _itineraries.length],
      ).toJson(),
      'id': _letter(i),
      'group': 'trip',
      'letter': _letter(i),
    }),
];

String _letter(int i) => String.fromCharCode('A'.codeUnitAt(0) + i);

String _times(SavedTrip plan) =>
    '${formatTime(plan.departureTime)}–${formatTime(plan.arrivalTime)}';

Future<void> _pump(
  WidgetTester tester,
  List<SavedTrip> plans, {
  required double width,
  String open = 'A',
  double textScale = 1,
  ValueChanged<SavedTrip>? onSelect,
  ValueChanged<SavedTrip>? onLongPress,
}) => tester.pumpWidget(
  ChangeNotifierProvider<ThemeProvider>(
    create: (_) => ThemeProvider(),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: PlanSwitcher(
              plans: plans,
              selectedId: open,
              onSelect: onSelect ?? (_) {},
              onLongPress: onLongPress ?? (_) {},
            ),
          ),
        ),
      ),
    ),
  ),
);

/// The letters of the segments showing their times.
String _withTimes(WidgetTester tester, List<SavedTrip> plans) => [
  for (final plan in plans)
    if (find
        .descendant(of: _segment(plan), matching: find.text(_times(plan)))
        .evaluate()
        .isNotEmpty)
      plan.letter!,
].join();

Finder _segment(SavedTrip plan) =>
    find.bySemanticsLabel('Plan ${plan.letter}, ${_times(plan)}');

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('with room, every plan shows its times', (tester) async {
    final plans = _plans(4);
    await _pump(tester, plans, width: 800);
    expect(_withTimes(tester, plans), 'ABCD');
  });

  testWidgets('short of room, the last plans show only their letter', (
    tester,
  ) async {
    final plans = _plans(4);
    await _pump(tester, plans, width: 560);
    expect(_withTimes(tester, plans), 'AB');

    // Still said in full to a screen reader.
    for (final plan in plans) {
      expect(_segment(plan), findsOneWidget);
    }
  });

  testWidgets('a plan\'s letter stands as tall as a plan written out', (
    tester,
  ) async {
    final plans = _plans(4);
    await _pump(tester, plans, width: 560);
    final tile = find.descendant(
      of: _segment(plans.last),
      matching: find.byType(PlanLetterTag),
    );
    expect(
      tester.getSize(tile).height,
      tester.getSize(_segment(plans.first)).height,
    );
  });

  testWidgets('no letter is filled, so the open plan stands out', (
    tester,
  ) async {
    final plans = _plans(4);
    await _pump(tester, plans, width: 360, open: 'D');
    expect(_withTimes(tester, plans), 'D');
    for (final plan in plans.take(3)) {
      final box = tester.widget<Container>(
        find.descendant(of: _segment(plan), matching: find.byType(Container)),
      );
      final decoration = box.decoration! as BoxDecoration;
      expect(decoration.color, isNull, reason: plan.letter);
      expect(decoration.border, isNotNull, reason: plan.letter);
    }
  });

  testWidgets('a plan held answers before the finger lifts, and only once', (
    tester,
  ) async {
    final plans = _plans(3);
    // The open plan's too, and those showing only their letter.
    for (final plan in plans) {
      final calls = <String>[];
      await _pump(
        tester,
        plans,
        width: 360,
        onSelect: (plan) => calls.add('select ${plan.letter}'),
        onLongPress: (plan) => calls.add('hold ${plan.letter}'),
      );
      final finger = await tester.startGesture(
        tester.getCenter(_segment(plan)),
      );
      await tester.pump(kLongPressTimeout - const Duration(milliseconds: 1));
      expect(calls, isEmpty, reason: plan.letter);
      await tester.pump(const Duration(milliseconds: 1));
      expect(calls, ['hold ${plan.letter}']);

      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pump(const Duration(seconds: 1));
      expect(calls, ['hold ${plan.letter}']);
    }
  });

  testWidgets('a tap on the open plan does nothing', (tester) async {
    final plans = _plans(3);
    final calls = <String>[];
    await _pump(
      tester,
      plans,
      width: 560,
      open: 'B',
      onSelect: (plan) => calls.add('select ${plan.letter}'),
      onLongPress: (plan) => calls.add('hold ${plan.letter}'),
    );
    await tester.tap(_segment(plans[1]));
    await tester.pump(kLongPressTimeout);
    expect(calls, isEmpty);
  });

  testWidgets('a letter answers a tap, and once open shows its times', (
    tester,
  ) async {
    final plans = _plans(4);
    final tapped = <String>[];
    await _pump(
      tester,
      plans,
      width: 560,
      onSelect: (plan) => tapped.add(plan.letter!),
    );
    await tester.tap(_segment(plans.last));
    expect(tapped, ['D']);

    await _pump(tester, plans, width: 560, open: 'D');
    expect(_withTimes(tester, plans), 'AD');
  });

  testWidgets('larger text leaves room for fewer times', (tester) async {
    final plans = _plans(3);
    await _pump(tester, plans, width: 600);
    expect(_withTimes(tester, plans), 'ABC');
    final letter = tester.getSize(find.text('A'));
    await _pump(tester, plans, width: 600, textScale: 1.3);
    expect(_withTimes(tester, plans), 'AB');
    // The letter stays inside its box.
    expect(tester.getSize(find.text('A')), letter);
  });

  testWidgets('more letters than fit are reached by swiping', (tester) async {
    final plans = _plans(12);
    final tapped = <String>[];
    await _pump(
      tester,
      plans,
      width: 360,
      onSelect: (plan) => tapped.add(plan.letter!),
    );
    expect(_withTimes(tester, plans), 'A');
    expect(
      tester.getTopLeft(_segment(plans.first)).dx,
      greaterThanOrEqualTo(0),
    );
    expect(tester.getTopLeft(_segment(plans.last)).dx, greaterThan(360));

    await tester.drag(find.byType(PlanSwitcher), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(_segment(plans.last)).dx, lessThan(360));
    await tester.tap(_segment(plans.last));
    expect(tapped, ['L']);
  });

  testWidgets('a row that swipes starts with the open plan in view', (
    tester,
  ) async {
    final plans = _plans(12);
    for (final open in ['A', 'F', 'L']) {
      await _pump(tester, plans, width: 360, open: open);
      final plan = plans.firstWhere((p) => p.letter == open);
      final box = tester.getRect(_segment(plan));
      expect(box.left, greaterThanOrEqualTo(0), reason: open);
      expect(box.right, lessThanOrEqualTo(360), reason: open);
      expect(_withTimes(tester, plans), open);
    }
  });

  testWidgets('the largest text overflows nothing', (tester) async {
    final plans = _plans(12);
    await _pump(tester, plans, width: 360, open: 'B', textScale: 3);
    expect(tester.takeException(), isNull);
    expect(_withTimes(tester, plans), 'B');
  });
}
