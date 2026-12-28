import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/geo_file_format.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/utils/file_too_large.dart';
import 'package:transportia/utils/place_files/place_files.dart';

final _now = DateTime.utc(2026, 12, 21, 9);

/// Hauptbahnhof saved as a stop and renamed, Alexanderplatz as it was
/// searched: between them every field an export carries.
final _saved = [
  FavoritePlace(
    id: 'fav_1',
    name: 'Berlin Hauptbahnhof',
    label: 'Work',
    type: 'STOP',
    stopId: 'de:11000:900003201',
    lat: 52.525,
    lon: 13.369,
    addedAt: DateTime.utc(2026, 1, 2, 3, 4),
    iconName: 'lucide:briefcase',
  ),
  FavoritePlace(
    id: 'fav_2',
    name: 'Alexanderplatz',
    lat: 52.5219,
    lon: 13.4132,
    addedAt: DateTime.utc(2026, 5, 6),
  ),
];

Uint8List _bytes(String text) => utf8.encode(text);

/// A KML of one pin at [coordinates], "lon,lat".
String _kmlPin(String name, String coordinates) =>
    '<kml><Placemark><name>$name</name>'
    '<Point><coordinates>$coordinates</coordinates></Point>'
    '</Placemark></kml>';

/// A zip of [files], their text by name.
Uint8List _kmz(Map<String, String> files) {
  final archive = Archive();
  for (final MapEntry(key: name, value: text) in files.entries) {
    archive.add(ArchiveFile.bytes(name, _bytes(text)));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Rewrites what the zip's directory says its one file unpacks to.
void _declareUnpackedSize(Uint8List zip, int size) {
  const directoryEntry = 0x02014b50; // "PK\x01\x02"
  const unpackedSizeOffset = 24;
  final data = ByteData.sublistView(zip);
  final entry = Iterable<int>.generate(
    zip.length - 4,
  ).lastWhere((at) => data.getUint32(at, Endian.little) == directoryEntry);
  data.setUint32(entry + unpackedSizeOffset, size, Endian.little);
}

void main() {
  group('a file Transportia+ wrote comes back whole', () {
    for (final format in GeoFileFormat.values) {
      test(format.label, () {
        final back = decodePlaces(encodePlaces(_saved, format), now: _now);

        expect(back, hasLength(2));
        final work = back[0];
        expect(work.name, 'Berlin Hauptbahnhof');
        expect(work.label, 'Work');
        expect(work.displayName, 'Work');
        expect(work.type, 'STOP');
        expect(work.stopId, 'de:11000:900003201');
        expect(work.iconName, 'lucide:briefcase');
        expect(work.lat, 52.525);
        expect(work.lon, 13.369);
        expect(work.addedAt, DateTime.utc(2026, 1, 2, 3, 4));

        final alex = back[1];
        expect(alex.name, 'Alexanderplatz');
        expect(alex.label, isNull);
        expect(alex.type, 'PLACE');
        expect(alex.stopId, isNull);
        expect(alex.iconName, FavoritePlace.defaultIconName);
      });
    }

    test('under new ids, so nothing saved is overwritten', () {
      final back = decodePlaces(
        encodePlaces(_saved, GeoFileFormat.kml),
        now: _now,
      );
      expect(back.map((place) => place.id), isNot(contains('fav_1')));
      expect(back.map((place) => place.id).toSet(), hasLength(2));
    });

    test('other apps see the name the rider gave it', () {
      final kml = utf8.decode(encodePlaces(_saved, GeoFileFormat.kml));
      expect(kml, contains('<name>Work</name>'));
      expect(kml, contains('<coordinates>13.369,52.525</coordinates>'));

      final json = jsonDecode(
        utf8.decode(encodePlaces(_saved, GeoFileFormat.geoJson)),
      );
      expect(json['features'][0]['properties']['name'], 'Work');
      expect(json['features'][0]['geometry']['coordinates'], [13.369, 52.525]);
    });

    test('a KMZ is a zip with doc.kml in it', () {
      final kmz = encodePlaces(_saved, GeoFileFormat.kmz);
      final archive = ZipDecoder().decodeBytes(kmz);
      expect(archive.files.map((file) => file.name), ['doc.kml']);
    });

    test('without the time zone, which is this app’s own affair', () {
      final withZones = [
        for (final place in _saved) place.copyWith(tz: 'Europe/Berlin'),
      ];
      for (final format in [GeoFileFormat.kml, GeoFileFormat.gpx]) {
        expect(
          utf8.decode(encodePlaces(withZones, format)),
          utf8.decode(encodePlaces(_saved, format)),
        );
      }
      final file = encodePlaces(withZones, GeoFileFormat.geoJson);
      expect(utf8.decode(file), isNot(contains('Europe/Berlin')));
      expect(decodePlaces(file, now: _now).first.tz, isNull);
    });

    test('nothing saved makes a file with no pins', () {
      for (final format in GeoFileFormat.values) {
        expect(decodePlaces(encodePlaces(const [], format), now: _now), []);
      }
    });
  });

  group('files from other apps', () {
    test('KML: pins in folders, lines and areas left out', () {
      final places = decodePlaces(
        _bytes('''<?xml version="1.0" encoding="UTF-8"?>
<!-- exported -->
<kml xmlns="http://www.opengis.net/kml/2.2" xmlns:gx="http://www.google.com/kml/ext/2.2">
<Document><name>Berlin</name>
  <Folder><name>Sights</name>
    <Placemark><name>Fernsehturm</name><styleUrl>#red</styleUrl>
      <ExtendedData><Data name="rating"><value>5</value></Data></ExtendedData>
      <Point><coordinates>
        13.4094,52.5208,368
      </coordinates></Point></Placemark>
    <Placemark><name>Spree walk</name>
      <LineString><coordinates>13.40,52.51 13.41,52.52</coordinates></LineString></Placemark>
  </Folder>
  <Placemark><name>Tempelhofer Feld</name>
    <Polygon><outerBoundaryIs><LinearRing><coordinates>13.39,52.47 13.42,52.47 13.40,52.48 13.39,52.47</coordinates></LinearRing></outerBoundaryIs></Polygon></Placemark>
  <Placemark><MultiGeometry><Point><coordinates>13.3777,52.5163</coordinates></Point></MultiGeometry></Placemark>
</Document></kml>'''),
        now: _now,
      );

      expect(places.map((place) => place.name), ['Fernsehturm', 'Unnamed pin']);
      final tower = places.first;
      expect(tower.lat, 52.5208);
      expect(tower.lon, 13.4094);
      expect(tower.type, 'PLACE');
      expect(tower.iconName, FavoritePlace.defaultIconName);
      expect(tower.addedAt, _now);
    });

    test('a KMZ whose KML is not called doc.kml', () {
      final kml = _bytes(
        '<kml><Placemark><name>Museumsinsel</name>'
        '<Point><coordinates>13.3989,52.5169</coordinates></Point>'
        '</Placemark></kml>',
      );
      final kmz = ZipEncoder().encodeBytes(
        Archive()
          ..add(ArchiveFile.bytes('files/icon.png', [1, 2, 3]))
          ..add(ArchiveFile.bytes('files/berlin.kml', kml)),
      );
      final places = decodePlaces(kmz, now: _now);
      expect(places.single.name, 'Museumsinsel');
    });

    test('a KMZ of several lists, as CoMaps and Organic Maps export them', () {
      final kmz = _kmz({
        'doc.kml':
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<kml xmlns="http://earth.google.com/kml/2.0"><Document>'
            '<name>CoMaps Bookmarks and Tracks</name>'
            '<NetworkLink><name>Sights</name>'
            '<Link><href>files/Sights.kml</href></Link></NetworkLink>'
            '<NetworkLink><name>CoMaps_1</name>'
            '<Link><href>files/CoMaps_1.kml</href></Link></NetworkLink>'
            '</Document></kml>',
        'files/Sights.kml': _kmlPin('Fernsehturm', '13.4094,52.5208'),
        'files/CoMaps_1.kml': _kmlPin('Museumsinsel', '13.3989,52.5169'),
      });
      final places = decodePlaces(kmz, now: _now);
      expect(places.map((place) => place.name), [
        'Fernsehturm',
        'Museumsinsel',
      ]);
      expect(places.map((place) => place.id).toSet(), hasLength(2));
    });

    test('a KMZ zipped on macOS, with its hidden files', () {
      final kmz = _kmz({
        'doc.kml': _kmlPin('Fernsehturm', '13.4094,52.5208'),
        '__MACOSX/._doc.kml': 'Mac OS X',
      });
      expect(decodePlaces(kmz, now: _now).single.name, 'Fernsehturm');
    });

    test('GPX: waypoints only, not route or track points', () {
      final places = decodePlaces(
        _bytes('''<?xml version="1.0"?>
<gpx version="1.0" creator="OsmAnd" xmlns="http://www.topografix.com/GPX/1/0">
  <wpt lat="52.5163" lon="13.3777"><ele>34</ele><name>Brandenburger Tor</name></wpt>
  <wpt lat="52.5051" lon="13.4397"/>
  <rte><rtept lat="52.50" lon="13.40"><name>Turn left</name></rtept></rte>
  <trk><trkseg><trkpt lat="52.51" lon="13.41"/></trkseg></trk>
</gpx>'''),
        now: _now,
      );
      expect(places.map((place) => place.name), [
        'Brandenburger Tor',
        'Unnamed pin',
      ]);
    });

    test('GeoJSON: Points, named by name or title', () {
      final collection = _bytes(
        jsonEncode({
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'geometry': {
                'type': 'Point',
                'coordinates': [13.4132, 52.5219],
              },
              'properties': {'title': 'Alexanderplatz', 'type': 'square'},
            },
            {
              'type': 'Feature',
              'geometry': {
                'type': 'LineString',
                'coordinates': [
                  [13.40, 52.51],
                  [13.41, 52.52],
                ],
              },
              'properties': {'name': 'A walk'},
            },
            {'type': 'Feature', 'geometry': null, 'properties': null},
          ],
        }),
      );
      final places = decodePlaces(collection, now: _now);
      expect(places.single.name, 'Alexanderplatz');
      // Another app's "type" is not a place type.
      expect(places.single.type, 'PLACE');

      final feature = _bytes(
        jsonEncode({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [13.3777, 52.5163],
          },
          'properties': {'name': 'Brandenburger Tor'},
        }),
      );
      expect(decodePlaces(feature, now: _now).single.name, 'Brandenburger Tor');

      final point = _bytes('{"type":"Point","coordinates":[13.3777,52.5163]}');
      expect(decodePlaces(point, now: _now).single.name, 'Unnamed pin');
    });

    group('GeoJSON: a pin named by', () {
      String nameOf(Map<String, Object?> properties) => decodePlaces(
        _bytes(
          jsonEncode({
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              'coordinates': [13.4094, 52.5208],
            },
            'properties': properties,
          }),
        ),
        now: _now,
      ).single.name;

      final cases = <String, Map<String, Object?>>{
        'label': {'label': 'Fernsehturm'},
        'Google Takeout': {
          'date': '2026-01-02T03:04:05Z',
          'google_maps_url': 'http://maps.google.com/?cid=1',
          'location': {
            'address': 'Panoramastraße 1A, Berlin',
            'country_code': 'DE',
            'name': 'Fernsehturm',
          },
        },
        'an older Google Takeout': {
          'Google Maps URL': 'http://maps.google.com/?cid=1',
          'Location': {'Business Name': 'Fernsehturm', 'Country Code': 'DE'},
          'Title': 'Fernsehturm',
        },
        'name, before anything else': {
          'location': {'name': 'Alexanderplatz'},
          'label': 'A',
          'title': 'Sights',
          'name': 'Fernsehturm',
        },
        'label, when the name is blank': {'name': ' ', 'label': 'Fernsehturm'},
      };
      for (final MapEntry(key: source, value: properties) in cases.entries) {
        test(source, () => expect(nameOf(properties), 'Fernsehturm'));
      }

      test('nothing, for a pin dropped on Google Maps', () {
        expect(
          nameOf({'google_maps_url': 'http://maps.google.com/?q=52.5,13.4'}),
          'Unnamed pin',
        );
        expect(nameOf({'location': 'Berlin'}), 'Unnamed pin');
        expect(
          nameOf({
            'location': {'country_code': 'DE'},
          }),
          'Unnamed pin',
        );
      });
    });

    test('pins off the Earth, or at 0,0, are left out', () {
      final places = decodePlaces(
        _bytes(
          '<gpx><wpt lat="0" lon="0"><name>Null island</name></wpt>'
          '<wpt lat="152.5" lon="13.4"><name>Typo</name></wpt>'
          '<wpt lat="abc" lon="13.4"><name>Garbage</name></wpt>'
          '<wpt lat="52.5163" lon="13.3777"><name>Brandenburger Tor</name></wpt>'
          '</gpx>',
        ),
        now: _now,
      );
      expect(places.single.name, 'Brandenburger Tor');
    });

    test('an icon this app does not know falls back to the pin', () {
      final places = decodePlaces(
        _bytes(
          '<kml><Placemark><name>Fernsehturm</name><ExtendedData>'
          '<Data name="transportia:icon"><value>https://example.org/x.png</value></Data>'
          '</ExtendedData><Point><coordinates>13.4094,52.5208</coordinates>'
          '</Point></Placemark></kml>',
        ),
        now: _now,
      );
      expect(places.single.iconName, FavoritePlace.defaultIconName);
    });

    test('a byte order mark in front is read past', () {
      final bytes = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ..._bytes(
          '<gpx><wpt lat="52.5163" lon="13.3777"><name>Tor</name></wpt></gpx>',
        ),
      ]);
      expect(sniffPlaceFile(bytes), GeoFileFormat.gpx);
      expect(decodePlaces(bytes, now: _now).single.name, 'Tor');
    });
  });

  group('what is not a map file', () {
    final cases = {
      'nothing': Uint8List(0),
      'plain text': _bytes('Alexanderplatz 52.52 13.41'),
      'other XML': _bytes('<html><body>Alexanderplatz</body></html>'),
      'broken KML': _bytes('<kml><Placemark><name>Tor</kml>'),
      'broken JSON': _bytes('{"type": "FeatureCollection", "features": ['),
      'JSON that is not GeoJSON': _bytes('{"name": "Alexanderplatz"}'),
      'a zip without KML': ZipEncoder().encodeBytes(
        Archive()..add(ArchiveFile.bytes('photo.jpg', [1, 2, 3])),
      ),
    };
    for (final MapEntry(key: name, value: bytes) in cases.entries) {
      test(name, () {
        expect(
          () => decodePlaces(bytes, now: _now),
          throwsA(isA<UnreadablePlaceFile>()),
        );
      });
    }

    test('a map file without pins is read, and empty', () {
      expect(
        decodePlaces(_bytes('<kml><Document/></kml>'), now: _now),
        isEmpty,
      );
    });
  });

  group('a KMZ small enough to pick', () {
    Uint8List kmzOf(int unpackedBytes) => ZipEncoder().encodeBytes(
      Archive()..add(
        ArchiveFile.bytes(
          'doc.kml',
          Uint8List(unpackedBytes)
            ..fillRange(0, unpackedBytes, 0x20)
            ..setAll(0, _bytes('<kml/>')),
        ),
      ),
    );

    test('that unpacks past the limit is refused as too large', () {
      final kmz = kmzOf(FileTooLarge.limitBytes + 1);
      expect(kmz.length, lessThan(FileTooLarge.limitBytes));
      expect(() => decodePlaces(kmz, now: _now), throwsA(isA<FileTooLarge>()));
    });

    test('whose KMLs only together unpack past the limit is refused', () {
      final half = '<kml/>'.padRight(FileTooLarge.limitBytes ~/ 2 + 1);
      final kmz = _kmz({'files/a.kml': half, 'files/b.kml': half});
      expect(() => decodePlaces(kmz, now: _now), throwsA(isA<FileTooLarge>()));
    });

    test('that unpacks to the limit exactly is read', () {
      expect(decodePlaces(kmzOf(FileTooLarge.limitBytes), now: _now), isEmpty);
    });

    test('that unpacks to more than it says is not unpacked whole', () {
      final kmz = kmzOf(FileTooLarge.limitBytes + 1);
      _declareUnpackedSize(kmz, 100);
      expect(
        () => decodePlaces(kmz, now: _now),
        throwsA(isA<UnreadablePlaceFile>()),
      );
    });
  });

  test('an export is named for its day and format', () {
    expect(
      placeFileName(GeoFileFormat.geoJson, DateTime(2026, 3, 4)),
      'transportia-places-2026-03-04.geojson',
    );
    expect(
      placeFileName(GeoFileFormat.kmz, DateTime(2026, 12, 21)),
      'transportia-places-2026-12-21.kmz',
    );
  });
}
