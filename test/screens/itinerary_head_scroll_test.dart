import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/theme/readable_text_scaler.dart';
import 'package:transportia/widgets/journey/itinerary_head.dart';
import 'package:transportia/widgets/journey/line/journey_line_view.dart';
import 'package:transportia/widgets/journey/plan_tabs.dart';

import '../support/long_trip_fixture.dart';
import '../support/phone_zone.dart';
import '../support/real_fonts.dart';

const Size _phone = Size(360, 720);

/// The least of a tab that shows there is another plan.
const double _inSight = 20;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// [plans] as one trip, or one alone as a search result, the [letter]ed on
/// screen.
Future<void> _open(
  WidgetTester tester,
  List<Itinerary> plans, {
  String letter = 'A',
  double text = 1,
  Size size = _phone,
  Duration into = const Duration(minutes: -20),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SavedTrip? open;
  if (plans.length > 1) {
    final first = SavedTrip.fromItinerary(itinerary: plans.first);
    await SavedTripsService.saveTrip(first);
    for (final plan in plans.skip(1)) {
      await SavedTripsService.saveTrip(
        SavedTrip.fromItinerary(itinerary: plan),
        into: first.group,
      );
    }
    open = (await SavedTripsService.getSavedTrips()).firstWhere(
      (plan) => plan.letter == letter,
    );
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: CupertinoApp(
        theme: const CupertinoThemeData(
          textTheme: CupertinoTextThemeData(
            textStyle: TextStyle(fontFamily: 'Roboto', fontSize: 14),
          ),
        ),
        builder: (_, child) => ReadableTextScale(child: child!),
        home: const Text('home'),
      ),
    ),
  );
  unawaited(
    tester
        .element(find.text('home'))
        .open(
          ItineraryDetailScreen(
            itinerary: open?.itinerary ?? plans.single,
            savedTrip: open,
            now: longTripStart.add(into),
          ),
        ),
  );
  await _settle(tester);
}

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    )
    .position;

double _barHeight(WidgetTester tester) =>
    tester.getSize(find.byType(ItineraryBar, skipOffstage: false).first).height;

/// Whether the head has the buttons, as it does once the bar is gone.
bool _hasButtons(WidgetTester tester) =>
    tester.widget<ItineraryPinned>(find.byType(ItineraryPinned)).actions !=
    null;

double _lineTop(WidgetTester tester) =>
    tester.getTopLeft(find.byType(JourneyLineView)).dy;

Finder _tab(String letter) => find.bySemanticsLabel(RegExp('^Plan $letter, '));

/// What is in sight of [letter]'s tab in the row the tabs scroll in.
double _seen(WidgetTester tester, String letter) {
  final row = tester.getRect(
    find.descendant(
      of: find.byType(PlanTabs),
      matching: find.byType(SingleChildScrollView),
    ),
  );
  final seen = row.intersect(tester.getRect(_tab(letter)));
  return seen.width;
}

void _expectInFull(WidgetTester tester, String letter) => expect(
  _seen(tester, letter),
  closeTo(tester.getSize(_tab(letter)).width, 0.5),
  reason: 'Plan $letter',
);

List<Itinerary> _fourPlans({int late = 0}) => [
  longTrip(8, late: late),
  longTrip(8, train: 'ICE 91', wait: 20, late: late),
  longTrip(8, train: 'ICE 93', wait: 40, late: late),
  longTrip(8, train: 'ICE 95', wait: 60, late: late),
];

