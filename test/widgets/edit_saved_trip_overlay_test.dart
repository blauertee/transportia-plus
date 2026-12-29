import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/utils/plan_names.dart';
import 'package:transportia/utils/trip_plan_summary.dart';
import 'package:transportia/widgets/edit_saved_trip_overlay.dart';
import 'package:transportia/widgets/overlay_dialog.dart';
import 'package:transportia/widgets/trip_route.dart';

import '../support/app_shell.dart';
import '../support/journey_fixtures.dart';
import '../support/trip_plans_fixture.dart';
import '../support/trip_ways_fixture.dart';

TripGroup _group() {
  final a = SavedTrip.fromItinerary(
    itinerary: tripPlanA(),
    fromName: 'Alexanderplatz',
    toName: 'Augustusplatz, Leipzig',
  );
  return TripGroup.fromTrips([
    a.asPlan(group: a.id, letter: 'A'),
    for (final (plan, letter) in [(tripPlanB(), 'B'), (tripPlanC(), 'C')])
      SavedTrip.fromItinerary(
        itinerary: plan,
        fromName: 'Alexanderplatz',
        toName: 'Augustusplatz, Leipzig',
      ).asPlan(group: a.id, letter: letter),
  ]).single;
}

/// [journeys] as the plans of one trip.
TripGroup _tripOf(List<Itinerary> journeys) =>
    TripGroup.fromTrips(plansOf(journeys)).single;

/// What the dialog answered: `rename:<name>` first, then
/// `<action>:<letter>`, `delete` or `mesh`.
Future<List<String>> _open(WidgetTester tester, TripGroup group) async {
  final calls = <String>[];
  await pumpInAppShell(tester, const SizedBox.expand());
  unawaited(
    tester
        .element(find.byType(SizedBox).first)
        .open(EditSavedTripOverlay.plans(group: group))
        .then((edit) {
          if (edit?.rename case final rename?) {
            calls.add('rename:${rename.name}');
          }
          switch (edit?.action) {
            case null:
              break;
            case RemoveTrip():
              calls.add('delete');
            case ViewTripInMesh():
              calls.add('mesh');
            case PlanAction(:final kind, :final plan):
              calls.add('${kind.name}:${plan.letter}');
          }
        }),
  );
  await tester.pumpAndSettle();
  return calls;
}

void main() {
  testWidgets('says where the trip goes, as its card does', (tester) async {
    await _open(tester, _group());

    final route = tester.widget<TripRoute>(find.byType(TripRoute));
    expect(
      (route.from, route.to),
      ('Alexanderplatz', 'Augustusplatz, Leipzig'),
    );
  });

  testWidgets('a plan row opens its actions; one runs and closes the dialog', (
    tester,
  ) async {
    final calls = await _open(tester, _group());
    expect(find.text('Edit saved trip'), findsOne);

    await tester.tap(find.bySemanticsLabel(RegExp('^Plan B,')));
    await tester.pumpAndSettle();
    expect(find.text('Make it Plan A'), findsOne);

    await tester.tap(find.text('Make it Plan A'));
    await tester.pumpAndSettle();
    expect(calls, ['makeMain:B']);
    expect(find.byType(OverlayDialogCard), findsNothing);
  });

  group('each plan goes by the name on its tab,', () {
    // B and C leave at the same time for the same train.
    const s9 = Timed('s9', alexanderplatz, (8, 10), hauptbahnhof, (8, 21));

    testWidgets('in the menu and in its own sheet', (tester) async {
      final group = _tripOf([
        timed([s5, ice597, re50]),
        timed([re1, ice597, re50]),
        timed([s9, ice597, re50]),
      ]);
      final names = planNames([for (final plan in group.plans) plan.itinerary]);
      await _open(tester, group);

      for (final (i, plan) in group.plans.indexed) {
        final name = names[i]!.text;
        expect(find.text(name), findsOne);
        final row = find.bySemanticsLabel(
          'Plan ${plan.letter}, $name, ${planTimes(plan)}',
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.text('$name · ${planTimes(plan)}'), findsOne);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
    });

    testWidgets('and a line called by a number says what runs on it', (
      tester,
    ) async {
      final onward = timed([s5, ice597, tram11]).sourceJson!;
      ((onward['legs'] as List).last as Map)['mode'] = 'TRAM';
      final group = _tripOf([
        timed([s5, ice597]),
        Itinerary.fromJson(onward),
      ]);
      await _open(tester, group);

      expect(find.text('Tram 11 09:50'), findsOne);
      await tester.tap(find.text('Tram 11 09:50'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Tram 11 09:50 · '), findsOne);
    });
  });

  testWidgets('Plan A offers no "Make it Plan A"', (tester) async {
    await _open(tester, _group());
    await tester.tap(find.bySemanticsLabel(RegExp('^Plan A,')));
    await tester.pumpAndSettle();
    expect(find.text('Keep only this plan'), findsOne);
    expect(find.text('Make it Plan A'), findsNothing);
  });

  testWidgets('a name typed before a plan action is kept, not lost', (
    tester,
  ) async {
    final calls = await _open(tester, _group());
    await tester.enterText(find.byType(EditableText), 'Concert');
    await tester.tap(find.bySemanticsLabel(RegExp('^Plan C,')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(calls, ['rename:Concert', 'remove:C']);
  });

  testWidgets('removing the whole trip is the row under the actions', (
    tester,
  ) async {
    final calls = await _open(tester, _group());
    await tester.tap(find.text('Remove trip and all plans'));
    await tester.pumpAndSettle();
    expect(calls, ['delete']);
  });

  testWidgets('View in Mesh closes the sheet, then opens the Mesh', (
    tester,
  ) async {
    final calls = await _open(tester, _group());
    await tester.tap(find.text('View in Mesh'));
    await tester.pumpAndSettle();
    expect(calls, ['mesh']);
    expect(find.byType(OverlayDialogCard), findsNothing);
  });

  testWidgets('saving an unchanged name changes nothing; an emptied one goes '
      'back to the destination', (tester) async {
    var calls = await _open(tester, _group());
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    final named = TripGroup.fromTrips([
      for (final plan in _group().plans) plan.withLabel('Concert'),
    ]).single;
    calls = await _open(tester, named);
    await tester.enterText(find.byType(EditableText), '');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(calls, ['rename:null']);
  });

  testWidgets('cancel throws a typed name away', (tester) async {
    final calls = await _open(tester, _group());
    await tester.enterText(find.byType(EditableText), 'Concert');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.byType(OverlayDialogCard), findsNothing);
  });
}
