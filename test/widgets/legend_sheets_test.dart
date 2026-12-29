import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_branches.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/widgets/journey/legend/back_sheet.dart';
import 'package:transportia/widgets/journey/legend/signs_sheet.dart';

import '../support/app_shell.dart';
import '../support/trip_ways_fixture.dart';

void main() {
  testWidgets('the sign of a way back says which train, and by when', (
    tester,
  ) async {
    final plans = plansOf([
      timed([s5, ice597, re50]),
      timed([re1, ice597, re50]),
    ]);
    final open = plans.first.itinerary;
    final branch = lineBranchesOf(
      JourneyLine(open, now: at(7, 0)),
      TripWays(plans, open: open, openAs: plans.first),
    ).single;
    await pumpInAppShell(
      tester,
      BackSheet(branch, onSwitch: () {}, onAllSigns: () {}),
    );
    expect(find.text('Back on ICE 597'), findsOneWidget);
    expect(find.text('With RE1 at 08:10'), findsOneWidget);
    expect(
      find.text(
        'RE1 gets to Berlin Hbf at 08:20, in time for the same ICE 597 at '
        '08:30.',
      ),
      findsOneWidget,
    );
    expect(find.text('Switch to this way'), findsOneWidget);
  });

  testWidgets('every sign has its name, at the largest text too', (
    tester,
  ) async {
    for (final text in [1.0, 2.0]) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpInAppShell(
        tester,
        SignsSheet(ride: timed([ice597]).legs.first),
      );
      expect(tester.takeException(), isNull);
      for (final name in [
        'Riding',
        'On foot',
        'Time to change',
        'Tight',
        'Another station',
        'Next',
        'Now',
        'It leaves from here',
        'It gets in here',
        'Not known yet',
        'Back on your train',
        'It carries on',
        'Backup from here',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
    }
  });
}
