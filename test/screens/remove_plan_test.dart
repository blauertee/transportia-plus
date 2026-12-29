import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/saved_trips_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/widgets/journey/remove_plan_sheet.dart';
import 'package:transportia/widgets/plan_actions_sheet.dart';
import 'package:transportia/widgets/saved_trip_card.dart';

import '../support/fake_planner.dart';
import '../support/trip_ways_fixture.dart';

/// Removing a plan from each place that offers it, with what it alone has: a
/// way to a train others ride too, and a way on from it.

final _a = timed([s5, ice597, re50]);
final _b = timed([re1, ice597, ic2447]);

final _dayBefore = at(8, 0).subtract(const Duration(days: 1));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The toast is registered with oktoast for a day; run the clock past it.
Future<void> _letToastExpire(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(days: 2));
  await tester.pump();
}

/// [journeys] as the plans A, B, C… of one trip.
Future<void> _save(List<Itinerary> journeys) async {
  final a = SavedTrip.fromItinerary(itinerary: journeys.first);
  await SavedTripsService.saveTrip(a);
  for (final plan in journeys.skip(1)) {
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: plan),
      into: a.group,
    );
  }
}

List<SavedTrip> get _plans =>
    [...SavedTripsService.savedTripsListenable.value]
      ..sort(TripGroup.compareLetters);

/// Every plan as it is in storage.
Future<List<String>> _stored() async {
  final plans = await SavedTripsService.getSavedTrips();
  return [for (final plan in plans) jsonEncode(plan.toJson())]..sort();
}

/// "A S5 ICE 597 RE50" for each plan.
List<String> get _said => [
  for (final plan in _plans) '${plan.letter ?? '-'} ${ridesIn(plan.itinerary)}',
];

Future<void> _show(WidgetTester tester, Widget home, {Size? size}) async {
  tester.view.physicalSize = size ?? const Size(400, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    OKToast(
      child: ChangeNotifierProvider<ThemeProvider>(
        create: (_) => ThemeProvider(),
        child: CupertinoApp(home: home),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _openPlan(WidgetTester tester, String letter) async {
  final plan = _plans.firstWhere((plan) => plan.letter == letter);
  await _show(tester, const Text('home'));
  unawaited(
    tester
        .element(find.text('home'))
        .open(
          ItineraryDetailScreen(
            itinerary: plan.itinerary,
            savedTrip: plan,
            now: _dayBefore,
          ),
        ),
  );
  await _settle(tester);
}

Finder _tab(String letter) =>
    find.bySemanticsLabel(RegExp('^Plan $letter, .* to \\d\\d:\\d\\d'));

final _question = find.byType(RemovePlanSheet);

/// A card of the question, by what a screen reader says of it.
Finder _card(String ride) => find.bySemanticsLabel(RegExp('^Remove $ride, '));

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what);
  await tester.tap(what);
  await _settle(tester);
}

/// Each place a plan is removed from: how it is opened, and what is done there
/// up to where the app asks or removes the plan.
typedef _Way = ({
  Future<void> Function(WidgetTester, String letter) open,
  Future<void> Function(WidgetTester, String letter) remove,
});

final Map<String, _Way> _ways = {
  'its tab': (
    open: _openPlan,
    remove: (tester, letter) async {
      await tester.longPress(_tab(letter));
      await _settle(tester);
      await _removeInSheet(tester);
    },
  ),
  'its bookmark': (
    open: _openPlan,
    remove: (tester, _) =>
        _tap(tester, find.bySemanticsLabel('Saved, tap to remove')),
  ),
  'the trip’s sheet': (
    open: _openSavedTrips,
    remove: (tester, letter) async {
      await _tap(tester, find.bySemanticsLabel('Manage this trip'));
      await _tap(tester, find.bySemanticsLabel(RegExp('^Plan $letter, .* – ')));
      await _removeInSheet(tester);
    },
  ),
  'the bin': (
    open: _openSavedTrips,
    remove: (tester, letter) async {
      final row = find.descendant(
        of: find.byType(SavedTripCard),
        matching: find.text(letter),
      );
      final gesture = await tester.startGesture(tester.getCenter(row));
      await tester.pump(const Duration(milliseconds: 450));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.text('Drag here to remove')));
      await tester.pump();
      await gesture.up();
      await _settle(tester);
    },
  ),
};

Future<void> _openSavedTrips(WidgetTester tester, String letter) =>
    _show(tester, SavedTripsScreen(now: _dayBefore));

Future<void> _removeInSheet(WidgetTester tester) => _tap(
  tester,
  find.descendant(
    of: find.byType(PlanActionsSheet),
    matching: find.text('Remove'),
  ),
);

/// Opens Plan [letter] and removes it, as far as the app asks. The answer is
/// what was stored before: opening a plan checks it.
Future<List<String>> _remove(
  WidgetTester tester,
  String place,
  String letter,
) async {
  final way = _ways[place]!;
  await way.open(tester, letter);
  final before = await _stored();
  await way.remove(tester, letter);
  return before;
}

/// The plan the itinerary shows; null in Saved trips.
SavedTrip? _onScreen(WidgetTester tester) => tester
    .widgetList<ItineraryDetailScreen>(find.byType(ItineraryDetailScreen))
    .firstOrNull
    ?.savedTrip;

