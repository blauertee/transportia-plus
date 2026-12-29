import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/theme/readable_text_scaler.dart';
import 'package:transportia/theme/ui_icons.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/place_clock.dart';
import 'package:transportia/widgets/journey/itinerary_head.dart';
import 'package:transportia/widgets/journey/itinerary_strip.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/plan_tabs.dart';

import '../support/app_shell.dart';
import '../support/long_trip_fixture.dart';
import '../support/phone_zone.dart';
import '../support/plan_tabs_support.dart';
import '../support/real_fonts.dart';

const double _narrow = 360;
const double _largest = 2;

/// The width of a bar with its icon alone.
const double _icon = 22;

Widget _buttons() => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    for (final label in ['Map', 'Mesh', 'Save'])
      ItineraryBarButton(icon: UiIcons.map, label: label, onTap: () {}),
  ],
);

/// The head of [journey], with the buttons once it is [scrolled].
Future<void> _pump(
  WidgetTester tester,
  Itinerary journey, {
  PlanTabs? tabs,
  bool scrolled = false,
  double text = 1,
  double width = _narrow,
}) async {
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(const SizedBox());
  await pumpInAppShell(
    tester,
    ReadableTextScale(
      child: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Roboto', fontSize: 14),
        child: Align(
          alignment: Alignment.topCenter,
          child: ItineraryPinned(
            line: JourneyLine(journey, now: longTripStart),
            tabs: tabs,
            actions: scrolled ? _buttons() : null,
          ),
        ),
      ),
    ),
    size: Size(width, 720),
  );
  expect(tester.takeException(), isNull);
}

Rect _strip(WidgetTester tester) => tester.getRect(find.byType(ItineraryStrip));

/// The rides on the strip.
List<double> _rides(WidgetTester tester) => [
  for (final placed
      in tester.widget<JourneyBarRow>(find.byType(JourneyBarRow)).bars)
    if (placed.bar.leg.isRide) placed.width,
];

/// Whether the strip has the whole width to itself.
bool _isApart(WidgetTester tester) {
  final strip = _strip(tester);
  final isWide = strip.left == 16 && strip.right == _narrow - 16;
  final beside = [
    ...find.byType(JourneyTime).evaluate(),
    ...find.byType(ItineraryBarButton).evaluate(),
  ].map((it) => tester.getRect(find.byElementPredicate((e) => e == it)));
  return isWide && beside.every((rect) => rect.bottom <= strip.top + 0.5);
}

/// What a screen reader comes to, one after the other.
List<String> _spoken(WidgetTester tester) {
  final said = <String>[];
  void visit(SemanticsNode node) {
    if (node.label.isNotEmpty) said.add(node.label);
    node
        .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
        .forEach(visit);
  }

  visit(tester.binding.rootElement!.renderObject!.debugSemantics!);
  return said;
}

