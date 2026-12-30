import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';

import '../../support/opaque_id.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('test/fixtures/transitous/$name').readAsStringSync())
        as Map<String, dynamic>;

/// What the id of the journey in [name] says of its ways, in seconds.
List<(String, int)> _ways(String name) => [
  for (final leg in ItineraryId.tryDecode(_json(name)['id'] as String)!.legs)
    (leg.mode, leg.takes.inSeconds),
];

/// The legs of [id], without what the server says differently in the two
/// forms: a walk is `scheduled` in its ids and not in its answers.
List<Map<String, dynamic>> _legsOf(ItineraryId id) => [
  for (final leg in id.legs)
    leg.isRide ? leg.toJson() : (leg.toJson()..remove('scheduled')),
];

void main() {
  group('the id a server gave', () {
    test('holds the same legs as the structured one', () {
      final journeys = (_json('plan_trip_plans.json')['itineraries'] as List)
          .cast<Map<String, dynamic>>();
      expect(journeys, isNotEmpty);
      for (final journey in journeys.map(Itinerary.fromJson)) {
        expect(
          _legsOf(ItineraryId.tryDecode(journey.id!)!),
          _legsOf(ItineraryId.fromItinerary(journey)),
        );
      }
    });

    test('has the way to a shared vehicle, on it and from it as one leg', () {
      expect(_ways('plan_itinerary_rental.json'), [
        ('RENTAL', 1020),
        ('SUBWAY', 180),
        ('WALK', 120),
      ]);
      expect(_ways('plan_itinerary_rental_both.json'), [
        ('RENTAL', 840),
        ('SUBWAY', 360),
        ('RENTAL', 180),
      ]);
    });

    test('has the drive and the walk from the car as one leg', () {
      expect(_ways('plan_itinerary_car_parking.json'), [
        ('CAR_PARKING', 720),
        ('REGIONAL_RAIL', 1080),
        ('WALK', 1140),
      ]);
    });

    test('is read in the URL alphabet and without padding too', () {
      final id = _json('plan_itinerary_rental.json')['id'] as String;
      final read = ItineraryId.tryDecode(id)!.toJson();
      final url = id.replaceAll('+', '-').replaceAll('/', '_');
      expect(ItineraryId.tryDecode(url.replaceAll('=', ''))!.toJson(), read);
    });
  });

  group('the ways at the ends', () {
    const quarter = Duration(minutes: 15);

    test('are the legs without a trip before and after the rides', () {
      final id = ItineraryId(
        legs: [idLeg('RENTAL', quarter), idRide(), idLeg('WALK', quarter)],
      );
      expect(id.firstMile?.mode, 'RENTAL');
      expect(id.lastMile?.mode, 'WALK');
    });

    test('are none from station to station', () {
      final id = ItineraryId(legs: [idRide()]);
      expect(id.firstMile, isNull);
      expect(id.lastMile, isNull);
    });

    test('are none when nothing is ridden, or there is nothing at all', () {
      final direct = ItineraryId(legs: [idLeg('RENTAL', quarter)]);
      expect(direct.firstMile, isNull);
      expect(direct.lastMile, isNull);
      expect(const ItineraryId(legs: []).firstMile, isNull);
      expect(const ItineraryId(legs: []).lastMile, isNull);
    });
  });

  group('an id of a newer server', () {
    final legs = [idLeg('RENTAL', const Duration(minutes: 9)), idRide()];

    test('is read past what it adds', () {
      final id = opaqueId(
        legs,
        legExtra: [
          ...protoBytes(15, utf8.encode('a provider')),
          ...protoInt(16, 300),
          // A fixed64 and a fixed32.
          ...[17 << 3 & 0x7f | 0x80 | 1, 1, 0, 0, 0, 0, 0, 0, 0, 0],
          ...[18 << 3 & 0x7f | 0x80 | 5, 1, 0, 0, 0, 0],
        ],
        extra: protoInt(2, 7),
      );
      expect(
        ItineraryId.tryDecode(id)?.toJson(),
        ItineraryId(legs: legs).toJson(),
      );
    });

    test('is not read when a field means something else now', () {
      for (final changed in [
        protoInt(11, 4), // the mode as a number
        protoBytes(9, utf8.encode('2026-12-31')), // the start as text
        protoBytes(4, const [1]), // a coordinate as bytes
      ]) {
        expect(ItineraryId.tryDecode(opaqueId(legs, legExtra: changed)), null);
      }
      expect(ItineraryId.tryDecode(base64.encode(protoInt(1, 5))), isNull);
    });
  });

  test('an id that is none is not read, and nothing is thrown', () {
    final real = _json('plan_itinerary_rental.json')['id'] as String;
    final bytes = base64.decode(real);
    final ride = idRide();
    for (final id in [
      '',
      'abc',
      'abcd',
      'not an id!',
      'ü',
      base64.encode(utf8.encode('{"legs":[]}')),
      // A length far past the end, and a number that never ends.
      base64.encode(const [0x0a, 0xff, 0xff, 0xff, 0x7f]),
      base64.encode(List.filled(40, 0xff)),
      // Text that isn't.
      opaqueId([ride], legExtra: protoBytes(11, const [0xc3, 0x28])),
      // No mode, no time, a time no calendar has.
      opaqueId([idLeg('', Duration.zero)]),
      opaqueId([ride], legExtra: protoInt(9, 0)),
      opaqueId([ride], legExtra: protoInt(10, 1 << 60)),
    ]) {
      expect(ItineraryId.tryDecode(id), isNull, reason: id);
    }
    // Cut off anywhere, it reads as nothing or as the legs that are whole.
    for (var end = 0; end < bytes.length; end++) {
      final cut = ItineraryId.tryDecode(base64.encode(bytes.sublist(0, end)));
      expect(cut?.legs.length ?? 0, lessThan(3), reason: 'cut at $end');
    }
  });
}
