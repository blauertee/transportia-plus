import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/via_stops.dart';

import '../support/journey_fixtures.dart';

ViaStopOption _via(FixturePlace place, {int stay = 0}) => ViaStopOption(
  stopId: place.stopId!,
  name: place.name,
  minimumStay: Duration(minutes: stay),
  lat: place.lat,
  lon: place.lon,
);

GraphStation _station(FixturePlace place) => GraphStation(
  id: place.stopId!,
  name: place.name,
  lat: place.lat,
  lon: place.lon,
);

/// Potsdam → Hauptbahnhof, calling at Zoo; ten minutes there; on to
/// Alexanderplatz; six minutes; on to Ostkreuz.
Itinerary _journey() {
  final json = journeyJson(
    departure: DateTime.utc(2030, 6, 1, 9),
    rides: const [
      FixtureRide(
        potsdam,
        hauptbahnhof,
        tripId: 're1',
        changeAfter: Duration(minutes: 10),
      ),
      FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's5'),
      FixtureRide(alexanderplatz, ostkreuz, tripId: 's7'),
    ],
  );
  ((json['legs'] as List).first as Map)['intermediateStops'] = [zoo.json()];
  return Itinerary.fromJson(json);
}

void main() {
  final journey = _journey();
  final [re1, s5, s7] = journey.legs.where((leg) => leg.isRide).toList();

  List<String> names(OpenVias open) => [for (final via in open.stops) via.name];

  /// What a backup from where [ride] gets off still has to go through.
  OpenVias after(Leg ride, List<ViaStopOption> own) => viaStopsLeft(
    own: own,
    kept: RideLock(journey, ride).rides,
    seam: ride.to,
  );

  /// What the ways to [ride] still have to go through.
  OpenVias before(Leg ride, List<ViaStopOption> own) => viaStopsLeft(
    own: own,
    kept: RideLock(journey, ride).ridesFrom,
    seam: ride.from,
  );

  test('nothing wanted, nothing sent', () {
    expect(viaStopsLeft(own: const []).stops, isEmpty);
    expect(viaStopsLeft(own: const []).stay, Duration.zero);
  });

  group('a backup', () {
    test('goes through a via stop after the locked ride', () {
      expect(names(after(re1, [_via(alexanderplatz)])), ['Alexanderplatz']);
    });

    test('leaves out one before it, where the rider changed', () {
      expect(after(s5, [_via(hauptbahnhof)]).stops, isEmpty);
    });

    test('leaves out one the rider only rides through', () {
      expect(after(re1, [_via(zoo)]).stops, isEmpty);
      expect(after(re1, [_via(hauptbahnhof)]).stops, isEmpty);
    });

    test('still goes through one ridden through where a stay is asked', () {
      final open = after(re1, [_via(zoo, stay: 5)]);
      expect(names(open), ['Zoologischer Garten']);
      expect(open.stops.single.minimumStay, const Duration(minutes: 5));
      expect(open.stay, Duration.zero);
    });

    test('leaves out one stayed at for long enough', () {
      expect(after(s5, [_via(hauptbahnhof, stay: 10)]).stops, isEmpty);
      expect(names(after(s5, [_via(hauptbahnhof, stay: 11)])), [
        'Berlin Hauptbahnhof',
      ]);
    });

    test('waits out the stay where the locked ride gets off', () {
      final open = after(re1, [_via(hauptbahnhof, stay: 20)]);
      expect(open.stops, isEmpty);
      expect(open.stay, const Duration(minutes: 20));
    });

    test('staying on the ride further passes that stop too', () {
      OpenVias stayingTo(ViaStopOption own) => viaStopsLeft(
        own: [own],
        kept: RideLock(journey, re1).rides,
        seam: s5.to,
      );

      expect(stayingTo(_via(alexanderplatz)).stops, isEmpty);
      expect(stayingTo(_via(hauptbahnhof)).stops, isEmpty);
      // Not got off at any more, so not stayed at either.
      final stay = stayingTo(_via(hauptbahnhof, stay: 20));
      expect(names(stay), ['Berlin Hauptbahnhof']);
      expect(stay.stay, Duration.zero);
    });
  });

  group('ways to catch a ride', () {
    test('go through a via stop before it', () {
      expect(names(before(s5, [_via(zoo)])), ['Zoologischer Garten']);
    });

    test('leave out one on the ride or after it', () {
      expect(before(s5, [_via(alexanderplatz)]).stops, isEmpty);
      expect(before(re1, [_via(zoo), _via(ostkreuz)]).stops, isEmpty);
    });

    test('get there early enough to stay where it is boarded', () {
      final open = before(s5, [_via(hauptbahnhof, stay: 20)]);
      expect(open.stops, isEmpty);
      expect(open.stay, const Duration(minutes: 20));
    });
  });

  group('a locked station', () {
    test('goes where the journey it was locked on passes it', () {
      List<String> through(FixturePlace own, FixturePlace locked) => names(
        viaStopsLeft(
          own: [_via(own)],
          locked: [_station(locked)],
          along: journey,
        ),
      );

      expect(through(alexanderplatz, zoo), [
        'Zoologischer Garten',
        'Alexanderplatz',
      ]);
      expect(through(zoo, alexanderplatz), [
        'Zoologischer Garten',
        'Alexanderplatz',
      ]);
    });

    test('goes last where no journey says', () {
      expect(
        names(
          viaStopsLeft(own: [_via(alexanderplatz)], locked: [_station(zoo)]),
        ),
        ['Alexanderplatz', 'Zoologischer Garten'],
      );
    });

    test('goes before one locked earlier, where it is passed first', () {
      expect(
        names(
          viaStopsLeft(
            own: const [],
            locked: [_station(alexanderplatz), _station(zoo)],
            along: journey,
          ),
        ),
        ['Zoologischer Garten', 'Alexanderplatz'],
      );
    });

    test('that is a via stop already is sent once, with its stay', () {
      final open = viaStopsLeft(
        own: [_via(hauptbahnhof, stay: 10)],
        locked: [_station(hauptbahnhof)],
        along: journey,
      );
      expect(names(open), ['Berlin Hauptbahnhof']);
      expect(open.stops.single.minimumStay, const Duration(minutes: 10));
    });

    test('the kept rides pass is not sent', () {
      final open = viaStopsLeft(
        own: const [],
        locked: [_station(zoo)],
        kept: RideLock(journey, re1).rides,
        seam: re1.to,
      );
      expect(open.stops, isEmpty);
    });
  });

  test('the rider\'s own via stops keep their order', () {
    expect(
      names(
        viaStopsLeft(
          own: [_via(ostkreuz), _via(zoo)],
          locked: [_station(alexanderplatz)],
          along: journey,
        ),
      ),
      ['Alexanderplatz', 'Ostkreuz', 'Zoologischer Garten'],
    );
  });
}