void main() {
  usePhoneZoneHere('Europe/Berlin');
  setUpAll(loadRealFonts);

  testWidgets('at normal text the strip leaves its row from ten rides on, and '
      'from five beside the buttons', (tester) async {
    for (final (rides, scrolled, isApart) in [
      (1, false, false),
      (4, false, false),
      (9, false, false),
      (10, false, true),
      (4, true, false),
      (5, true, true),
    ]) {
      await _pump(tester, longTrip(rides), scrolled: scrolled);
      expect(_isApart(tester), isApart, reason: '$rides, scrolled: $scrolled');
    }
  });

  testWidgets('walks count until they are left out beside the buttons', (
    tester,
  ) async {
    final journey = longTrip(8, walks: [6, 7, 8]);
    await _pump(tester, journey);
    expect(_isApart(tester), isTrue);
    await _pump(tester, longTrip(4, walks: [6, 7, 8]), scrolled: true);
    expect(_isApart(tester), isFalse);
  });

  testWidgets('beside the plans’ tabs it leaves the row from eight rides on', (
    tester,
  ) async {
    for (final (rides, isApart) in [(7, false), (8, true)]) {
      final journey = longTrip(rides);
      final tabs = planTabsOf([journey, longTrip(rides, train: 'ICE 91')]);
      await _pump(tester, journey, tabs: tabs, scrolled: true);
      expect(_isApart(tester), isApart, reason: '$rides rides');
      // Under the tabs alone it has the whole width anyway.
      await _pump(tester, journey, tabs: tabs);
      expect(_isApart(tester), isTrue);
    }
  });

  testWidgets('at the largest text every ride keeps its icon, and the long one '
      'is longer', (tester) async {
    for (final rides in [1, 4, 7, 10]) {
      for (final scrolled in [false, true]) {
        await _pump(
          tester,
          longTrip(rides),
          scrolled: scrolled,
          text: _largest,
        );
        final reason = '$rides rides, scrolled: $scrolled';
        expect(_isApart(tester), isTrue, reason: reason);
        final widths = _rides(tester);
        expect(widths, hasLength(rides), reason: reason);
        expect(
          widths,
          everyElement(greaterThanOrEqualTo(_icon - 0.01)),
          reason: reason,
        );
        if (rides == 1) continue;
        final others = [...widths]..removeAt(1);
        expect(others, everyElement(lessThan(widths[1] - 8)), reason: reason);
      }
    }
  });

  testWidgets('a trip of forty rides still has them all', (tester) async {
    for (final scrolled in [false, true]) {
      await _pump(tester, longTrip(40), scrolled: scrolled, text: _largest);
      expect(_rides(tester), hasLength(40));
    }
  });

  testWidgets('the buttons are big enough for a finger, and nothing lies on '
      'another', (tester) async {
    final journey = longTrip(8);
    final tabs = planTabsOf([journey, longTrip(8, train: 'ICE 91')]);
    for (final text in [1.0, 1.3, _largest]) {
      for (final width in [320.0, _narrow]) {
        for (final tabs in [null, tabs]) {
          await _pump(
            tester,
            journey,
            tabs: tabs,
            scrolled: true,
            text: text,
            width: width,
          );
          final buttons = [
            for (var i = 0; i < 3; i++)
              tester.getRect(find.byType(ItineraryBarButton).at(i)),
          ];
          final others = [
            _strip(tester),
            if (tabs != null) tester.getRect(find.byType(PlanTabs)),
            for (final it in find.byType(JourneyTime).evaluate())
              tester.getRect(find.byElementPredicate((e) => e == it)),
          ];
          for (final button in buttons) {
            expect(button.width, greaterThanOrEqualTo(44));
            expect(button.height, greaterThanOrEqualTo(44));
            expect(button.right, lessThanOrEqualTo(width));
            for (final other in others) {
              expect(
                button.deflate(0.1).overlaps(other),
                isFalse,
                reason: '$text at $width',
              );
            }
          }
          if (tabs == null) continue;
          expect(
            tester.getSize(find.bySemanticsLabel(RegExp('^Plan A, '))).height,
            greaterThanOrEqualTo(44),
          );
        }
      }
    }
  });

  testWidgets('tabs too wide to share a row have one of their own', (
    tester,
  ) async {
    final journey = longTrip(8, train: 'ICE 1597');
    final tabs = planTabsOf([journey, longTrip(8, train: 'ICE 1091')]);
    await _pump(tester, journey, tabs: tabs, scrolled: true, text: _largest);
    final row = tester.getRect(find.byType(PlanTabs));
    expect(row.width, _narrow - 24);
    expect(
      tester.getRect(find.byType(ItineraryBarButton).first).bottom,
      lessThanOrEqualTo(row.top),
    );
    expect(find.text('Sat 1 Jun'), findsOneWidget);
    // At normal text there is room.
    await _pump(tester, journey, tabs: tabs, scrolled: true);
    expect(find.text('Sat 1 Jun'), findsNothing);
  });

  testWidgets('with a zone behind its time the open tab is in view too, and '
      'another beside it where it leaves the room', (tester) async {
    // A phone at home elsewhere: the names say "08:11 GMT+2".
    debugPhoneZone = 'Europe/London';
    final journeys = [
      for (final (i, train) in [
        'ICE 597',
        'ICE 91',
        'ICE 93',
        'ICE 95',
      ].indexed)
        longTrip(8, train: train, wait: 20 * i),
    ];
    expect(
      planTabsOf(journeys).tabs.map((tab) => tab.name.text),
      everyElement(contains('GMT+2')),
    );
    for (final text in [1.0, 1.3, _largest]) {
      for (var open = 0; open < 4; open++) {
        await _pump(
          tester,
          journeys[open],
          tabs: planTabsOf(journeys, open: open),
          scrolled: true,
          text: text,
        );
        final row = tester.getRect(
          find.descendant(
            of: find.byType(PlanTabs),
            matching: find.byType(SingleChildScrollView),
          ),
        );
        final tabs = [
          for (final letter in ['A', 'B', 'C', 'D'])
            tester.getRect(find.bySemanticsLabel(RegExp('^Plan $letter, '))),
        ];
        final reason = 'Plan ${'ABCD'[open]} at $text';
        final seen = [for (final tab in tabs) row.intersect(tab).width];
        expect(seen[open], closeTo(tabs[open].width, 0.5), reason: reason);
        // At the largest text one tab fills the whole row.
        final isFull = row.width - tabs[open].width < 20;
        if (text == _largest && isFull) continue;
        seen.removeAt(open);
        expect(seen, contains(greaterThanOrEqualTo(20)), reason: reason);
      }
    }
  });

  testWidgets('it is read from the times to the rides', (tester) async {
    final handle = tester.ensureSemantics();
    const rides = 'S0, ICE 597, S2, S3, S4, S5, S6';
    await _pump(tester, longTrip(7), text: _largest);
    expect(_spoken(tester), ['08:00', '10:21', rides]);
    await _pump(tester, longTrip(7), text: _largest, scrolled: true);
    expect(_spoken(tester), [
      '08:00',
      'to',
      '10:21',
      'Map',
      'Mesh',
      'Save',
      rides,
    ]);
    handle.dispose();
  });
}