void main() {
  void answerWith(TransitousClient client) =>
      TransitousClient.instance = client;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.forgetLoaded();
    answerWith(plannerClient([_a, _b]));
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  for (final place in _ways.keys) {
    group('by $place', () {
      testWidgets('one part goes, the other stays, and Undo', (tester) async {
        await _save([_a, _b]);
        final before = await _remove(tester, place, 'B');
        expect(_question, findsOneWidget);
        expect(await _stored(), before);

        await _tap(tester, _card('RE1'));
        expect(_question, findsNothing);
        expect(_said, ['A S5 ICE 597 RE50', 'B S5 ICE 597 IC 2447']);
        // Its share link works in other apps.
        expect(_plans.last.itinerary.id, 'planned');
        expect(find.text('RE1 08:10 removed'), findsOneWidget);
        final shown = _onScreen(tester);
        if (shown != null) {
          expect(shown.letter, 'A');
          expect(_tab('A'), findsOneWidget);
          expect(_tab('B'), findsOneWidget);
        }

        await tester.tap(find.text('Undo'));
        await _settle(tester);
        expect(await _stored(), before);
        expect(_onScreen(tester)?.id, shown?.id);
        await _letToastExpire(tester);
      });

      testWidgets('all of it goes', (tester) async {
        await _save([_a, _b]);
        final before = await _remove(tester, place, 'B');
        await _tap(tester, find.text('Remove both'));

        expect(_said, ['- S5 ICE 597 RE50']);
        expect(find.text('Plan B removed'), findsOneWidget);
        final shown = _onScreen(tester);
        if (shown != null) expect(shown.id, _plans.single.id);

        await tester.tap(find.text('Undo'));
        await _settle(tester);
        expect(await _stored(), before);
        await _letToastExpire(tester);
      });

      testWidgets('nothing does, going back from the question', (tester) async {
        await _save([_a, _b]);
        final before = await _remove(tester, place, 'B');
        await _tap(tester, find.bySemanticsLabel('Close'));

        expect(_question, findsNothing);
        expect(await _stored(), before);
        expect(find.text('Undo'), findsNothing);
        expect(_onScreen(tester)?.letter, anyOf(isNull, 'B'));
      });

      testWidgets('with one part of its own it goes at once', (tester) async {
        await _save([
          _a,
          _b,
          timed([re1, ice597, re50]),
        ]);
        final before = await _remove(tester, place, 'B');

        expect(_question, findsNothing);
        expect(_said, ['A S5 ICE 597 RE50', 'C RE1 ICE 597 RE50']);
        expect(find.text('Plan B removed'), findsOneWidget);
        await tester.tap(find.text('Undo'));
        await _settle(tester);
        expect(await _stored(), before);
        await _letToastExpire(tester);
      });
    });
  }

  testWidgets('a part of Plan A goes, and it stays Plan A', (tester) async {
    await _save([_a, _b]);
    final before = await _remove(tester, 'its bookmark', 'A');
    await _tap(tester, _card('RE50'));

    expect(_said, ['A S5 ICE 597 IC 2447', 'B RE1 ICE 597 IC 2447']);
    expect(find.text('RE50 09:55 removed'), findsOneWidget);
    expect(_onScreen(tester)!.id, _plans.first.id);

    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(await _stored(), before);
    await _letToastExpire(tester);
  });

  testWidgets('removed from the tab of another, that stays on screen', (
    tester,
  ) async {
    await _save([_a, _b]);
    await _openPlan(tester, 'A');
    await tester.longPress(_tab('B'));
    await _settle(tester);
    await _removeInSheet(tester);
    await _tap(tester, _card('IC 2447'));
    expect(_said, ['A S5 ICE 597 RE50', 'B RE1 ICE 597 RE50']);
    expect(_onScreen(tester)!.letter, 'A');
    await _letToastExpire(tester);
  });

  testWidgets('without a connection a part goes all the same, and comes back', (
    tester,
  ) async {
    answerWith(
      TransitousClient(
        httpClient: MockClient(
          (_) async => throw http.ClientException('offline'),
        ),
      ),
    );
    await _save([_a, _b]);
    final before = await _remove(tester, 'its tab', 'B');
    await _tap(tester, _card('IC 2447'));

    expect(_said, ['A S5 ICE 597 RE50', 'B RE1 ICE 597 RE50']);
    // With the walk at every change. Its id comes when it is shared.
    expect(_plans.last.itinerary.hasBareChange, isFalse);
    expect(_plans.last.itinerary.id, isNull);
    await tester.tap(find.text('Undo'));
    await _settle(tester);
    expect(await _stored(), before);
    await _letToastExpire(tester);
  });

  testWidgets('what the planner turns down changes nothing, and is said', (
    tester,
  ) async {
    answerWith(
      TransitousClient(
        httpClient: MockClient((_) async => http.Response('{}', 400)),
      ),
    );
    await _save([_a, _b]);
    final before = await _remove(tester, 'its tab', 'B');
    await _tap(tester, _card('RE1'));

    expect(await _stored(), before);
    expect(
      find.textContaining('RE1 08:10 can’t be removed by itself: '),
      findsOneWidget,
    );
    expect(_onScreen(tester)!.letter, 'B');
    await _letToastExpire(tester);
  });

  testWidgets('what is left is never taken from another trip', (tester) async {
    await _save([_a, _b]);
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: timed([s5, ice597, ic2447])),
    );
    final before = await _remove(tester, 'its tab', 'B');
    await _tap(tester, _card('RE1'));

    expect(await _stored(), before);
    expect(find.textContaining('saved as another trip'), findsOneWidget);
    await _letToastExpire(tester);
  });

  testWidgets('the rider’s name for the trip stays on the plan', (
    tester,
  ) async {
    await _save([_a, _b]);
    await SavedTripsService.renameTrip(_plans.first.id, 'Holiday');
    await _remove(tester, 'its tab', 'B');
    await _tap(tester, _card('RE1'));
    expect(_plans.map((plan) => plan.label), ['Holiday', 'Holiday']);
    await _letToastExpire(tester);
  });
}
