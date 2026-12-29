import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/utils/plan_parts.dart';
import 'package:transportia/widgets/journey/remove_plan_sheet.dart';

import '../support/app_shell.dart';
import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/phone_zone.dart';
import '../support/readable_text.dart';
import '../support/real_fonts.dart';
import '../support/trip_ways_fixture.dart';

final _a = timed([s5, ice597, re50]);
final _b = timed([re1, ice597, ic2447]);

/// Opens the question about plan number [index] of [journeys]. The list gets
/// what is answered, null for going back.
Future<(PlanRemoval, List<PlanRemovalAnswer?>)> _ask(
  WidgetTester tester,
  List<Itinerary> journeys, {
  int index = 1,
  Size size = const Size(400, 860),
}) async {
  final plans = plansOf(journeys);
  final removal = PlanRemoval.of(plans, plans[index]);
  await pumpInAppShell(tester, const SizedBox.expand(), size: size);
  final answers = <PlanRemovalAnswer?>[];
  unawaited(
    tester
        .element(find.byType(SizedBox).first)
        .open(RemovePlanSheet(removal))
        .then(answers.add),
  );
  await tester.pumpAndSettle();
  return (removal, answers);
}

Finder _card(String ride) => find.bySemanticsLabel(RegExp('^Remove $ride, '));

/// Every opacity over [what], put together.
double _opacityOf(WidgetTester tester, Finder what) => tester
    .widgetList<Opacity>(
      find.ancestor(of: what, matching: find.byType(Opacity)),
    )
    .fold(1, (all, it) => all * it.opacity);

const _phones = [
  (size: Size(400, 860), text: 1.0),
  (size: Size(360, 860), text: 2.0),
];

void main() {
  usePhoneZoneHere('Europe/Berlin');
  setUpAll(loadRealFonts);

  testWidgets('each card answers with its part, and the last row with all', (
    tester,
  ) async {
    for (final (what, part) in [('RE1', 0), ('IC 2447', 1)]) {
      final (removal, answers) = await _ask(tester, [_a, _b]);
      await tester.tap(_card(what));
      await tester.pumpAndSettle();
      expect((answers.single! as PartGoes).part, same(removal.parts[part]));
    }
    final (_, answers) = await _ask(tester, [_a, _b]);
    await tester.tap(find.text('Remove both'));
    await tester.pumpAndSettle();
    expect(answers.single, isA<WholePlanGoes>());
  });

  testWidgets('going back answers nothing', (tester) async {
    final (_, answers) = await _ask(tester, [_a, _b]);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(answers, [null]);
  });

  testWidgets('a card is one button to a screen reader, and what stays is '
      'plain text', (tester) async {
    final semantics = tester.ensureSemantics();
    await _ask(tester, [
      _a,
      _b,
      timed([s7, ice597, re50]),
    ]);

    for (final label in [
      'Remove RE1, 08:10, Plan B',
      'Remove IC 2447, 10:15, there at 11:45, 10 min later, Plan B',
    ]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        containsSemantics(label: label, isButton: true, hasTapAction: true),
      );
    }
    for (final label in [
      'S5, 08:00',
      'S7, 08:05, Plan C',
      'ICE 597, 08:30',
      'RE50, 09:55',
    ]) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        containsSemantics(label: label, isButton: false, hasTapAction: false),
      );
    }
    // Nothing on a card is said a second time.
    expect(find.bySemanticsLabel('RE1'), findsNothing);
    expect(find.bySemanticsLabel('Remove'), findsNothing);
    semantics.dispose();
  });

  testWidgets('under a finger, what it is on fades and nothing else', (
    tester,
  ) async {
    await _ask(tester, [_a, _b]);
    final (re1, ic) = (find.text('RE1'), find.text('IC 2447'));
    var gesture = await tester.startGesture(tester.getCenter(_card('RE1')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_opacityOf(tester, re1), lessThan(1));
    expect(_opacityOf(tester, ic), 1);
    expect(_opacityOf(tester, find.text('S5')), 1);
    await gesture.moveBy(const Offset(0, 60));
    await gesture.up();
    await tester.pumpAndSettle();
    // Slid away, it stays, and so does the question.
    expect(find.byType(RemovePlanSheet), findsOneWidget);
    expect(_opacityOf(tester, re1), 1);

    gesture = await tester.startGesture(
      tester.getCenter(find.text('Remove both')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(_opacityOf(tester, re1), lessThan(1));
    expect(_opacityOf(tester, ic), lessThan(1));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a part that only walks has no card, and goes with all', (
    tester,
  ) async {
    await _ask(tester, [
      _a,
      timed([ice597, ic2447], start: alexanderplatz),
    ]);
    expect(find.bySemanticsLabel(RegExp('^Remove .* walk')), findsNothing);
    expect(_card('IC 2447'), findsOneWidget);
    expect(find.bySemanticsLabel('5 min walk, Plan B'), findsOneWidget);
    expect(find.text('Remove both'), findsOneWidget);
  });

  testWidgets('a way on past where the others end says where it goes', (
    tester,
  ) async {
    await _ask(tester, [
      timed([s5, ice597]),
      _b,
    ]);
    expect(_card('IC 2447'), findsOneWidget);
    // Where the line would go on, there is nothing.
    expect(find.text('RE50'), findsNothing);
    expect(find.text('Leipzig Hbf'), findsOneWidget);
    expect(find.text('Dresden Hbf'), findsOneWidget);
    expect(find.text('11:45'), findsNothing);
  });

  for (final phone in _phones) {
    group('text at ${phone.text} on ${phone.size.width} px:', () {
      Future<void> ask(WidgetTester tester, List<Itinerary> journeys) async {
        tester.platformDispatcher.textScaleFactorTestValue = phone.text;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _ask(tester, journeys, size: phone.size);
      }

      testWidgets('all of it can be read and tapped', (tester) async {
        await ask(tester, [_a, _b]);
        expect(tester.takeException(), isNull);
        expectReadableText(tester);
        for (final what in ['RE1', 'IC 2447']) {
          final size = tester.getSize(_card(what));
          expect(size.height, greaterThanOrEqualTo(44));
          expect(size.width, greaterThanOrEqualTo(44));
        }
      });

      testWidgets('removing all stays in view, however long the trip', (
        tester,
      ) async {
        const ice12 = Timed('ice 12', dresden, (12, 0), erfurt, (13, 55));
        const rb3 = Timed('rb3', erfurt, (14, 10), leipzig, (15, 40));
        const re7 = Timed('re7', erfurt, (14, 20), leipzig, (15, 45));
        await ask(tester, [
          timed([s5, ice597, re50, ice12, rb3]),
          timed([re1, ice597, ic2447, ice12, re7]),
        ]);
        expect(tester.takeException(), isNull);
        final all = tester.getRect(find.text('Remove all 3'));
        expect(all.bottom, lessThan(phone.size.height));
        // The last card is a scroll away.
        await tester.ensureVisible(_card('RE7'));
        await tester.pumpAndSettle();
        expect(tester.getRect(_card('RE7')).bottom, lessThan(all.top));
      });
    });
  }
}
