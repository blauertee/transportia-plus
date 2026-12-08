import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/trip_group.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/services/itinerary_refresh_service.dart';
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

Future<void> _pump(WidgetTester tester, Widget child) {
  return tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(),
        child: Align(alignment: Alignment.topCenter, child: child),
      ),
    ),
  );
}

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
      find.textContaining(RegExp('^Plan C no longer works · ICE 91 left at')),
      findsOneWidget,
    );
    expect(find.textContaining('Plan B no longer works'), findsNothing);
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
}
