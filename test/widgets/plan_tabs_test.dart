import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/theme/readable_text_scaler.dart';
import 'package:transportia/utils/plan_names.dart';
import 'package:transportia/widgets/journey/line/plan_sign.dart';
import 'package:transportia/widgets/journey/plan_tabs.dart';

import '../support/long_trip_fixture.dart';
import '../support/phone_zone.dart';
import '../support/plan_tabs_support.dart';
import '../support/real_fonts.dart';
import '../support/trip_ways_fixture.dart';

final List<Itinerary> _ways = [
  timed([s5, ice597, re50]),
  timed([s5, ice91, re50]),
  timed([re1, ice597, ic2447]),
];

/// The first [count] of [_ways] as plans, and with [unsaved] one more way.
List<PlanTab> _tabs(int count, {bool unsaved = false, bool isOff = false}) {
  final plans = plansOf([for (var i = 0; i < count; i++) _ways[i % 3]]);
  final names = planNames([for (final plan in plans) plan.itinerary]);
  return [
    for (final (i, plan) in plans.indexed)
      PlanTab(
        plan: plan,
        name: names[i]!,
        journey: plan.itinerary,
        isOff: isOff,
        look: isOff ? PlanSignLook.lost : PlanSignLook.open,
      ),
    if (unsaved)
      PlanTab(
        plan: null,
        name: nameOfWay(
          timed([re1, ice597, re50]),
          beside: [for (final plan in plans) plan.itinerary],
        ),
        journey: timed([re1, ice597, re50]),
      ),
  ];
}

const _roboto = TextStyle(fontFamily: 'Roboto', fontSize: 14);

class _Did {
  final opened = <String?>[];
  final held = <String?>[];
  int saved = 0;
}

