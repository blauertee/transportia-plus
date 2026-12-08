import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/trip_plan_summary.dart';

import 'support/trip_plans_fixture.dart';

void main() {
  final a = SavedTrip.fromItinerary(itinerary: tripPlanA());
  final c = SavedTrip.fromItinerary(itinerary: tripPlanC());

  group('arrivalCost', () {
    final at = DateTime.utc(2030, 6, 1, 10);

    test('says later and earlier in the app\'s one duration format', () {
      expect(arrivalCost(at, at.add(const Duration(minutes: 30))), '+30m');
      expect(
        arrivalCost(at, at.add(const Duration(hours: 1, minutes: 31))),
        '+1h 31m',
      );
      expect(
        arrivalCost(at, at.subtract(const Duration(minutes: 12))),
        '12m earlier',
      );
    });

    test('says nothing within the minute', () {
      expect(arrivalCost(at, at.add(const Duration(seconds: 59))), isNull);
      expect(arrivalCost(at, at), isNull);
    });
  });

  group('summarizePlan', () {
    test('costs a plan against Plan A\'s arrival', () {
      expect(summarizePlan(a, c).cost, '+30m');
      expect(endsElsewhere(a, c), isFalse);
    });

    test('a plan ending somewhere else says where, not what it costs', () {
      final toPotsdam = SavedTrip.fromItinerary(
        itinerary: tripPlanC(),
        toName: 'Potsdam Hauptbahnhof',
        toLat: 52.3916,
        toLon: 13.0667,
      );

      expect(endsElsewhere(a, toPotsdam), isTrue);
      expect(summarizePlan(a, toPotsdam).cost, 'to Potsdam Hbf');
    });
  });
}
