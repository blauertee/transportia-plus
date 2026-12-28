import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/trip_plan_relations.dart';

import 'support/trip_plans_fixture.dart';

final Itinerary a = tripPlanA();
final Itinerary u5 = tripPlanU5();
final Itinerary b = tripPlanB();
final Itinerary c = tripPlanC();

String _ride(Leg leg) => leg.displayName ?? '';

void main() {
  group('a backup for a tight change', () {
    test('is "if you miss the change", at the station of the change', () {
      final relation = relatePlans(a, c);

      expect(relation.role, PlanRole.missedChange);
      expect(relation.wording, 'If you miss the change at Berlin Hbf');
    });

    test('is boarded at that change, on arriving there', () {
      final point = relatePlans(a, c).branchPoint!;

      expect(point.stationName, 'Berlin Hbf');
      expect(point.onArrival, isTrue);
      expect(_ride(a.legs[point.legIndex]), 'S5');
      expect(_ride(point.ride), 'ICE 91');
    });

    test('seen from the backup, the tight plan leaves the change earlier', () {
      final relation = relatePlans(c, a);

      expect(relation.role, PlanRole.earlierFromChange);
      expect(relation.wording, 'Earlier from Berlin Hbf');
      expect(_ride(relation.branchPoint!.ride), 'ICE 597');
    });
  });

  group('a plan sharing no ride', () {
    test('is described as a whole journey, by where it goes', () {
      final relation = relatePlans(a, b);

      expect(relation.role, PlanRole.later);
      expect(relation.via, 'Halle Hbf');
      expect(relation.wording, 'Later, via Halle Hbf');
      expect(relation.wordingBesideRides, 'Later, via Halle Hbf');
    });

    test('can still be boarded at the start and at the change', () {
      final relation = relatePlans(a, b);
      final points = relation.joiningPoints;

      expect(points.take(2).map((p) => p.stationName), [
        'Alexanderplatz',
        'Berlin Hbf',
      ]);
      expect(points.take(2).map((p) => _ride(p.ride)), ['S3', 'ICE 373']);
      expect(points.first.onArrival, isFalse);
      expect(points[1].onArrival, isTrue);
      // It parts at Berlin Hbf, the last place to catch its ICE 373.
      expect(_ride(relation.branchPoint!.ride), 'ICE 373');
    });

    test('a later tram at the last stop is a way on, not where it parts', () {
      final relation = relatePlans(a, c);
      expect(_ride(relation.joiningPoints.last.ride), '4');
      expect(_ride(relation.branchPoint!.ride), 'ICE 91');
    });

    test('without a station of its own, the line tells it apart', () {
      final relation = relatePlans(a, u5);

      expect(relation.role, PlanRole.later);
      expect(relation.via, 'U5');
      expect(relation.wording, 'Later, via U5');
      // Beside its ride badges, the U5 badge says it already.
      expect(relation.viaStation, isNull);
      expect(relation.wordingBesideRides, 'Later');
    });

    test('one that has left by the time the rider gets there is no point', () {
      // On B, every ride of A has already left wherever B could meet it.
      expect(relatePlans(b, a).joiningPoints, isEmpty);
    });

    test('starting somewhere else says where', () {
      final relation = relatePlans(a, b, startsElsewhere: true);

      expect(relation.role, PlanRole.elsewhere);
      expect(relation.wording, 'From Alexanderplatz');
    });

    test('leaving at about the same time is just another way', () {
      final relation = relatePlans(a, a);
      // Every ride shared to the end: not a branch, and no joining point.
      expect(relation.joiningPoints, isEmpty);
      expect(relation.role, PlanRole.other);
    });
  });

  group('a plan parting at a change whose stops share no parent', () {
    // Both ride A's S5 and ICE 597 to Leipzig Hbf; the other walks to a
    // tram stop of its own and takes a later tram.
    final parting = tripPlanATramFromAnotherStop();

    test('parts where it gets off the rides both share', () {
      final relation = relatePlans(a, parting);
      final point = relation.branchPoint!;

      expect(relation.role, PlanRole.missedChange);
      expect(point.onArrival, isTrue);
      expect(_ride(a.legs[point.legIndex]), 'ICE 597');
      expect(point.stationName, 'Leipzig Hbf');
      expect(point.ride.tripId, 'later-tram');
      // 290 m at walking pace, not the planner's padded 5 min.
      expect(point.walk.inMinutes, 4);
    });

    test('seen from the other side, it parts there too', () {
      final point = relatePlans(parting, a).branchPoint!;

      expect(_ride(parting.legs[point.legIndex]), 'ICE 597');
      expect(_ride(point.ride), '4');
    });
  });
}