Future<_Did> _pump(
  WidgetTester tester,
  List<PlanTab> tabs, {
  int open = 0,
  double width = 900,
  TextScaler text = TextScaler.noScaling,
}) async {
  final did = _Did();
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      key: UniqueKey(),
      create: (_) => ThemeProvider(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: _roboto,
          child: MediaQuery(
            data: MediaQueryData(textScaler: text),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: width,
                child: PlanTabs(
                  tabs: tabs,
                  open: open,
                  onOpen: (plan) => did.opened.add(plan.letter),
                  onHold: (plan) => did.held.add(plan.letter),
                  onSave: () => did.saved++,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  return did;
}

Finder _tab(String letter) => find.bySemanticsLabel(RegExp('^Plan $letter, '));

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('each says its plan by letter, name and times', (tester) async {
    await _pump(tester, _tabs(2));
    expect(find.text('ICE 597 08:30'), findsOneWidget);
    expect(find.text('ICE 91 08:55'), findsOneWidget);
    expect(find.text('08:00–11:35'), findsNWidgets(2));
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Plan B, .*ICE 91 08:55, 08:00 to 11:35$'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a name that tells its train has no icon in front', (
    tester,
  ) async {
    await _pump(tester, _tabs(3));
    expect(find.byType(Icon), findsNothing);
  });

  testWidgets('a tap opens another, and the open one does nothing', (
    tester,
  ) async {
    final did = await _pump(tester, _tabs(2));
    await tester.tap(_tab('A'));
    await tester.tap(_tab('B'));
    // A short tap is told from holding on.
    await tester.pump(kLongPressTimeout);
    expect(did.opened, ['B']);
    expect(did.held, isEmpty);
  });

  testWidgets('one held answers before the finger lifts, and only once', (
    tester,
  ) async {
    for (final letter in ['A', 'B']) {
      final did = await _pump(tester, _tabs(2));
      final finger = await tester.startGesture(tester.getCenter(_tab(letter)));
      await tester.pump(kLongPressTimeout - const Duration(milliseconds: 1));
      expect(did.held, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(did.held, [letter]);
      await finger.up();
      await tester.pump(const Duration(seconds: 1));
      expect(did.held, [letter]);
      expect(did.opened, isEmpty);
    }
  });

  testWidgets('a way nobody saved says so, and a tap saves it', (tester) async {
    final did = await _pump(tester, _tabs(2, unsaved: true), open: 2);
    final tab = find.bySemanticsLabel(RegExp('^Not saved, '));
    expect(tab, findsOneWidget);
    await tester.tap(tab);
    expect(did.saved, 1);
    await tester.longPress(tab);
    expect(did.held, isEmpty);
  });

  testWidgets('one nobody gets there with is struck, and says so', (
    tester,
  ) async {
    await _pump(tester, _tabs(2, isOff: true));
    expect(find.bySemanticsLabel(RegExp('out of reach')), findsNWidgets(2));
  });

  testWidgets('more than fit scroll, the open one in view', (tester) async {
    for (final open in [0, 3, 7]) {
      await _pump(tester, _tabs(8), open: open, width: 360);
      final tab = tester.getRect(_tab(String.fromCharCode(65 + open)));
      expect(tab.left, lessThan(200), reason: '$open');
      expect(tab.left, greaterThanOrEqualTo(0), reason: '$open');
    }
  });

  testWidgets('the largest text on a small phone overflows nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      _tabs(3, unsaved: true),
      width: 360,
      text: const TextScaler.linear(3),
    );
    expect(tester.getSize(_tab('A')).height, greaterThanOrEqualTo(44));
  });

  group('at the largest text beside the buttons', () {
    usePhoneZone('Europe/Berlin');
    setUpAll(loadRealFonts);

    // 360 px without the buttons and the edges.
    const beside = 212.0;
    // Made in each test: a tab's name has the time by the phone's zone.
    List<PlanTab> fourPlans() => planTabsOf([
      for (final (i, train) in [
        'ICE 597',
        'ICE 91',
        'ICE 93',
        'ICE 95',
      ].indexed)
        longTrip(8, train: train, wait: 20 * i),
    ]).tabs;
    const largest = ReadableTextScaler(TextScaler.linear(2));

    testWidgets('the open one is in view, whichever it is', (tester) async {
      final plans = fourPlans();
      for (var open = 0; open < 4; open++) {
        await _pump(tester, plans, open: open, width: beside, text: largest);
        final row = tester.getRect(find.byType(SingleChildScrollView));
        final tab = tester.getRect(_tab('ABCD'[open]));
        expect(tab.left, greaterThanOrEqualTo(row.left - 0.5));
        expect(tab.right, lessThanOrEqualTo(row.right + 0.5));
      }
    });

    testWidgets('so it is once the row has another width, at once', (
      tester,
    ) async {
      final plans = fourPlans();
      final width = ValueNotifier<double>(336);
      addTearDown(width.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<ThemeProvider>(
          create: (_) => ThemeProvider(),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: DefaultTextStyle(
              style: _roboto,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: largest),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ValueListenableBuilder(
                    valueListenable: width,
                    builder: (_, width, _) => SizedBox(
                      width: width,
                      child: PlanTabs(
                        tabs: plans,
                        open: 2,
                        onOpen: (_) {},
                        onHold: (_) {},
                        onSave: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final room in [336.0, beside, 336.0]) {
        width.value = room;
        // The first frame, not one after it.
        await tester.pump();
        final tab = tester.getRect(_tab('C'));
        expect(tab.left, greaterThanOrEqualTo(4 - 0.5));
        expect(tab.right, lessThanOrEqualTo(room - 4 + 0.5));
      }
    });

    testWidgets('it says whether another is in sight', (tester) async {
      await _pump(tester, _tabs(2), width: beside, text: largest);
      final tabs = tester.widget<PlanTabs>(find.byType(PlanTabs));
      final context = tester.element(find.byType(PlanTabs));
      final open = tester.getSize(_tab('A')).width;
      expect(tabs.showOthersIn(context, open + 8 + 40), isTrue);
      expect(tabs.showOthersIn(context, open + 8 - 10), isFalse);
      expect(tabs.showOthersIn(context, 900), isTrue);
    });
  });
}
