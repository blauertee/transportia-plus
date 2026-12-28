import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/widgets/journey/change_sheet.dart';

import '../support/app_shell.dart';
import '../support/line_fixtures.dart';
import '../support/trip_plans_fixture.dart';

JourneyLine _line(Itinerary itinerary, {bool showsAnyway = false}) =>
    JourneyLine(
      itinerary,
      now: itinerary.startTime,
      showsAnyway: showsAnyway,
      fromName: 'Alexanderplatz',
    );

Future<void> _pump(
  WidgetTester tester,
  JourneyLine line,
  int step, {
  VoidCallback? onBackup,
  ({String label, VoidCallback onTap})? onOtherWays,
}) => pumpInAppShell(
  tester,
  ChangeSheet(
    line: line,
    step: step,
    onMap: () {},
    onBackup: onBackup,
    onOtherWays: onOtherWays,
    onAllSigns: () {},
  ),
);

void main() {
  testWidgets('a change shows what is on foot and what is to spare', (
    tester,
  ) async {
    await _pump(tester, _line(tripPlanA()), 3, onBackup: () {});
    expect(find.text('3m to change'), findsOneWidget);
    expect(find.text('1m on foot'), findsOneWidget);
    expect(find.text('2m to spare'), findsOneWidget);
    expect(find.text('Track 16 to Track 4'), findsOneWidget);
    expect(find.text('Show the way on the map'), findsOneWidget);
    expect(find.text('Backup from here'), findsOneWidget);
    expect(find.text('All signs'), findsOneWidget);
  });

  testWidgets('one with a train whose platform is not known says so', (
    tester,
  ) async {
    await _pump(tester, _line(tripPlanA()), 5);
    expect(find.textContaining('a platform isn’t known yet'), findsOneWidget);
    expect(find.text('Backup from here'), findsNothing);
  });

  testWidgets('one that got tight says how long there was', (tester) async {
    await _pump(tester, _line(tripPlanALate(1)), 3);
    expect(find.text('2m to change'), findsOneWidget);
    expect(find.text('It got shorter: 3m were planned.'), findsOneWidget);
  });

  testWidgets('one that is missed says that instead, and what else there is', (
    tester,
  ) async {
    await _pump(
      tester,
      _line(tripPlanALate(9)),
      3,
      onOtherWays: (label: 'Other ways', onTap: () {}),
    );
    expect(find.text('6m too late'), findsOneWidget);
    expect(find.text('No time to change'), findsOneWidget);
    expect(find.textContaining('which can still change'), findsOneWidget);
    expect(find.textContaining('to spare'), findsNothing);
    expect(find.text('Other ways'), findsOneWidget);
  });

  testWidgets('a walk to another station names both', (tester) async {
    final line = _line(capturedItinerary('plan_same_departure'));
    final paris = line.steps.indexWhere((s) => s.name == 'Paris-Nord');
    await _pump(tester, line, paris);
    expect(find.text('Paris-Nord to Paris Est'), findsOneWidget);
  });

  testWidgets('a scooter that is gone says so in full', (tester) async {
    final line = _line(
      capturedItinerary(
        'refresh_itinerary_rental',
        edit: (legs) => legs[1]['cancelled'] = true,
      ),
    );
    await _pump(tester, line, 1);
    expect(find.text('Shared scooter'), findsOneWidget);
    expect(
      find.text('No shared vehicle is within reach any more.'),
      findsOneWidget,
    );
  });

  for (final (what, late) in [('tight', 1), ('missed', 9)]) {
    testWidgets('the largest text overflows nothing, $what', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(tester, _line(tripPlanALate(late)), 3);
      expect(tester.takeException(), isNull);
    });
  }
}