void main() {
  usePhoneZoneHere('Europe/Berlin');
  setUpAll(loadRealFonts);

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.forgetLoaded();
    SavedTripsService.savedTripsListenable.value = const [];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => throw http.ClientException('offline'),
      ),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  testWidgets('the page stays where it is as the head takes the buttons in and '
      'gives them back', (tester) async {
    for (final text in [1.0, 2.0]) {
      for (final plans in [
        [longTrip(8)],
        _fourPlans(),
      ]) {
        SavedTripsService.savedTripsListenable.value = const [];
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.empty();
        SavedTripsService.forgetLoaded();
        await _open(tester, plans, text: text);
        final position = _position(tester);
        final bar = _barHeight(tester);
        final length = position.maxScrollExtent;
        position.jumpTo(0);
        await tester.pump();
        final top = _lineTop(tester);
        for (final to in [
          for (var to = bar - 4; to <= bar + 4; to++) to,
          for (var to = bar + 4; to >= bar - 4; to--) to,
        ]) {
          position.jumpTo(to);
          for (var frame = 0; frame < 3; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            expect(_hasButtons(tester), to >= bar, reason: '$to of $bar');
            expect(_lineTop(tester), closeTo(top - to, 0.01));
            expect(position.pixels, to);
            expect(position.maxScrollExtent, closeTo(length, 0.01));
          }
        }
      }
    }
  });

  testWidgets('a page of any length comes to rest in one state', (
    tester,
  ) async {
    const low = Size(360, 400);
    await _open(tester, [longTrip(1)], text: 2, size: low);
    final bar = _barHeight(tester);
    final page = _position(tester).maxScrollExtent + low.height;
    for (final by in [1.0, bar - 1, bar, bar + 1, bar + 10, bar + 40]) {
      // As high a screen as lets it scroll that far.
      tester.view.physicalSize = Size(low.width, page - by);
      await _settle(tester);
      final position = _position(tester);
      expect(position.maxScrollExtent, closeTo(by, 0.01));

      // Pulled past its end, and let go.
      final finger = await tester.startGesture(const Offset(180, 300));
      for (var i = 0; i < 20; i++) {
        await finger.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
        if (by < bar) expect(_hasButtons(tester), isFalse, reason: '$by');
      }
      expect(position.pixels, greaterThan(by));
      await finger.up();
      final states = <bool>{};
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        states.add(_hasButtons(tester));
      }
      expect(states, {by >= bar}, reason: '$by of $bar');
      expect(position.pixels, closeTo(by, 0.5));

      // And back to the top.
      position.jumpTo(0);
      await tester.pump();
      expect(_hasButtons(tester), isFalse);
    }
  });

  testWidgets('opened on the way, the head never lies on where it opens', (
    tester,
  ) async {
    for (final text in [1.0, 2.0]) {
      for (var into = 0; into <= 100; into += 10) {
        await _open(
          tester,
          [longTrip(8)],
          text: text,
          into: Duration(minutes: into),
        );
        final view = tester.state<JourneyLineViewState>(
          find.byType(JourneyLineView),
        );
        final step = view.widget.line.openingStep;
        final top = step == null ? null : view.topOf(step);
        if (top == null) continue;
        expect(
          top,
          greaterThanOrEqualTo(
            tester.getBottomLeft(find.byType(ItineraryPinned)).dy - 0.5,
          ),
          reason: '$into minutes in, text $text',
        );
        final offset = _position(tester).pixels;
        expect(_hasButtons(tester), offset >= _barHeight(tester));
        // The bar on top is there in full or not at all.
        expect(offset == 0 || _hasButtons(tester), isTrue);
      }
    }
  });

  testWidgets('thrown past the change it glides on', (tester) async {
    await _open(tester, [longTrip(8)], text: 2);
    final position = _position(tester);
    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -60),
      900,
    );
    var last = position.pixels;
    while (position.isScrollingNotifier.value) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(position.pixels, greaterThanOrEqualTo(last - 0.01));
      last = position.pixels;
    }
    expect(last, greaterThan(_barHeight(tester)));
    expect(_hasButtons(tester), isTrue);
  });

  for (final text in [1.0, 1.3, 2.0]) {
    testWidgets('the open plan’s tab is in view, whichever it is, scrolled or '
        'not, at ${(text * 100).round()}%', (tester) async {
      for (final letter in ['A', 'B', 'C', 'D']) {
        SavedTripsService.savedTripsListenable.value = const [];
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.empty();
        SavedTripsService.forgetLoaded();
        await _open(tester, _fourPlans(), letter: letter, text: text);
        final position = _position(tester);
        for (final to in [0.0, 300.0, 0.0, 300.0]) {
          position.jumpTo(to);
          await tester.pump();
          await tester.pump();
          expect(_hasButtons(tester), to > 0);
          _expectInFull(tester, letter);
          final others = ['A', 'B', 'C', 'D']..remove(letter);
          expect(
            others.where((it) => _seen(tester, it) >= _inSight),
            isNotEmpty,
            reason: 'beside Plan $letter at $to',
          );
        }
      }
    });
  }

  testWidgets('switching plans on a scrolled page brings the new tab into '
      'view', (tester) async {
    await _open(tester, _fourPlans(), text: 2);
    _position(tester).jumpTo(300);
    await _settle(tester);
    for (final letter in ['B', 'C', 'D', 'C']) {
      final tab = _tab(letter);
      await Scrollable.ensureVisible(tester.element(tab), alignment: 0.5);
      await tester.pump();
      await tester.tap(tab);
      await _settle(tester);
      expect(
        tester
            .widget<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
            .savedTrip
            ?.letter,
        letter,
      );
      _position(tester).jumpTo(300);
      await tester.pump();
      _expectInFull(tester, letter);
    }
  });

  testWidgets('after a missed change another plan is in sight on a scrolled '
      'page', (tester) async {
    await _open(
      tester,
      _fourPlans(late: 9),
      text: 2,
      into: const Duration(minutes: 16),
    );
    _position(tester).jumpTo(300);
    await _settle(tester);
    expect(_hasButtons(tester), isTrue);
    _expectInFull(tester, 'A');
    expect(_seen(tester, 'B'), greaterThanOrEqualTo(_inSight));
  });
}
