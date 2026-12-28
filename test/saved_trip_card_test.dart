import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/theme/app_colors.dart';
import 'package:transportia/theme/text_formats.dart';
import 'package:transportia/utils/journey_colors.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/utils/journey_bars.dart';
import 'package:transportia/widgets/group_heading.dart';
import 'package:transportia/widgets/journey/journey_bars.dart';
import 'package:transportia/widgets/journey/place_pin.dart';
import 'package:transportia/widgets/plan_letter_tag.dart';
import 'package:transportia/widgets/saved_trip_card.dart';
import 'package:transportia/widgets/trip_route.dart';

import 'support/app_shell.dart';
import 'support/evening_plans_fixture.dart';
import 'support/phone_zone.dart';
import 'support/plan_fixtures.dart';
import 'support/shared_train_plans_fixture.dart';
import 'support/trip_plans_fixture.dart';
import 'support/trip_ways_fixture.dart' as ways;

SavedTrip _trip({required DateTime departure, String? label}) {
  return SavedTrip.fromItinerary(
    itinerary: Itinerary.fromJson(planItineraryJson(departure: departure)),
    timeSelection: TimeSelection(dateTime: departure, isArriveBy: false),
    label: label,
  );
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double? width,
  double textScale = 1,
}) {
  return tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

/// [trip] saved on its own.
TripGroup _alone(SavedTrip trip) => TripGroup.fromTrips([trip]).single;

/// [plans] as one trip, lettered A, B, C… in order.
TripGroup _plans(List<Itinerary> plans) {
  final a = SavedTrip.fromItinerary(itinerary: plans.first);
  return TripGroup.fromTrips([
    for (final (i, plan) in plans.indexed)
      (i == 0 ? a : SavedTrip.fromItinerary(itinerary: plan)).asPlan(
        group: a.id,
        letter: String.fromCharCode('A'.codeUnitAt(0) + i),
      ),
  ]).single;
}

/// The [row]th row of bars on the card, Plan A's first.
JourneyBarRow _row(WidgetTester tester, int row) =>
    tester.widgetList<JourneyBarRow>(find.byType(JourneyBarRow)).elementAt(row);

/// The bar of the ride [name] in [row], whether or not it has room to say so.
PlacedBar _bar(JourneyBarRow row, String name) =>
    row.bars.singleWhere((placed) => placed.bar.leg.displayName == name);

/// The rides of [row] drawn as strips: the ones it shares.
List<String?> _strips(JourneyBarRow row) => [
  for (final placed in row.bars)
    if (row.look!.strips.contains(placed.bar.key)) placed.bar.leg.displayName,
];

/// The rides of [row] the rider no longer gets to.
List<String?> _lost(JourneyBarRow row) => [
  for (final placed in row.bars)
    if (row.look!.lost.contains(placed.bar.key)) placed.bar.leg.displayName,
];

bool _isStruck(WidgetTester tester, String name) =>
    tester.widget<Text>(find.text(name)).style!.decoration ==
    TextDecoration.lineThrough;

/// Plan A with its ICE 597 cancelled.
Itinerary _iceCancelled() {
  final json = tripPlanA().sourceJson!;
  (json['legs'] as List)[3]['cancelled'] = true;
  return Itinerary.fromJson(json);
}

/// [plan], from Plan A, with its walk at Berlin Hbf 7 min long.
Itinerary _longerWalk(Itinerary plan) {
  final json = plan.sourceJson!;
  final legs = json['legs'] as List;
  final earlier = plan.legs[1].endTime
      .subtract(const Duration(minutes: 4))
      .toUtc()
      .toIso8601String();
  legs[1]['endTime'] = earlier;
  legs[2]['startTime'] = earlier;
  return Itinerary.fromJson(json);
}

bool _isFaint(WidgetTester tester, Finder finder) => find
    .ancestor(of: finder, matching: find.byType(Opacity))
    .evaluate()
    .isNotEmpty;

/// A day before Plan A leaves: nothing live yet.
final DateTime _dayBefore = tripPlanA().startTime.subtract(
  const Duration(hours: 20),
);

void main() {
  usePhoneZoneHere('Europe/Berlin');

  testWidgets('shows the route and a countdown for an upcoming trip', (
    tester,
  ) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(
      tester,
      SavedTripCard(group: _alone(_trip(departure: departure))),
    );

    final route = tester.widget<TripRoute>(find.byType(TripRoute));
    expect(route.from, 'S+U Berlin Hauptbahnhof');
    expect(route.to, 'Flughafen BER');
    // It is the title, with nothing in front of it.
    expect(route.style.fontSize, TextFormats.calloutMedium.fontSize);
    expect(find.byIcon(LucideIcons.bookmark), findsNothing);
    expect(find.text('RE7'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^in \d')), findsOneWidget);
  });

  testWidgets('a trip of one plan has its times beside its bars', (
    tester,
  ) async {
    final trip = SavedTrip.fromItinerary(itinerary: tripPlanA());
    await _pump(tester, SavedTripCard(group: _alone(trip), now: _dayBefore));

    final bars = tester.getRect(find.byType(JourneyBars));
    final leaves = tester.getRect(
      find.text(formatTime(trip.departureTime, tz: null)),
    );
    final arrives = tester.getRect(
      find.text(formatTime(trip.arrivalTime, tz: null)),
    );
    expect(leaves.right, lessThan(bars.left));
    expect(arrives.left, greaterThan(bars.right));
    expect(leaves.center.dy, closeTo(bars.center.dy, 1));
    // The line above is left with the day, by its date too.
    expect(
      find.text('Tomorrow, ${formatDate(trip.departureTime, tz: null)}'),
      findsOneWidget,
    );
  });

  testWidgets('prefers a user label and still shows the route', (tester) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(
      tester,
      SavedTripCard(
        group: _alone(_trip(departure: departure, label: 'Airport run')),
      ),
    );

    final name = tester.getRect(find.text('Airport run'));
    final route = tester.widget<TripRoute>(find.byType(TripRoute));
    expect(
      (route.from, route.to),
      ('S+U Berlin Hauptbahnhof', 'Flughafen BER'),
    );
    expect(
      tester.getRect(find.byType(TripRoute)).top,
      greaterThanOrEqualTo(name.bottom),
    );
    expect(route.style.fontSize, TextFormats.footnote.fontSize);
  });

  testWidgets('a name of spaces alone is none', (tester) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(
      tester,
      SavedTripCard(
        group: _alone(_trip(departure: departure, label: '  ')),
      ),
    );

    final route = tester.widget<TripRoute>(find.byType(TripRoute));
    expect(route.style.fontSize, TextFormats.calloutMedium.fontSize);
  });

  testWidgets('says both days of a trip over midnight, past ones too', (
    tester,
  ) async {
    final group = _plans([eveningPlanA(), eveningPlanC()]);
    await _pump(
      tester,
      SavedTripCard(group: group, now: evening(12, 0)),
      width: 400,
    );
    expect(find.text('Today, Sat 1 – Sun 2 Jun · 2 plans'), findsOneWidget);

    await _pump(
      tester,
      SavedTripCard(group: group, now: evening(24 * 9, 0)),
      width: 400,
    );
    expect(find.text('Sat 1 – Sun 2 Jun · 2 plans'), findsOneWidget);
    expect(find.text('Completed'), findsOneWidget);
  });

  testWidgets('marks a finished trip as completed rather than counting down', (
    tester,
  ) async {
    final departure = DateTime.now().subtract(const Duration(days: 1));
    await _pump(
      tester,
      SavedTripCard(group: _alone(_trip(departure: departure))),
    );

    expect(find.text('Completed'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^in \d')), findsNothing);
  });

  group('a trip of one plan', () {
    /// On the S5, before it gets to Berlin Hbf.
    final onTheS5 = tripPlanA().startTime.add(const Duration(minutes: 8));

    /// [journey] saved on its own, on the day.
    Future<SavedTrip> pumpAlone(
      WidgetTester tester,
      Itinerary journey, {
      DateTime? now,
      double width = 400,
      double textScale = 1,
      VoidCallback? onRecover,
      String? takenAnyway,
    }) async {
      final trip = SavedTrip.fromItinerary(
        itinerary: journey,
      ).takingAnyway(takenAnyway);
      await _pump(
        tester,
        SavedTripCard(
          group: _alone(trip),
          now: now ?? onTheS5,
          recovery: (
            label: 'Other ways from where you are',
            onTap: onRecover ?? () {},
          ),
        ),
        width: width,
        textScale: textScale,
      );
      return trip;
    }

    testWidgets('warns of a missed change as Plan A of several does', (
      tester,
    ) async {
      var recovered = 0;
      final trip = await pumpAlone(
        tester,
        tripPlanALate(6),
        onRecover: () => recovered++,
      );

      expect(
        find.text(
          'S5 is 6 min late: you’ll likely miss ICE 597 at Berlin Hbf.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<ChangeMark>(find.byType(ChangeMark)).isMissed,
        isTrue,
      );
      expect(_lost(_row(tester, 0)), ['ICE 597', '4']);
      expect(_isStruck(tester, formatTime(trip.arrivalTime, tz: null)), isTrue);
      // There is no other plan to speak of, and no letter.
      expect(find.byType(GroupHeading), findsNothing);
      expect(find.byType(PlanLetterTag), findsNothing);
      expect(
        find.bySemanticsLabel(
          RegExp(
            '^Leaves ${formatTime(trip.departureTime, tz: null)}, '
            'arrives ${formatTime(trip.arrivalTime, tz: null)}, likely missed, rides S5',
          ),
        ),
        findsOneWidget,
      );
      // Not in the accent of a trip that is well.
      final countdown = find.textContaining(RegExp('^(in |On the way)'));
      expect(
        tester.widget<Text>(countdown).style!.color,
        AppColors.black.withValues(alpha: 0.6),
      );

      await tester.tap(find.text('Other ways from where you are ›'));
      expect(recovered, 1);
    });

    testWidgets('names the ride that is cancelled, and fades what follows', (
      tester,
    ) async {
      final trip = await pumpAlone(tester, _iceCancelled());

      expect(find.text('ICE 597 is cancelled.'), findsOneWidget);
      expect(_isStruck(tester, 'ICE 597'), isTrue);
      expect(_lost(_row(tester, 0)), ['4']);
      expect(_isFaint(tester, find.text('S5')), isFalse);
      expect(_isStruck(tester, formatTime(trip.arrivalTime, tz: null)), isTrue);
      expect(find.text('Other ways from where you are ›'), findsOneWidget);
    });

    testWidgets('says that a shared bike to its train is gone', (tester) async {
      final json = tripPlanA().sourceJson!;
      final way = (json['legs'] as List).first as Map<String, dynamic>;
      way['mode'] = 'RENTAL';
      way['cancelled'] = true;
      await pumpAlone(tester, Itinerary.fromJson(json));

      expect(find.text('Cancelled'), findsOneWidget);
      expect(find.byType(TimedJourneyBars), findsOneWidget);
    });

    testWidgets('marks a tight change, and nothing is faint', (tester) async {
      final trip = await pumpAlone(tester, tripPlanALate(1));

      expect(find.textContaining('min left to change at'), findsOneWidget);
      expect(
        tester.widget<ChangeMark>(find.byType(ChangeMark)).isMissed,
        isFalse,
      );
      expect(_lost(_row(tester, 0)), isEmpty);
      expect(
        _isStruck(tester, formatTime(trip.arrivalTime, tz: null)),
        isFalse,
      );
      expect(find.byType(GroupHeading), findsNothing);
      expect(find.text('Other ways from where you are ›'), findsNothing);
    });

    testWidgets('is as it was found in the results while all is well', (
      tester,
    ) async {
      await pumpAlone(tester, tripPlanA());

      expect(find.byType(TimedJourneyBars), findsOneWidget);
      expect(find.byType(ChangeMark), findsNothing);
      expect(find.text('Other ways from where you are ›'), findsNothing);
    });

    testWidgets('warns of nothing the rider gets anyway, or that is over', (
      tester,
    ) async {
      final ice = tripPlanA().legs[3].tripId;
      await pumpAlone(tester, tripPlanALate(6), takenAnyway: ice);
      expect(find.byType(ChangeMark), findsNothing);
      expect(find.byType(TimedJourneyBars), findsOneWidget);

      await pumpAlone(
        tester,
        tripPlanALate(6),
        now: tripPlanA().endTime.add(const Duration(hours: 1)),
      );
      expect(find.byType(ChangeMark), findsNothing);
      expect(find.text('Completed'), findsOneWidget);
    });

    testWidgets('has its warning fit a narrow phone with large text', (
      tester,
    ) async {
      await pumpAlone(tester, tripPlanALate(6), width: 360, textScale: 1.5);

      expect(tester.takeException(), isNull);
      expect(find.textContaining('likely miss ICE 597'), findsOneWidget);
    });
  });

  testWidgets('reports taps and long presses', (tester) async {
    var tapped = 0;
    var longPressed = 0;
    final departure = DateTime.now().add(const Duration(hours: 2));

    await _pump(
      tester,
      SavedTripCard(
        group: _alone(_trip(departure: departure)),
        onTap: () => tapped++,
        onLongPress: () => longPressed++,
      ),
    );

    await tester.tap(find.byType(SavedTripCard));
    await tester.longPress(find.byType(SavedTripCard));

    expect(tapped, 1);
    expect(longPressed, 1);

    // A trip of one plan has ⋯ too: a long press alone is hard to find.
    await tester.tap(find.bySemanticsLabel('Manage this trip'));
    expect(longPressed, 2);
  });

  testWidgets('a past trip shows every plan, plain and not faded', (
    tester,
  ) async {
    // Plan A broke on the day, which no longer matters.
    final a = SavedTrip.fromItinerary(itinerary: tripPlanALate(6));
    final trips = [
      a.asPlan(group: a.id, letter: 'A'),
      for (final (plan, letter) in [(tripPlanB(), 'B'), (tripPlanC(), 'C')])
        SavedTrip.fromItinerary(
          itinerary: plan,
        ).asPlan(group: a.id, letter: letter),
    ];
    final group = TripGroup.fromTrips(trips).single;
    final opened = <String?>[];
    final after = group.lastArrival.add(const Duration(hours: 1));

    await _pump(
      tester,
      SavedTripCard(
        group: group,
        now: after,
        onOpenPlan: (plan) => opened.add(plan.letter),
      ),
    );

    expect(find.text('Completed'), findsOneWidget);
    expect(find.textContaining('3 plans'), findsOneWidget);
    expect(find.byType(JourneyBarRow), findsNWidgets(3));
    expect(find.textContaining('likely miss'), findsNothing);
    for (final heading in ['OTHER PLANS', 'STILL WORKS', 'NO LONGER WORKS']) {
      expect(find.text(heading), findsNothing);
    }
    expect(find.byType(Opacity), findsNothing);

    await tester.tap(find.text('B'));
    await tester.tap(find.text('C'));
    expect(opened, ['B', 'C']);
  });

  testWidgets('a trip whose Plan A breaks says so, and what still works', (
    tester,
  ) async {
    final a = SavedTrip.fromItinerary(itinerary: tripPlanALate(6));
    final b = SavedTrip.fromItinerary(itinerary: tripPlanB());
    final group = TripGroup.fromTrips([
      a.asPlan(group: a.id, letter: 'A'),
      b.asPlan(group: a.id, letter: 'B'),
    ]).single;

    // On the S5, before it gets to Berlin Hbf.
    final now = tripPlanA().startTime.add(const Duration(minutes: 8));
    await _pump(tester, SavedTripCard(group: group, now: now));

    expect(
      find.text('S5 is 6 min late: you’ll likely miss ICE 597 at Berlin Hbf.'),
      findsOneWidget,
    );
    expect(find.text('STILL WORKS'), findsOneWidget);
    expect(find.text('OTHER PLANS'), findsNothing);
    // On A's row the change to ICE 597 is marked, and what comes after it is
    // faint. Not struck through: the train runs.
    final rowA = _row(tester, 0);
    expect(tester.widget<ChangeMark>(find.byType(ChangeMark)).isMissed, isTrue);
    final mark = tester.getRect(find.byType(ChangeMark));
    expect(mark.left, greaterThan(tester.getRect(find.text('S5')).right));
    expect(mark.right, lessThan(tester.getRect(find.text('ICE 597')).left));
    expect(_lost(rowA), ['ICE 597', '4']);
    expect(_isFaint(tester, find.text('ICE 597')), isTrue);
    expect(_isFaint(tester, find.text('S5')), isFalse);
    expect(_isStruck(tester, 'ICE 597'), isFalse);
    expect(_strips(rowA), isEmpty);
    // B's S3 is on no other plan, so it is in full, boarded later or not.
    expect(_strips(_row(tester, 1)), isEmpty);
    expect(find.text('S3'), findsOneWidget);
    // Text is for the warning alone; where B is boarded is only read out.
    expect(find.textContaining('From Berlin Hbf'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Plan B, From Berlin Hbf')),
      findsOneWidget,
    );
    // A's arrival is struck through, and B's is the one still made.
    expect(
      find.bySemanticsLabel(
        RegExp(
          '${formatTime(a.arrivalTime, tz: null)}, likely missed, '
          'Plan B arrives ${formatTime(b.arrivalTime, tz: null)}',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a change the rider makes all the same is none to warn of', (
    tester,
  ) async {
    final plans = _plans([tripPlanALate(6), tripPlanB()]).plans;
    final iceOfA = tripPlanA().legs[3].tripId;
    final now = tripPlanA().startTime.add(const Duration(minutes: 8));
    Future<void> show(String? ride) => _pump(
      tester,
      SavedTripCard(
        group: TripGroup.fromTrips([
          plans.first.takingAnyway(ride),
          plans.last,
        ]).single,
        now: now,
      ),
    );

    await show(iceOfA);
    expect(find.textContaining('likely miss'), findsNothing);
    expect(find.text('STILL WORKS'), findsNothing);
    expect(find.byType(ChangeMark), findsNothing);
    expect(
      _isStruck(tester, formatTime(plans.first.arrivalTime, tz: null)),
      isFalse,
    );
    expect(_lost(_row(tester, 0)), isEmpty);

    // Another train than the one it now breaks at.
    await show('another');
    expect(find.textContaining('likely miss ICE 597'), findsOneWidget);
    expect(find.text('STILL WORKS'), findsOneWidget);
  });

  testWidgets('a plan leaving before a broken Plan A is the one to take', (
    tester,
  ) async {
    final group = _plans([eveningPlanA(), eveningPlanC(), eveningPlanE()]);
    await _pump(tester, SavedTripCard(group: group, now: evening(22, 20)));

    expect(find.text('NO LONGER WORKS'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Plan B, From Alexanderplatz 22:55')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('likely missed, Plan B arrives 00:22')),
      findsOneWidget,
    );
    expect(_isFaint(tester, find.text('S7')), isFalse);
  });

  testWidgets('a cancelled ride is struck through, and only what comes after '
      'it faint', (tester) async {
    await _pump(
      tester,
      SavedTripCard(
        group: _plans([_iceCancelled(), tripPlanB()]),
        now: tripPlanA().startTime.subtract(const Duration(minutes: 40)),
      ),
    );

    expect(find.text('ICE 597 is cancelled.'), findsOneWidget);
    expect(_isStruck(tester, 'ICE 597'), isTrue);
    expect(_isFaint(tester, find.text('ICE 597')), isFalse);
    expect(_lost(_row(tester, 0)), ['4']);
    // No change is missed: the train doesn't come.
    expect(find.byType(ChangeMark), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('rides S5, ICE 597 cancelled, 4')),
      findsOneWidget,
    );
    // The trip isn't: B still works.
    expect(find.text('Cancelled'), findsNothing);
    expect(find.text('in 40m'), findsOneWidget);
  });

  testWidgets('a change at risk is marked, and nothing on the row faint', (
    tester,
  ) async {
    await _pump(
      tester,
      SavedTripCard(
        group: _plans([tripPlanALate(1), tripPlanB(), tripPlanC()]),
        now: tripPlanA().startTime.add(const Duration(minutes: 8)),
      ),
      width: 560,
    );

    expect(find.text('IF YOU MISS IT'), findsOneWidget);
    expect(
      tester.widget<ChangeMark>(find.byType(ChangeMark)).isMissed,
      isFalse,
    );
    expect(_lost(_row(tester, 0)), isEmpty);
    // The plan that takes over has its S5 in full, though A has it too.
    expect(_strips(_row(tester, 1)), isEmpty);
  });

  testWidgets('a plan in a warning is not what the others are compared with', (
    tester,
  ) async {
    // C and D both take A's S5. D goes on with C's ICE 91, to another tram.
    final d = tripPlanC().sourceJson!;
    ((d['legs'] as List).lastWhere((leg) => leg['mode'] == 'TRAM')
            as Map<String, dynamic>)['tripId'] =
        'another-tram';
    await _pump(
      tester,
      SavedTripCard(
        group: _plans([tripPlanALate(6), tripPlanC(), Itinerary.fromJson(d)]),
        now: tripPlanA().startTime.add(const Duration(minutes: 8)),
      ),
      width: 760,
    );

    // The first of them has its bars in full, and leaves in full.
    expect(_strips(_row(tester, 0)), isEmpty);
    expect(_strips(_row(tester, 1)), isEmpty);
    expect(_strips(_row(tester, 2)), ['S5', 'ICE 91']);
    final departures = tester
        .widgetList<JourneyTime>(find.byType(JourneyTime))
        .where((time) => time.time == tripPlanC().startTime)
        .map((time) => time.isFaint);
    expect(departures, [false, false, true]);
  });

  testWidgets('a cancelled ride reads on the dark theme too', (tester) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final theme = ThemeProvider();
    addTearDown(theme.dispose);
    await tester.runAsync(() async {
      while (!theme.isInitialized) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await theme.setAppThemeMode(AppThemeMode.dark);
    });
    final group = _plans([_iceCancelled(), tripPlanB()]);

    await _pump(
      tester,
      SavedTripCard(
        group: group,
        now: tripPlanA().startTime.add(const Duration(minutes: 8)),
      ),
    );

    final name = tester
        .widgetList<Text>(find.textContaining('597'))
        .singleWhere(
          (text) => text.style?.decoration == TextDecoration.lineThrough,
        );
    expect(
      contrastRatio(name.style!.color!, AppColors.white),
      greaterThanOrEqualTo(4.5),
    );
  });

  testWidgets('a plan broken before a shared train works from after it', (
    tester,
  ) async {
    // Plan C, with another train from Leipzig Hbf, which doesn't run.
    final own = ownTrainPlan(cancelled: {ic2447}).sourceJson!;
    (own['legs'] as List).last
      ..['tripId'] = 're51'
      ..['displayName'] = 'RE51';
    final group = _plans([
      sharedTrainPlanA(cancelled: {re50}),
      sharedTrainPlanB(cancelled: {re1}),
      Itinerary.fromJson(own),
    ]);
    await _pump(tester, SavedTripCard(group: group, now: morning(11, 0)));

    expect(find.text('STILL WORKS'), findsOneWidget);
    expect(find.text('NO OTHER PLAN STILL WORKS'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Plan B, From Leipzig Hbf 12:16, leaves')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('likely missed, Plan B arrives 13:26')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp('^Plan C, No longer works · RE51 is cancelled'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a cancelled train another plan has a way round', (tester) async {
    final a = ways.timed([ways.s5, ways.ice597, ways.re50], cancelled: {'s5'});
    final group = _plans([
      a,
      ways.timed([ways.re1, ways.ice597, ways.ic2447]),
    ]);
    await _pump(tester, SavedTripCard(group: group, now: ways.at(7, 30)));

    expect(
      find.text(
        'S5 is cancelled. With Plan B to ICE 597, then Plan A, you arrive '
        'at 11:35.',
      ),
      findsOneWidget,
    );
    // From the ICE 597 on Plan A holds, and so does its arrival.
    expect(_lost(_row(tester, 0)), isEmpty);
    expect(_isStruck(tester, '11:35'), isFalse);
    expect(find.bySemanticsLabel(RegExp('likely missed')), findsNothing);
    expect(find.text('STILL WORKS'), findsOneWidget);
  });

  testWidgets('a plan that walks on from the train both take still works', (
    tester,
  ) async {
    const late = {'ice 597': Duration(minutes: 10)};
    final group = _plans([
      ways.timed([ways.s5, ways.ice597, ways.tram11], late: late),
      ways.timed([ways.s5, ways.ice597], end: ways.augustusplatz, late: late),
    ]);
    await _pump(tester, SavedTripCard(group: group, now: ways.at(9, 0)));

    expect(find.text('STILL WORKS'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^Plan B, From Leipzig Hbf, 5 min walk')),
      findsOneWidget,
    );
    // Its arrival is the one still made.
    expect(
      find.bySemanticsLabel(RegExp('likely missed, Plan B arrives 10:00')),
      findsOneWidget,
    );
  });

  testWidgets('one plan’s way there with another’s on, a little later', (
    tester,
  ) async {
    // Plan C goes on sooner than B, but only from the train they share.
    final group = _plans([
      ways.timed([ways.s5, ways.ice597, ways.re50], cancelled: {'s5', 're50'}),
      ways.timed([ways.re1, ways.ice597, ways.ic2447]),
      ways.timed(
        [
          ways.s5,
          ways.ice597,
          const ways.Timed('re3', leipzig, (9, 58), ways.dresden, (11, 40)),
        ],
        cancelled: {'s5'},
      ),
    ]);
    await _pump(tester, SavedTripCard(group: group, now: ways.at(7, 30)));

    expect(
      find.textContaining(
        'With Plan B to ICE 597, then Plan C, you arrive at 11:40.',
      ),
      findsOneWidget,
    );
    expect(_isStruck(tester, '11:35'), isTrue);
    expect(
      find.bySemanticsLabel(RegExp('likely missed, still possible 11:40')),
      findsOneWidget,
    );
  });

  testWidgets('a plan that no longer works on the day says why', (
    tester,
  ) async {
    final a = SavedTrip.fromItinerary(itinerary: tripPlanALate(6));
    final b = SavedTrip.fromItinerary(itinerary: tripPlanB());
    final c = SavedTrip.fromItinerary(itinerary: tripPlanC());
    final group = TripGroup.fromTrips([
      a.asPlan(group: a.id, letter: 'A'),
      b.asPlan(group: a.id, letter: 'B'),
      c.asPlan(group: a.id, letter: 'C'),
    ]).single;

    // ICE 91 has left; B's S3 hasn't.
    final now = tripPlanB().startTime.subtract(const Duration(minutes: 10));
    await _pump(tester, SavedTripCard(group: group, now: now));

    // Under its heading, with no text of its own.
    expect(find.textContaining('ICE 91 left'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Plan C, No longer works · ICE 91 left')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('^Plan B, From')), findsOneWidget);
    // B still works, so C goes under a heading of its own, not under B's.
    expect(find.text('STILL WORKS'), findsOneWidget);
    expect(find.text('NO LONGER WORKS'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('NO LONGER WORKS')).dy,
      greaterThan(tester.getTopLeft(find.text('B')).dy),
    );
    // A's S5 has left Alexanderplatz, where B's S3 is yet to.
    expect(
      find.bySemanticsLabel(RegExp('^Plan B, .*Alexanderplatz')),
      findsNothing,
    );
    // Its row drawn faint, all of it.
    expect(_isFaint(tester, find.byType(JourneyBarRow).at(2)), isTrue);
    expect(_isFaint(tester, find.byType(JourneyBarRow).at(1)), isFalse);
    expect(_isFaint(tester, find.text('C')), isTrue);
  });

  testWidgets('a trip under way says so, not that it is departing', (
    tester,
  ) async {
    final trip = SavedTrip.fromItinerary(itinerary: tripPlanA());
    final leaves = trip.departureTime;

    await _pump(
      tester,
      SavedTripCard(
        group: _alone(trip),
        now: leaves.add(const Duration(seconds: 30)),
      ),
    );
    expect(find.text('Departing now'), findsOneWidget);

    await _pump(
      tester,
      SavedTripCard(
        group: _alone(trip),
        now: leaves.add(const Duration(minutes: 20)),
      ),
    );
    expect(find.text('On the way'), findsOneWidget);
  });

  group('a trip with plans', () {
    testWidgets('has a strip where the next bar up is the same ride', (
      tester,
    ) async {
      // C takes A's S5, and B between them has nothing at that time.
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
          now: _dayBefore,
        ),
        width: 760,
      );
      expect(_strips(_row(tester, 0)), isEmpty);
      expect(_strips(_row(tester, 1)), isEmpty);
      expect(_strips(_row(tester, 2)), ['S5']);
      expect(find.text('S5'), findsOneWidget);

      // Here the ICE 91 is between the two ICE 597.
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanC(), tripPlanA()]),
          now: _dayBefore,
        ),
        width: 760,
      );
      expect(_strips(_row(tester, 2)), isNot(contains('ICE 597')));
      expect(_strips(_row(tester, 2)), contains('S5'));
    });

    group('is put in order by dragging:', () {
      late List<String> moves;
      late List<String> opened;
      late int held;

      Future<void> pump(WidgetTester tester, List<Itinerary> plans) async {
        moves = [];
        opened = [];
        held = 0;
        var group = _plans(plans);
        final original = {for (final p in group.plans) p.id: p.letter!};
        await pumpInAppShell(
          tester,
          StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: SavedTripCard(
                group: group,
                now: _dayBefore,
                onTap: () => opened.add('A'),
                onOpenPlan: (plan) => opened.add(original[plan.id]!),
                onLongPress: () => held++,
                onOrderPlans: (order, moved) async {
                  moves.add(
                    '${original[moved.id]}: '
                    '${order.map((p) => original[p.id]).join()}',
                  );
                },
              ),
            ),
          ),
        );
      }

      Future<void> drag(WidgetTester tester, int from, int to) async {
        final rows = find.byType(JourneyBarRow);
        final start = tester.getCenter(rows.at(from));
        final way = tester.getCenter(rows.at(to)) - start;
        final gesture = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 450));
        // A little past it, as a finger goes.
        for (var i = 1; i <= 12; i++) {
          await gesture.moveTo(start + way * (i / 10));
          await tester.pump(const Duration(milliseconds: 40));
        }
        await gesture.up();
        await tester.pumpAndSettle();
      }

      final plans = [tripPlanA(), tripPlanB(), tripPlanC()];

      testWidgets('up to the top, and it is Plan A', (tester) async {
        await pump(tester, plans);
        await drag(tester, 2, 0);
        expect(moves, ['C: CAB']);
        expect(opened, isEmpty);
        expect(held, 0);
      });

      testWidgets('Plan A down', (tester) async {
        await pump(tester, plans);
        await drag(tester, 0, 1);
        expect(moves, ['A: BAC']);
      });

      testWidgets('a tap still opens the plan', (tester) async {
        await pump(tester, plans);
        await tester.tap(find.byType(JourneyBarRow).at(1));
        await tester.tap(find.byType(JourneyBarRow).at(0));
        expect(opened, ['B', 'A']);
        expect(moves, isEmpty);
      });

      testWidgets('held without moving, it is a long press on the card', (
        tester,
      ) async {
        await pump(tester, plans);
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(JourneyBarRow).at(1)),
        );
        await tester.pump(const Duration(milliseconds: 700));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(held, 1);
        expect(moves, isEmpty);
      });
    });

    testWidgets('lists every plan, however many', (tester) async {
      Itinerary numbered(int i) {
        final json = tripPlanB().sourceJson!;
        (json['legs'] as List)[1]['tripId'] = 'another-$i';
        return Itinerary.fromJson(json);
      }

      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), for (var i = 0; i < 7; i++) numbered(i)]),
          now: _dayBefore,
        ),
      );
      expect(find.byType(JourneyBarRow), findsNWidgets(8));
      expect(find.text('H'), findsOneWidget);
      expect(find.textContaining('more plan'), findsNothing);
    });

    testWidgets('dragged to the bin at the bottom, a plan is removed', (
      tester,
    ) async {
      final group = _plans([tripPlanA(), tripPlanB(), tripPlanC()]);
      final removed = <String?>[];
      final stored = Completer<void>();
      var moves = 0;
      await pumpInAppShell(
        tester,
        SingleChildScrollView(
          child: SavedTripCard(
            group: group,
            now: _dayBefore,
            onOrderPlans: (_, _) async => moves++,
            onRemovePlan: (plan) {
              removed.add(plan.letter);
              return stored.future;
            },
          ),
        ),
      );
      expect(find.text('Drag here to remove'), findsNothing);

      Future<TestGesture> lift(int row) async {
        final gesture = await tester.startGesture(
          tester.getCenter(find.byType(JourneyBarRow).at(row)),
        );
        await tester.pump(const Duration(milliseconds: 450));
        await gesture.moveBy(const Offset(0, 30));
        await tester.pump();
        return gesture;
      }

      // Over it and back out: nothing is removed.
      var gesture = await lift(0);
      final start = tester.getCenter(find.byType(JourneyBarRow).at(0));
      await gesture.moveTo(tester.getCenter(find.text('Drag here to remove')));
      await tester.pump();
      expect(find.text('Let go to remove'), findsOneWidget);
      await gesture.moveTo(start);
      await tester.pump();
      expect(find.text('Drag here to remove'), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(removed, isEmpty);
      expect(find.text('Drag here to remove'), findsNothing);
      moves = 0;

      gesture = await lift(0);
      await gesture.moveTo(tester.getCenter(find.text('Drag here to remove')));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(removed, hasLength(1));
      // Not moved to the end on its way there, and gone at once, before it
      // is stored.
      expect(moves, 0);
      expect(find.byType(JourneyBarRow), findsNWidgets(2));
      expect(find.textContaining('to remove'), findsNothing);

      stored.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('a card gone in the middle of a drag takes its bin along', (
      tester,
    ) async {
      final shown = ValueNotifier(true);
      addTearDown(shown.dispose);
      await pumpInAppShell(
        tester,
        ValueListenableBuilder(
          valueListenable: shown,
          builder: (_, isShown, _) => !isShown
              ? const SizedBox.shrink()
              : SingleChildScrollView(
                  child: SavedTripCard(
                    group: _plans([tripPlanA(), tripPlanB()]),
                    now: _dayBefore,
                    onOrderPlans: (_, _) async {},
                    onRemovePlan: (_) async => fail('removed'),
                  ),
                ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(JourneyBarRow).at(0)),
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      shown.value = false;
      await tester.pump();
      // An overlay lets go of what is removed mid-frame in the next one.
      await tester.pump();
      expect(find.textContaining('to remove'), findsNothing);
      await gesture.moveBy(const Offset(0, 40));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('no bin is left behind by a drag cut short', (tester) async {
      await pumpInAppShell(
        tester,
        SingleChildScrollView(
          child: SavedTripCard(
            group: _plans([tripPlanA(), tripPlanB()]),
            now: _dayBefore,
            onOrderPlans: (_, _) async {},
            onRemovePlan: (_) async => fail('removed'),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(JourneyBarRow).at(0)),
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(find.text('Drag here to remove'), findsOneWidget);
      await gesture.moveTo(tester.getCenter(find.text('Drag here to remove')));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(find.textContaining('to remove'), findsNothing);
    });

    testWidgets('dragged past a heading, only the plans count', (tester) async {
      final group = _plans([tripPlanALate(1), tripPlanB(), tripPlanC()]);
      List<String?>? order;
      await pumpInAppShell(
        tester,
        SingleChildScrollView(
          child: SavedTripCard(
            group: group,
            now: tripPlanA().startTime.add(const Duration(minutes: 8)),
            onOrderPlans: (plans, _) async =>
                order = [for (final plan in plans) plan.letter],
          ),
        ),
      );
      // C is what to take if it is missed, and B is listed after it.
      expect(find.text('IF YOU MISS IT'), findsOneWidget);
      expect(find.text('OTHER PLANS'), findsOneWidget);
      final rows = find.byType(JourneyBarRow);
      final start = tester.getCenter(rows.at(0));
      final way = tester.getCenter(rows.at(1)) - start;
      final gesture = await tester.startGesture(start);
      await tester.pump(const Duration(milliseconds: 450));
      for (var i = 1; i <= 12; i++) {
        await gesture.moveTo(start + way * (i / 10));
        await tester.pump(const Duration(milliseconds: 40));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(order, hasLength(3));
      expect(order!.first, 'C');
    });

    testWidgets('has all of them on one time axis, a shared ride a strip in '
        'the same place', (tester) async {
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanC(), tripPlanB()]),
          now: _dayBefore,
        ),
        // Wide enough for every train name whole in the test font.
        width: 760,
      );

      // Rows A, then the backup for A's change, then the later way.
      final (a, c, b) = (_row(tester, 0), _row(tester, 1), _row(tester, 2));
      expect(_strips(a), isEmpty);
      expect(_strips(c), ['S5']);
      expect(_strips(b), isEmpty);
      expect(_bar(c, 'S5').left, _bar(a, 'S5').left);
      expect(_bar(c, 'S5').width, _bar(a, 'S5').width);
      // Named on A's row only: a strip says it is the same.
      expect(find.text('S5'), findsOneWidget);

      // Later is further right, on every row.
      expect(_bar(c, 'ICE 91').left, greaterThan(_bar(a, 'ICE 597').left));
      expect(_bar(b, 'ICE 373').left, greaterThan(_bar(c, 'ICE 91').left));
      expect(find.text('IC 2235'), findsOneWidget);
    });

    testWidgets('has a strip for a shared walk only where Plan A has a bar '
        'for it', (tester) async {
      Finder greyStrips(int row) => find.descendant(
        of: find.byType(JourneyBarRow).at(row),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is DecoratedBox &&
              widget.decoration is BoxDecoration &&
              (widget.decoration as BoxDecoration).color == kStreetLegColor,
        ),
      );
      Future<void> pump(Itinerary a, Itinerary b) => _pump(
        tester,
        SavedTripCard(group: _plans([a, b]), now: _dayBefore),
        width: 560,
      );

      // B is A's journey but for its last tram. The walk between the S5 and
      // the ICE takes 3 min, which A has no bar for.
      await pump(tripPlanA(), tripPlanATramFromAnotherStop());
      expect(_strips(_row(tester, 1)), ['S5', 'ICE 597']);
      expect(greyStrips(1), findsNothing);

      // The same walk, from an S5 four minutes earlier.
      await pump(
        _longerWalk(tripPlanA()),
        _longerWalk(tripPlanATramFromAnotherStop()),
      );
      expect(_row(tester, 0).bars[1].bar.isWalk, isTrue);
      expect(greyStrips(0), findsNothing);
      expect(greyStrips(1), findsOneWidget);
      expect(tester.getSize(greyStrips(1)).height, 6);
      expect(_row(tester, 1).bars[1].left, _row(tester, 0).bars[1].left);
    });

    testWidgets('times stand in columns of their own, Plan A\'s faint on '
        'the others', (tester) async {
      final a = tripPlanA();
      final b = tripPlanB();
      final c = tripPlanC();
      await _pump(
        tester,
        SavedTripCard(group: _plans([a, c, b]), now: _dayBefore),
        width: 400,
      );

      final leaves = formatTime(a.startTime, tz: null);
      final aLeaves = find.text(leaves).at(0);
      final cLeaves = find.text(leaves).at(1);
      final bLeaves = find.text(formatTime(b.startTime, tz: null));
      expect(tester.getRect(cLeaves).left, tester.getRect(aLeaves).left);
      expect(tester.getRect(bLeaves).left, tester.getRect(aLeaves).left);
      final arrivals = [
        for (final plan in [a, c, b])
          find.text(formatTime(plan.endTime, tz: null)),
      ];
      for (final arrival in arrivals.skip(1)) {
        expect(
          tester.getRect(arrival).right,
          tester.getRect(arrivals[0]).right,
        );
      }

      double alpha(Finder text) => tester.widget<Text>(text).style!.color!.a;
      // C leaves with A: faint. B leaves later, and both get in later.
      expect(alpha(cLeaves), lessThan(alpha(aLeaves)));
      expect(alpha(bLeaves), alpha(aLeaves));
      expect(alpha(arrivals[1]), alpha(arrivals[0]));
      // The bars and times say what each is for and costs.
      expect(find.textContaining('If you miss'), findsNothing);
      expect(find.textContaining('Later'), findsNothing);
      expect(find.text('+30m'), findsNothing);
    });

    testWidgets('only reads out where a plan ends when that is elsewhere', (
      tester,
    ) async {
      await _pump(
        tester,
        SavedTripCard(
          // B ends where its S5 gets in.
          group: _plans([tripPlanA(), tripPlanSlice(0, 0, 2)]),
          now: _dayBefore,
        ),
      );
      expect(find.textContaining('Berlin Hbf'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('^Plan B, .*ends at Berlin Hbf, arrives')),
        findsOneWidget,
      );
    });

    testWidgets('a plan boarding Plan A\'s train on the way starts under it', (
      tester,
    ) async {
      // From Berlin Hbf, straight on to A's ICE 597: no S-Bahn first.
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanSlice(0, 2)]),
          now: _dayBefore,
        ),
        width: 400,
      );
      final (a, b) = (_row(tester, 0), _row(tester, 1));
      expect(_bar(b, 'ICE 597').left, _bar(a, 'ICE 597').left);
      expect(_bar(b, '4').left, _bar(a, '4').left);
      expect(_strips(b), ['ICE 597', '4']);
    });

    testWidgets('has a button to its Mesh', (tester) async {
      var mesh = 0;
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanB()]),
          now: _dayBefore,
          onOpenMesh: () => mesh++,
          onTap: () => fail('opened the trip'),
        ),
      );
      await tester.tap(find.bySemanticsLabel('View in Mesh'));
      expect(mesh, 1);
    });

    testWidgets('tapping a plan opens it, the rest of the card Plan A', (
      tester,
    ) async {
      final opened = <String?>[];
      var card = 0;
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
          now: _dayBefore,
          onTap: () => card++,
          onOpenPlan: (plan) => opened.add(plan.letter),
        ),
        width: 560,
      );

      await tester.tap(find.byType(JourneyBarRow).at(1));
      await tester.tap(find.text(formatTime(tripPlanC().endTime, tz: null)));
      await tester.tap(find.text('A'));
      expect(opened, ['B', 'C']);
      expect(card, 1);
    });

    testWidgets('reads out where a plan starts or ends, on the day too', (
      tester,
    ) async {
      // The backup for A's change, but on to another part of the city.
      final backup = tripPlanC().sourceJson!;
      final end = (backup['legs'] as List).last['to'] as Map<String, dynamic>;
      end['name'] = 'Connewitz';
      end['lat'] = (end['lat'] as num) - 0.03;
      final group = _plans([
        tripPlanALate(1),
        Itinerary.fromJson(backup),
        // From Berlin Hbf.
        tripPlanSlice(1, 3),
      ]);
      await _pump(
        tester,
        SavedTripCard(
          group: group,
          now: tripPlanA().startTime.add(const Duration(minutes: 8)),
        ),
      );
      expect(find.text('IF YOU MISS IT'), findsOneWidget);
      // With no "+30m": its arrival is somewhere else.
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'^Plan B, From Berlin Hbf.*, ends at Connewitz, '
            r'arrives \d\d:\d\d, rides',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Plan C, starts at Berlin Hbf, leaves')),
        findsOneWidget,
      );
    });

    group('pins', () {
      /// The marks on each row, start and end.
      List<String> pins(WidgetTester tester) => [
        for (final row in tester.widgetList<JourneyBarRow>(
          find.byType(JourneyBarRow),
        ))
          '${row.startPin?.mark ?? '-'}${row.endPin?.mark ?? '-'}',
      ];

      testWidgets('none while every plan goes from and to the same place', (
        tester,
      ) async {
        await _pump(
          tester,
          SavedTripCard(
            group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
            now: _dayBefore,
          ),
        );
        expect(find.byType(PlacePin), findsNothing);
      });

      testWidgets('on every plan once one ends somewhere else', (tester) async {
        await _pump(
          tester,
          SavedTripCard(
            group: _plans([
              tripPlanA(),
              // As far as Berlin Hbf.
              tripPlanSlice(0, 0, 2),
              tripPlanB(),
            ]),
            now: _dayBefore,
          ),
        );
        expect(pins(tester), ['-a', '-b', '-a']);
      });

      testWidgets('on both sides, and on a card with a warning too', (
        tester,
      ) async {
        await _pump(
          tester,
          SavedTripCard(
            group: _plans([
              _iceCancelled(),
              tripPlanSlice(1, 0, 2),
              // From Berlin Hbf.
              tripPlanSlice(1, 3),
            ]),
            now: tripPlanA().startTime.subtract(const Duration(minutes: 40)),
          ),
        );
        expect(pins(tester), ['1a', '1b', '2a']);
        // Where Plan A no longer gets to.
        final a = _row(tester, 0);
        expect(a.startPin!.isFaint, isFalse);
        expect(a.endPin!.isFaint, isTrue);
      });

      testWidgets('a time somewhere else isn\'t the same time', (tester) async {
        final elsewhere = tripPlanA().sourceJson!;
        final end = (elsewhere['legs'] as List).last['to'] as Map;
        end['lat'] = (end['lat'] as num) + 0.05;
        await _pump(
          tester,
          SavedTripCard(
            group: _plans([
              tripPlanA(),
              Itinerary.fromJson({
                ...elsewhere,
                'legs': [
                  for (final leg in elsewhere['legs'] as List)
                    {
                      ...leg as Map<String, dynamic>,
                      if (leg['tripId'] != null) 'tripId': 'x',
                    },
                ],
              }),
            ]),
            now: _dayBefore,
          ),
        );
        final times = tester
            .widgetList<JourneyTime>(find.byType(JourneyTime))
            .toList();
        // B leaves where and when A does, and gets in then elsewhere.
        expect(times[2].isFaint, isTrue);
        expect(times[3].isFaint, isFalse);
      });

      testWidgets('fit a narrow phone, with large text too', (tester) async {
        for (final textScale in [1.0, 1.5]) {
          await _pump(
            tester,
            SavedTripCard(
              group: _plans([
                tripPlanA(),
                tripPlanSlice(2, 0, 4),
                tripPlanSlice(1, 3),
              ]),
              now: _dayBefore,
            ),
            width: 360,
            textScale: textScale,
          );
          expect(tester.takeException(), isNull);
          final card = tester.getRect(find.byType(SavedTripCard));
          for (final pin in find.byType(PlacePin).evaluate()) {
            final rect = tester.getRect(find.byWidget(pin.widget));
            expect(rect.left, greaterThan(card.left));
            expect(rect.right, lessThan(card.right));
          }
        }
      });
    });

    testWidgets('reads each plan out as one', (tester) async {
      final a = tripPlanA();
      final c = tripPlanC();
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([a, c]),
          now: _dayBefore,
          onOpenPlan: (_) {},
        ),
      );
      expect(
        find.bySemanticsLabel(
          'Plan A, leaves ${formatTime(a.startTime, tz: null)}, '
          'arrives ${formatTime(a.endTime, tz: null)}, rides S5, ICE 597, 4',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Plan B, If you miss the change at Berlin Hbf, '
          'leaves ${formatTime(c.startTime, tz: null)}, '
          'arrives ${formatTime(c.endTime, tz: null)}, +30m, rides S5, ICE 91, 4',
        ),
        findsOneWidget,
      );
    });

    testWidgets('fits a narrow phone with large text', (tester) async {
      // Tall enough for the card at that size, so only width is tested.
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final width in [360.0, 300.0]) {
        await _pump(
          tester,
          SavedTripCard(
            group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
            now: _dayBefore,
          ),
          width: width,
          textScale: 1.5,
        );
        expect(tester.takeException(), isNull);
        for (var i = 0; i < 3; i++) {
          final row = _row(tester, i);
          final room = tester.getSize(find.byType(JourneyBarRow).at(i)).width;
          expect(row.bars.last.right, lessThanOrEqualTo(room + 0.01));
        }
      }
    });

    testWidgets('a train cut short keeps its number', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        SavedTripCard(
          group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
          now: _dayBefore,
        ),
        width: 300,
        textScale: 1.5,
      );

      expect(find.text('597'), findsOneWidget);
      expect(find.text('ICE 597'), findsNothing);
      // Whole or not at all, never smaller.
      for (final name in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(JourneyBarRow),
          matching: find.byType(Text),
        ),
      )) {
        expect(name.style!.fontSize, 12, reason: name.data);
      }
    });
  });
}
