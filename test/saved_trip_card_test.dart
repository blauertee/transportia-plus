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
import 'package:transportia/utils/color_utils.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/services/itinerary_refresh_service.dart';
import 'package:transportia/widgets/route_badge_pill.dart';
import 'package:transportia/widgets/saved_trip_card.dart';

import 'support/plan_fixtures.dart';
import 'support/trip_plans_fixture.dart';

SavedTrip _trip({
  required DateTime departure,
  String? label,
  bool cancelled = false,
}) {
  return SavedTrip.fromItinerary(
    itinerary: Itinerary.fromJson(
      planItineraryJson(departure: departure, cancelled: cancelled),
    ),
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

/// The [at]th badge reading [name], Plan A's row first.
Rect _badge(WidgetTester tester, String name, {int at = 0}) => tester.getRect(
  find
      .ancestor(of: find.text(name), matching: find.byType(RouteBadgePill))
      .at(at),
);

bool _isFaint(WidgetTester tester, Finder finder) => find
    .ancestor(of: finder, matching: find.byType(Opacity))
    .evaluate()
    .isNotEmpty;

/// A day before Plan A leaves: nothing live yet.
final DateTime _dayBefore = tripPlanA().startTime.subtract(
  const Duration(hours: 20),
);

void main() {
  testWidgets('shows the route and a countdown for an upcoming trip', (
    tester,
  ) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(tester, SavedTripCard(trip: _trip(departure: departure)));

    // Where it goes is the title; where it starts is the line under it.
    final to = tester.getRect(find.text('Flughafen BER'));
    final from = tester.getRect(find.text('from S+U Berlin Hauptbahnhof'));
    expect(to.bottom, lessThanOrEqualTo(from.top));
    expect(find.text('RE7'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^in \d')), findsOneWidget);
  });

  testWidgets('prefers a user label and still shows the route', (tester) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(
      tester,
      SavedTripCard(
        trip: _trip(departure: departure, label: 'Airport run'),
      ),
    );

    expect(find.text('Airport run'), findsOneWidget);
    expect(
      find.text('S+U Berlin Hauptbahnhof → Flughafen BER'),
      findsOneWidget,
    );
  });

  testWidgets('marks a finished trip as completed rather than counting down', (
    tester,
  ) async {
    final departure = DateTime.now().subtract(const Duration(days: 1));
    await _pump(tester, SavedTripCard(trip: _trip(departure: departure)));

    expect(find.text('Completed'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^in \d')), findsNothing);
  });

  testWidgets('surfaces a cancelled leg from the stored snapshot', (
    tester,
  ) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(
      tester,
      SavedTripCard(trip: _trip(departure: departure, cancelled: true)),
    );

    expect(find.text('Cancelled'), findsOneWidget);
  });

  testWidgets('surfaces a cancellation reported by a refresh', (tester) async {
    final departure = DateTime.now().add(const Duration(hours: 2));
    await _pump(
      tester,
      SavedTripCard(
        trip: _trip(departure: departure),
        freshness: ItineraryFreshness.changed,
      ),
    );

    expect(find.text('Cancelled'), findsOneWidget);
  });

  testWidgets('reports taps and long presses', (tester) async {
    var tapped = 0;
    var longPressed = 0;
    final departure = DateTime.now().add(const Duration(hours: 2));

    await _pump(
      tester,
      SavedTripCard(
        trip: _trip(departure: departure),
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

  testWidgets('a past trip with plans is one plain line, and not faded', (
    tester,
  ) async {
    final a = SavedTrip.fromItinerary(itinerary: tripPlanA());
    final trips = [
      a.asPlan(group: a.id, letter: 'A'),
      for (final (plan, letter) in [(tripPlanB(), 'B'), (tripPlanC(), 'C')])
        SavedTrip.fromItinerary(
          itinerary: plan,
        ).asPlan(group: a.id, letter: letter),
    ];
    final group = TripGroup.fromTrips(trips).single;
    var sheet = 0;
    final after = group.lastArrival.add(const Duration(hours: 1));

    await _pump(
      tester,
      SavedTripCard.plans(group: group, now: after, onLongPress: () => sheet++),
    );

    expect(find.text('Completed'), findsOneWidget);
    expect(find.text('OTHER PLANS'), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    await tester.tap(find.text('2 other plans'));
    expect(sheet, 1);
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
    await _pump(tester, SavedTripCard.plans(group: group, now: now));

    expect(
      find.text('S5 is 6 min late: you’ll likely miss ICE 597 at Berlin Hbf.'),
      findsOneWidget,
    );
    expect(find.text('STILL WORKS'), findsOneWidget);
    expect(find.text('OTHER PLANS'), findsNothing);
    // On A's row, ICE 597 is where it breaks, struck out, and the tram
    // after it is no longer taken; B is boarded at Berlin Hbf, so its S3
    // is not either.
    final ice597 = tester.widget<RouteBadgePill>(
      find.ancestor(
        of: find.text('ICE 597'),
        matching: find.byType(RouteBadgePill),
      ),
    );
    expect(ice597.struck, isTrue);
    expect(
      tester
          .widgetList<RouteBadgePill>(find.byType(RouteBadgePill))
          .where((b) => b.struck),
      hasLength(1),
    );
    expect(_isFaint(tester, find.text('4')), isTrue);
    expect(_isFaint(tester, find.text('S5')), isFalse);
    expect(_isFaint(tester, find.text('S3')), isTrue);
    expect(_isFaint(tester, find.text('ICE 373')), isFalse);
    expect(find.textContaining('From Berlin Hbf'), findsOneWidget);
    // A's arrival is struck through, and B's is the one still made.
    expect(
      find.bySemanticsLabel(
        RegExp(
          '${formatTime(a.arrivalTime)}, likely missed, '
          'Plan B arrives ${formatTime(b.arrivalTime)}',
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the ride a plan breaks at reads on the dark theme too', (
    tester,
  ) async {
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
    // A dark red line, as a regional train's is.
    final late = tripPlanALate(6).sourceJson!;
    (late['legs'] as List)[3]['routeColor'] = 'B50D1A';
    final group = _plans([Itinerary.fromJson(late), tripPlanB()]);

    await _pump(
      tester,
      SavedTripCard.plans(
        group: group,
        now: tripPlanA().startTime.add(const Duration(minutes: 8)),
      ),
    );

    final struck = tester
        .widgetList<RouteBadgePill>(find.byType(RouteBadgePill))
        .singleWhere((badge) => badge.struck);
    expect(
      contrastRatio(struck.background, AppColors.white),
      greaterThanOrEqualTo(4.5),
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
    await _pump(tester, SavedTripCard.plans(group: group, now: now));

    expect(
      find.textContaining(RegExp('^No longer works · ICE 91 left at')),
      findsOneWidget,
    );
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
      greaterThan(tester.getTopLeft(find.text('S3')).dy),
    );
    // B's other place to board it, worded as the detail words it.
    expect(find.textContaining(', or from Alexanderplatz '), findsOneWidget);
    // Its row drawn faint, all of it.
    expect(_isFaint(tester, find.text('ICE 91')), isTrue);
    expect(_isFaint(tester, find.text('C')), isTrue);
  });

  testWidgets('a trip under way says so, not that it is departing', (
    tester,
  ) async {
    final trip = SavedTrip.fromItinerary(itinerary: tripPlanA());
    final leaves = trip.departureTime;

    await _pump(
      tester,
      SavedTripCard(trip: trip, now: leaves.add(const Duration(seconds: 30))),
    );
    expect(find.text('Departing now'), findsOneWidget);

    await _pump(
      tester,
      SavedTripCard(trip: trip, now: leaves.add(const Duration(minutes: 20))),
    );
    expect(find.text('On the way'), findsOneWidget);
  });

  group('a trip with plans lays them out as a table', () {
    testWidgets('a ride plans share, or rides leaving one station, in one '
        'column', (tester) async {
      await _pump(
        tester,
        SavedTripCard.plans(
          group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
          now: _dayBefore,
        ),
        // Wide enough for every train name whole in the test font.
        width: 560,
      );

      // Rows A, then C (the backup for A's change), then B.
      final s5 = _badge(tester, 'S5');
      final s5OnC = _badge(tester, 'S5', at: 1);
      final s3 = _badge(tester, 'S3');
      expect(s5OnC.left, s5.left);
      expect(s3.left, s5.left);
      expect(s5OnC.top, greaterThan(s5.top));
      expect(s3.top, greaterThan(s5OnC.top));

      // The trains leaving Berlin Hbf, one column, as wide as its widest.
      final ice597 = _badge(tester, 'ICE 597');
      for (final name in ['ICE 91', 'ICE 373']) {
        expect(_badge(tester, name).left, ice597.left, reason: name);
        expect(_badge(tester, name).width, ice597.width, reason: name);
      }

      // B's extra change, at Halle, gets a column of its own; the trams in
      // Leipzig line up after it.
      final ic = _badge(tester, 'IC 2235');
      final tram = _badge(tester, '4');
      expect(ic.left, greaterThan(_badge(tester, 'ICE 373').right));
      expect(tram.left, greaterThan(ic.right));
      expect(_badge(tester, '4', at: 1).left, tram.left);
      expect(_badge(tester, '15').left, tram.left);
    });

    testWidgets('times stand in columns of their own, Plan A\'s faint on '
        'the others', (tester) async {
      final a = tripPlanA();
      final b = tripPlanB();
      final c = tripPlanC();
      await _pump(
        tester,
        SavedTripCard.plans(group: _plans([a, b, c]), now: _dayBefore),
        width: 400,
      );

      final leaves = formatTime(a.startTime);
      final aLeaves = find.text(leaves).at(0);
      final cLeaves = find.text(leaves).at(1);
      final bLeaves = find.text(formatTime(b.startTime));
      expect(tester.getRect(cLeaves).left, tester.getRect(aLeaves).left);
      expect(tester.getRect(bLeaves).left, tester.getRect(aLeaves).left);
      final arrivals = [
        for (final plan in [a, c, b]) find.text(formatTime(plan.endTime)),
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
      // So is the ride C shares with A.
      expect(_isFaint(tester, find.text('S5').at(1)), isTrue);
      expect(_isFaint(tester, find.text('S5').at(0)), isFalse);
      expect(_isFaint(tester, find.text('ICE 91')), isFalse);

      // What each is for, and what it costs.
      expect(find.text('If you miss the change at Berlin Hbf'), findsOneWidget);
      expect(find.text('+30m'), findsOneWidget);
      expect(find.text('Later, via Halle Hbf'), findsOneWidget);
      expect(find.text('+1h 31m'), findsOneWidget);
    });

    testWidgets('shows rides by their names, without walks or mode icons', (
      tester,
    ) async {
      await _pump(
        tester,
        SavedTripCard.plans(
          group: _plans([tripPlanA(), tripPlanB()]),
          now: _dayBefore,
        ),
      );
      expect(find.byIcon(LucideIcons.footprints), findsNothing);
      expect(find.byType(RouteBadgePill), findsNWidgets(7));

      // A trip on its own keeps them.
      await _pump(
        tester,
        SavedTripCard(
          trip: SavedTrip.fromItinerary(itinerary: tripPlanA()),
          now: _dayBefore,
        ),
      );
      expect(find.byIcon(LucideIcons.footprints), findsWidgets);
    });

    testWidgets('a plan boarding Plan A\'s train on the way starts under it', (
      tester,
    ) async {
      // From Berlin Hbf, straight on to A's ICE 597: no S-Bahn first.
      await _pump(
        tester,
        SavedTripCard.plans(
          group: _plans([tripPlanA(), tripPlanSlice(0, 2)]),
          now: _dayBefore,
        ),
        width: 400,
      );
      expect(
        _badge(tester, 'ICE 597', at: 1).left,
        _badge(tester, 'ICE 597').left,
      );
      expect(_badge(tester, '4', at: 1).left, _badge(tester, '4').left);
    });

    testWidgets('tapping a plan opens it, the rest of the card Plan A', (
      tester,
    ) async {
      final opened = <String?>[];
      var card = 0;
      await _pump(
        tester,
        SavedTripCard.plans(
          group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
          now: _dayBefore,
          onTap: () => card++,
          onOpenPlan: (plan) => opened.add(plan.letter),
        ),
        width: 560,
      );

      await tester.tap(find.text('ICE 91'));
      await tester.tap(find.text('Later, via Halle Hbf'));
      await tester.tap(find.text('ICE 597'));
      expect(opened, ['C', 'B']);
      expect(card, 1);
    });

    testWidgets('reads each plan out as one', (tester) async {
      final a = tripPlanA();
      final c = tripPlanC();
      await _pump(
        tester,
        SavedTripCard.plans(
          group: _plans([a, c]),
          now: _dayBefore,
          onOpenPlan: (_) {},
        ),
      );
      expect(
        find.bySemanticsLabel(
          'Plan A, leaves ${formatTime(a.startTime)}, '
          'arrives ${formatTime(a.endTime)}, rides S5, ICE 597, 4',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          'Plan B, If you miss the change at Berlin Hbf, '
          'leaves ${formatTime(c.startTime)}, '
          'arrives ${formatTime(c.endTime)}, +30m, rides S5, ICE 91, 4',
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
          SavedTripCard.plans(
            group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
            now: _dayBefore,
          ),
          width: width,
          textScale: 1.5,
        );
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byType(SavedTripCard));
        for (final badge in tester.widgetList<RouteBadgePill>(
          find.byType(RouteBadgePill),
        )) {
          final rect = tester.getRect(find.byWidget(badge));
          expect(
            rect.right,
            lessThanOrEqualTo(card.right),
            reason: badge.label,
          );
        }
      }
    });

    testWidgets('a train cut short keeps its number', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(
        tester,
        SavedTripCard.plans(
          group: _plans([tripPlanA(), tripPlanB(), tripPlanC()]),
          now: _dayBefore,
        ),
        width: 300,
        textScale: 1.5,
      );

      final labels = [
        for (final badge in tester.widgetList<RouteBadgePill>(
          find.byType(RouteBadgePill),
        ))
          badge.label,
      ];
      expect(labels, contains('597'));
      expect(labels, isNot(contains('ICE 597')));
      // Short lines fit whole.
      expect(labels, contains('S5'));
    });
  });
}
