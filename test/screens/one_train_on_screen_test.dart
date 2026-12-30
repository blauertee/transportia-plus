import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/navigation/routes.dart';
import 'package:transportia/screens/itinerary_detail_screen.dart';
import 'package:transportia/screens/itinerary_list_screen.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';

import '../support/app_shell.dart';
import '../support/phone_zone.dart';
import '../support/trip_ways_fixture.dart';
import '../support/two_timetables_fixture.dart';

/// ICE 91 from Berlin Hbf as the Austrian timetable has it, without live times,
/// in Plan A, and as the German one has it, 11 minutes late, in Plan B.

Leg _ice(Itinerary journey) =>
    journey.legs.firstWhere((leg) => leg.displayName == 'ICE 91');

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  usePhoneZoneHere('Europe/Berlin');
  final (:german, :austrian) = oneSearch(
    germanLate: const Duration(minutes: 11),
  );

  /// Plan A and B of a trip, both last checked [ago], when B's ICE was 11
  /// minutes late, and Plan A opened at [now]. The server then answers for each
  /// plan as [answer] has it; null is no answer. [planC] was checked [cAgo].
  Future<List<String>> openPlanA(
    WidgetTester tester, {
    required Duration ago,
    required Itinerary? Function(bool isA) answer,
    DateTime? now,
    Itinerary? planC,
    Duration cAgo = Duration.zero,
  }) async {
    final asked = <String>[];
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        final id = request.url.queryParameters['itineraryId'];
        if (id == null) return http.Response('{}', 500);
        final isA = id == austrian.id;
        asked.add(isA ? 'A' : 'B');
        final journey = answer(isA);
        return journey == null
            ? http.Response('{}', 500)
            : http.Response(
                jsonEncode(journey.sourceJson),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
      }),
    );
    await pumpInAppShell(
      tester,
      const Text('home'),
      size: const Size(400, 1600),
    );
    final [first, ...others] = [
      for (final (i, plan) in plansOf([austrian, german, ?planC]).indexed)
        plan.withLiveItinerary(
          plan.itinerary,
          at: DateTime.now().subtract(i == 2 ? cAgo : ago),
        ),
    ];
    await tester.runAsync(() async {
      await SavedTripsService.saveTrip(first);
      final group = SavedTripsService.savedTripsListenable.value.single.group;
      for (final plan in others) {
        await SavedTripsService.saveTrip(plan, into: group);
      }
    });
    final stored = SavedTripsService.savedTripsListenable.value.firstWhere(
      (plan) => plan.letter == 'A',
    );
    unawaited(
      tester
          .element(find.text('home'))
          .open(
            ItineraryDetailScreen(
              itinerary: stored.itinerary,
              savedTrip: stored,
              now: now ?? DateTime.utc(2027, 1, 4, 8, 30),
            ),
          ),
    );
    await _settle(tester);
    return asked;
  }

  Itinerary storedPlan(String letter) => SavedTripsService
      .savedTripsListenable
      .value
      .firstWhere((plan) => plan.letter == letter)
      .itinerary;

  testWidgets('Plan A runs as late as the same train does in Plan B', (
    tester,
  ) async {
    // The server knows Plan A's own ICE as on time, as its timetable does.
    final asked = await openPlanA(
      tester,
      ago: Duration.zero,
      answer: (isA) => isA ? austrian : german,
    );
    // 09:56 and 11:12 by the timetable: the tram at 11:19 is gone.
    expect(find.textContaining('10:07'), findsWidgets);
    expect(find.textContaining('11:23'), findsWidgets);
    expect(asked, ['A'], reason: 'Plan B was checked just now');
    expect(_ice(storedPlan('A')).tripId, _ice(austrian).tripId);
    expect(
      _ice(storedPlan('A')).realTime,
      isFalse,
      reason: 'only its own is stored',
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('Plan B was last checked 50 minutes ago', () {
    const ago = Duration(minutes: 50);

    testWidgets('and is asked again, for how the train runs now', (
      tester,
    ) async {
      // It has caught up, but for 4 minutes.
      final now = oneSearch(germanLate: const Duration(minutes: 4)).german;
      final asked = await openPlanA(
        tester,
        ago: ago,
        answer: (isA) => isA ? austrian : now,
      );
      expect(asked, ['A', 'B']);
      expect(find.textContaining('10:07'), findsNothing);
      expect(find.textContaining('10:00'), findsWidgets);
      expect(_ice(storedPlan('B')).endTime, _ice(now).endTime);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('and has no live times any more', (tester) async {
      await openPlanA(
        tester,
        ago: ago,
        answer: (isA) => isA ? austrian : oneSearch().german,
      );
      expect(find.textContaining('10:07'), findsNothing);
      expect(find.textContaining('09:56'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('and can’t be: what it said then is not told as now', (
      tester,
    ) async {
      await openPlanA(tester, ago: ago, answer: (isA) => isA ? austrian : null);
      expect(find.text('Updated just now'), findsOneWidget);
      expect(find.textContaining('10:07'), findsNothing);
      expect(find.textContaining('09:56'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('and its train is cancelled since', (tester) async {
      final json = oneSearch(
        germanLate: const Duration(minutes: 11),
      ).german.sourceJson!;
      for (final leg in (json['legs'] as List).cast<Map<String, dynamic>>()) {
        if (leg['displayName'] == 'ICE 91') leg['cancelled'] = true;
      }
      await openPlanA(
        tester,
        ago: ago,
        answer: (isA) => isA ? austrian : Itinerary.fromJson(json),
      );
      expect(find.textContaining('10:07'), findsNothing);
      expect(find.textContaining('09:56'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('and neither can be asked: as old as it says', (tester) async {
      await openPlanA(tester, ago: ago, answer: (_) => null);
      expect(find.textContaining('10:07'), findsWidgets);
      expect(find.text('Updated 50m ago'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('of two plans that know, the one checked last is told', (
    tester,
  ) async {
    // Plan B a minute ago, and Plan C now, by a third id and 13 minutes late.
    final third = oneSearch(germanLate: const Duration(minutes: 13)).german;
    _ice(third).sourceJson!['tripId'] = 'third-id';
    await openPlanA(
      tester,
      ago: const Duration(minutes: 1),
      answer: (_) => null,
      planC: Itinerary.fromJson(third.sourceJson!),
    );
    final late = _ice(third).startTime;
    final group = TripGroup.fromTrips(
      SavedTripsService.savedTripsListenable.value,
    ).single;
    expect(find.textContaining('10:09'), findsWidgets);
    expect(find.textContaining('10:07'), findsNothing);
    expect(_ice(group.asItRuns.main.itinerary).startTime, late);
    expect(
      _ice(ItineraryListScreen.plansOf(group).plans!.first).startTime,
      late,
    );
    expect(_ice(TripWays(group.plans).all.first.itinerary).startTime, late);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('long over, nobody is asked, and it is told as last known', (
    tester,
  ) async {
    final asked = await openPlanA(
      tester,
      ago: const Duration(days: 2),
      answer: (isA) => isA ? austrian : german,
      now: DateTime.utc(2027, 1, 6, 9),
    );
    expect(asked, isEmpty);
    expect(find.textContaining('10:07'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the Mesh of the trip draws one bar at one time', (tester) async {
    final plans = [
      for (final plan in plansOf([austrian, german]))
        plan.withLiveItinerary(plan.itinerary, at: DateTime.now()),
    ];
    await pumpInAppShell(
      tester,
      ItineraryListScreen.plansOf(
        TripGroup.fromTrips(plans).single,
        opening: plans.last,
      ),
    );
    await _settle(tester);
    final view = tester.widget<JourneyGraphView>(find.byType(JourneyGraphView));
    final ices = [
      for (final ride in view.graph.rides)
        if (ride.leg.displayName == 'ICE 91') ride,
    ];
    expect(ices.single.start, _ice(german).startTime);
    expect(ices.single.end, _ice(german).endTime);
    expect(ices.single.legs.map((leg) => leg.tripId).toSet(), hasLength(2));
    // It opens on the plan the rider comes from.
    expect(
      _ice(view.graph.itineraries[view.selected]).tripId,
      _ice(german).tripId,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
