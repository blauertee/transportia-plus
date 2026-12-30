import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/walk_target.dart';

/// Every itinerary in the captures, wherever a response has it.
Iterable<Itinerary> _captured() sync* {
  Iterable<Map<String, dynamic>> within(Object? json) sync* {
    if (json is List) {
      for (final item in json) {
        yield* within(item);
      }
    } else if (json is Map<String, dynamic>) {
      if (json['legs'] is List) {
        yield json;
      } else {
        for (final value in json.values) {
          yield* within(value);
        }
      }
    }
  }

  final files = Directory(
    'test/fixtures/transitous',
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
  for (final file in files) {
    for (final json in within(jsonDecode(file.readAsStringSync()))) {
      yield Itinerary.fromJson(json);
    }
  }
}

/// Where each walk between two rides leads, by "off → on".
Map<String, WalkTarget> _walks() => {
  for (final itinerary in _captured())
    for (var i = 1; i < itinerary.legs.length - 1; i++)
      if (itinerary.legs[i].isStreet &&
          itinerary.legs[i - 1].isRide &&
          itinerary.legs[i + 1].isRide)
        '${itinerary.legs[i - 1].to.name} → ${itinerary.legs[i + 1].from.name}':
            WalkTarget.between(
              itinerary.legs[i - 1].to,
              itinerary.legs[i + 1].from,
            ),
};

const double _lat = 52.5251;
const double _lon = 13.3694;

/// A place [north] metres from the main station.
TransitPlace _place(String name, {double north = 0, String? stopId}) =>
    TransitPlace(
      name: name,
      lat: _lat + north / 111195,
      lon: _lon,
      stopId: stopId,
    );

String? _another(WalkTarget target) =>
    target is AnotherStation ? target.name : null;

void main() {
  group('the walks in the captures', () {
    final walks = _walks();

    test('to another station have its name', () {
      expect(
        {
          for (final MapEntry(:key, :value) in walks.entries)
            if (value is AnotherStation) key: value.name,
        },
        {
          'Paris-Nord → Paris Est': 'Paris Est',
          'Bercy → Paris (Bercy Seine)': 'Paris (Bercy Seine)',
          'Prague (Central Bus Station Florenc) → Florenc': 'Florenc',
          'Prague (Na Knížecí in Ostrovského street) → Anděl': 'Anděl',
          'München Hbf → ZOB': 'ZOB',
          // One station, whose names leave that in doubt.
          'S Südkreuz Bhf (Berlin) → Berlin Südkreuz': 'Berlin Südkreuz',
          'Flughafen Köln/Bonn Bf → Cologne - Airport Bus Station':
              'Cologne - Airport Bus Station',
          'Pittsburgh Intermodal Station → Pittsburgh Amtrak Station':
              'Pittsburgh Amtrak Station',
        },
      );
    });

    test('to another part of the station have only that', () {
      expect(
        {
          for (final MapEntry(:key, :value) in walks.entries)
            if (value is StationPart) key: value.name,
        },
        {'Leipzig Hbf → Leipzig, Hauptbahnhof (Tram/Bus)': 'Tram/Bus'},
      );
    });

    test('within a station two feeds spell differently have no name', () {
      for (final walk in [
        'Offenburg → Offenburg Bahnhof',
        'Freiburg Hauptbahnhof → Freiburg (im Breisgau) central station',
        'Paris-Nord → Gare du Nord',
        'Gare de l\'Est → Paris Est',
        'Rotterdam → Rotterdam Centraal',
        'Amsterdam Zuid → Amsterdam, Station Zuid',
      ]) {
        expect(walks[walk], isA<SameStation>(), reason: walk);
      }
    });
  });

  test('one name put differently is one station only close by', () {
    WalkTarget at(double north) => WalkTarget.between(
      _place('Berlin Hauptbahnhof'),
      _place('Berlin central station', north: north),
    );
    expect(at(kSameStationMetres - 1), isA<SameStation>());
    expect(at(kSameStationMetres + 1), isA<AnotherStation>());
  });

  test('one id is one station, whatever the names say', () {
    expect(
      WalkTarget.between(
        _place('Berlin Hbf', stopId: 'de-DELFI_de:11000:900003201'),
        _place('Europaplatz', north: 900, stopId: 'de-VBB_de:11000:900003201'),
      ),
      isA<SameStation>(),
    );
  });

  group('one station to a rider', () {
    // Both ways round: it is no walk, which has a direction.
    bool isOne(TransitPlace a, TransitPlace b) {
      expect(isOneStation(b, a), isOneStation(a, b));
      return isOneStation(a, b);
    }

    final sBahn = _place(
      'S+U Berlin Hauptbahnhof',
      stopId: 'de-VBB_de:11000:900003201',
    );

    test('is one two feeds have by different ids', () {
      expect(
        isOne(
          sBahn,
          _place(
            'S+U Berlin Hauptbahnhof',
            north: 60,
            stopId: 'de-DELFI_de:11000:900003200',
          ),
        ),
        isTrue,
      );
      expect(
        isOne(sBahn, _place('Berlin Hbf', north: 60, stopId: '8011160')),
        isTrue,
      );
    });

    test('is no other of the same name far away', () {
      TransitPlace at(double north) =>
          _place('Hauptbahnhof', north: north, stopId: 'stop at $north');
      expect(isOne(at(0), at(kSameStationMetres - 1)), isTrue);
      expect(isOne(at(0), at(kSameStationMetres + 1)), isFalse);
    });

    test('is not the start of the same name, nor the tram stop outside', () {
      const name = 'S+U Berlin Hauptbahnhof';
      expect(isOne(sBahn, _place(name)), isFalse);
      expect(
        isOne(
          _place('Leipzig Hbf', stopId: 'train'),
          _place('Leipzig, Hauptbahnhof (Tram/Bus)', stopId: 'tram'),
        ),
        isFalse,
      );
    });

    test('is not the next station, close as it is', () {
      expect(
        isOne(
          _place('Paris-Nord', stopId: 'nord'),
          _place('Paris Est', north: 200, stopId: 'est'),
        ),
        isFalse,
      );
    });

    test('has a name, or an id both know', () {
      expect(isOne(_place('', stopId: 'a'), _place('', stopId: 'b')), isFalse);
      expect(isOne(_place('', stopId: 'a'), _place('', stopId: 'a')), isTrue);
    });
  });

  test('two coach stops of one town keep what tells them apart', () {
    expect(
      _another(
        WalkTarget.between(
          _place('Paris (Bercy Seine)'),
          _place('Paris (Gallieni)', north: 4000),
        ),
      ),
      'Paris (Gallieni)',
    );
  });

  test('a stop has no town in its name', () {
    expect(
      _another(
        WalkTarget.between(
          _place('Berlin Hbf'),
          _place('S+U Friedrichstr. Bhf (Berlin)', north: 1200),
        ),
      ),
      'S+U Friedrichstr. Bhf',
    );
  });

  test('a place without a name is not told apart', () {
    expect(
      WalkTarget.between(_place(''), _place('Berlin Hbf', north: 900)),
      isA<SameStation>(),
    );
    expect(
      WalkTarget.between(_place('Berlin Hbf'), _place('', north: 900)),
      isA<SameStation>(),
    );
  });

  test('the name on the page stands in for the feed’s', () {
    expect(
      WalkTarget.between(
        _place('U Alexanderplatz (Berlin)', stopId: 'a'),
        _place('Berlin Hbf', north: 250, stopId: 'b'),
        fromName: 'Hauptbahnhof',
      ),
      isA<SameStation>(),
    );
  });

  group('a place that is no stop', () {
    final stop = _place(
      'S+U Alexanderplatz Bhf (Berlin)',
      north: 100,
      stopId: 'de-VBB_de:11000:900100003:2:53',
    );

    test('is another one than the station of its name', () {
      expect(
        _another(
          WalkTarget.between(
            _place('START'),
            stop,
            fromName: 'S+U Alexanderplatz Bhf (Berlin)',
          ),
        ),
        'S+U Alexanderplatz Bhf',
      );
    });

    test('is left for a station though it has no name', () {
      expect(
        _another(WalkTarget.between(_place(''), stop)),
        'S+U Alexanderplatz Bhf',
      );
    });

    test('is walked to from a station', () {
      expect(
        _another(WalkTarget.between(stop, _place('Alexanderplatz'))),
        'Alexanderplatz',
      );
    });
  });

  test('a trip that starts at a stop has its name once', () {
    expect(
      WalkTarget.between(
        _place(
          'S+U Alexanderplatz Bhf (Berlin)',
          stopId: 'de-VBB_de:11000:900100003::1',
        ),
        _place(
          'S+U Alexanderplatz Bhf (Berlin)',
          north: 306,
          stopId: 'de-VBB_de:11000:900100003:2:53',
        ),
      ),
      isA<SameStation>(),
    );
  });

  test('every first walk from a point in the captures leads to a station', () {
    final first = [
      for (final itinerary in _captured())
        if (itinerary.legs.length > 1 &&
            itinerary.legs.first.mode == 'WALK' &&
            itinerary.legs.first.fromName == 'START' &&
            itinerary.legs[1].isRide)
          WalkTarget.between(
            itinerary.legs.first.from,
            itinerary.legs[1].from,
            fromName: itinerary.legs[1].fromName,
          ),
    ];
    expect(first, isNotEmpty);
    expect(first, everyElement(isA<AnotherStation>()));
  });
}
