import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/leg_zones.dart';

import '../support/zone_fixtures.dart';

const _london = 'Europe/London';
const _paris = 'Europe/Paris';

Map<String, dynamic> _leg(String? from, String? to, {String mode = 'WALK'}) => {
  'mode': mode,
  'startTime': '2026-12-29T11:00:00Z',
  'endTime': '2026-12-29T11:10:00Z',
  'duration': 600,
  'from': {'name': 'A', 'lat': 1.0, 'lon': 1.0, 'tz': ?from},
  'to': {'name': 'B', 'lat': 2.0, 'lon': 2.0, 'tz': ?to},
};

void main() {
  test('every place has its own', () {
    expect(zonesOfLegs([_leg(_london, _london), _leg(_london, _paris)]), [
      (from: _london, to: _london),
      (from: _london, to: _paris),
    ]);
  });

  test('an address has that of the stop next to it', () {
    expect(
      zonesOfLegs([
        _leg(null, _london),
        _leg(_london, _paris, mode: 'HIGHSPEED_RAIL'),
        _leg(_paris, null),
      ]),
      [
        (from: _london, to: _london),
        (from: _london, to: _paris),
        (from: _paris, to: _paris),
      ],
    );
  });

  test('two legs meet at one place, whichever of them names its zone', () {
    // Not that of the leg's other end, which is as near.
    expect(
      zonesOfLegs([
        _leg(_london, null, mode: 'HIGHSPEED_RAIL'),
        _leg(_paris, null),
      ]),
      [(from: _london, to: _paris), (from: _paris, to: _paris)],
    );
    expect(
      zonesOfLegs([
        _leg(null, _london),
        _leg(null, _paris, mode: 'HIGHSPEED_RAIL'),
      ]),
      [(from: _london, to: _london), (from: _london, to: _paris)],
    );
  });

  test('without any there is none, and no legs have none', () {
    expect(zonesOfLegs([_leg(null, null)]), [(from: null, to: null)]);
    expect(zonesOfLegs([]), isEmpty);
    expect(zonesOfLegs(['no leg']), [(from: null, to: null)]);
  });

  test('a journey’s places have them, and what is stored stays as it was', () {
    final json = {
      'duration': 1200,
      'startTime': '2026-12-29T11:00:00Z',
      'endTime': '2026-12-29T11:10:00Z',
      'transfers': 0,
      'legs': [_leg(null, _london), _leg(_london, null)],
    };
    final journey = Itinerary.fromJson(json);

    expect((journey.startTz, journey.endTz), (_london, _london));
    expect(
      ((json['legs'] as List).first as Map)['from'],
      isNot(contains('tz')),
    );
    // A walk moved with a late train is read again on its own.
    final walk = journey.legs.first.movedBy(const Duration(minutes: 3));
    expect(walk.from.tz, _london);
  });

  test('a saved trip knows them from its snapshot, also read back', () {
    final trip = SavedTrip.fromItinerary(itinerary: londonToParis());
    expect((trip.departureTz, trip.arrivalTz), (_london, _paris));

    final read = SavedTrip.fromJson(trip.toJson());
    expect((read.departureTz, read.arrivalTz), (_london, _paris));
  });
}
