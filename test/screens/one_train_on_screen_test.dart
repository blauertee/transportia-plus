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
import 'package:transportia/widgets/journey/journey_graph_view.dart';

import '../support/app_shell.dart';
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
  final (:german, :austrian) = oneSearch(
    germanLate: const Duration(minutes: 11),
  );

  testWidgets('Plan A runs as late as the same train does in Plan B', (
    tester,
  ) async {
    // The server knows Plan A's own ICE as on time, as its timetable does.
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode(austrian.sourceJson),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    await pumpInAppShell(
      tester,
      const Text('home'),
      size: const Size(400, 1600),
    );
    final plans = plansOf([austrian, german]);
    await tester.runAsync(() async {
      await SavedTripsService.saveTrip(plans.first);
      await SavedTripsService.saveTrip(
        plans.last,
        into: SavedTripsService.savedTripsListenable.value.single.group,
      );
    });
    final a = SavedTripsService.savedTripsListenable.value.firstWhere(
      (plan) => plan.letter == 'A',
    );
    unawaited(
      tester
          .element(find.text('home'))
          .open(
            ItineraryDetailScreen(
              itinerary: a.itinerary,
              savedTrip: a,
              now: DateTime.utc(2027, 1, 4, 8, 30),
            ),
          ),
    );
    await _settle(tester);

    // 09:56 and 11:12 by the timetable: the tram at 11:19 is gone.
    expect(find.textContaining('10:07'), findsWidgets);
    expect(find.textContaining('11:23'), findsWidgets);
    final kept = SavedTripsService.savedTripsListenable.value
        .firstWhere((plan) => plan.id == a.id)
        .itinerary;
    expect(_ice(kept).tripId, _ice(austrian).tripId);
    expect(_ice(kept).realTime, isFalse, reason: 'only its own is stored');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the Mesh of the trip draws one bar at one time', (tester) async {
    final plans = plansOf([austrian, german]);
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
