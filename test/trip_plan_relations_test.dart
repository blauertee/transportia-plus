import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/utils/trip_plan_relations.dart';

/// `plan_trip_plans.json`: Alexanderplatz → Augustusplatz, Leipzig.
final Map<String, dynamic> _response =
    jsonDecode(
          File(
            'test/fixtures/transitous/plan_trip_plans.json',
          ).readAsStringSync(),
        )
        as Map<String, dynamic>;

List<Map<String, dynamic>> get _raw => [
  for (final it in _response['itineraries'] as List) it as Map<String, dynamic>,
];

/// S5, 3 min change at Berlin Hbf, ICE 597, tram 4.
final Itinerary a = ItineraryResponse.fromJson(_response).itineraries[0];

/// U5, ICE 91 half an hour after ICE 597, tram 4.
final Itinerary u5 = ItineraryResponse.fromJson(_response).itineraries[1];

/// S3, ICE 373 from Berlin Hbf, IC 2235 via Halle, tram 15.
final Itinerary b = ItineraryResponse.fromJson(_response).itineraries[2];

/// A's S5 to Berlin Hbf, then the U5 journey's ICE 91 onward: the backup
/// for A's tight change, as "Backup from here" would find it.
final Itinerary c = () {
  final aLegs = _raw[0]['legs'] as List;
  final u5Legs = _raw[1]['legs'] as List;
  final ice = u5Legs.indexWhere((l) => (l as Map)['displayName'] == 'ICE 91');
  final legs = [...aLegs.sublist(0, 3), ...u5Legs.sublist(ice)];
  return Itinerary.fromJson({
    ..._raw[1],
    'startTime': _raw[0]['startTime'],
    'legs': legs,
  });
}();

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
      expect(relation.wording, startsWith('Later, via Halle Hbf · leaves '));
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
}
