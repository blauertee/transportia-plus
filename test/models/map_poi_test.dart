import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/map_poi.dart';
import 'package:transportia/models/place_details.dart';
import 'package:transportia/providers/theme_provider.dart';

/// A feature as Android's `queryRenderedFeatures` decodes it: a shop from
/// OpenFreeMap's tile at Alexanderplatz.
Map<String, dynamic> _feature({
  Object? id = '16619270281',
  Map<String, dynamic>? properties,
  Object? geometry = const {
    'type': 'Point',
    'coordinates': [13.4132, 52.5219],
  },
}) => {
  'type': 'Feature',
  'id': id,
  'geometry': geometry,
  'properties':
      properties ??
      {
        'name': 'Alexa',
        'class': 'shop',
        'subclass': 'mall',
        'rank': 1,
        'level': 0,
      },
};

void main() {
  group('MapPoi.fromFeature', () {
    test('reads the element, its name, kind, floor and position', () {
      final poi = MapPoi.fromFeature(_feature())!;

      expect(poi.ref, const OsmRef('N', 1661927028));
      expect(poi.name, 'Alexa');
      expect(poi.kind, 'mall');
      expect(poi.level, '0');
      expect(poi.position.latitude, closeTo(52.5219, 1e-9));
      expect(poi.position.longitude, closeTo(13.4132, 1e-9));
    });

    test('named as the map labels it, the English name first', () {
      final poi = MapPoi.fromFeature(
        _feature(properties: {'name': 'Fernsehturm', 'name_en': 'TV Tower'}),
      )!;
      expect(poi.name, 'TV Tower');
    });

    test('the class when there is no subclass', () {
      final poi = MapPoi.fromFeature(
        _feature(properties: {'name': 'Kiosk', 'class': 'shop'}),
      )!;
      expect(poi.kind, 'shop');
      expect(poi.level, isNull);
    });

    test('nothing without a name, an id or a point', () {
      expect(MapPoi.fromFeature(null), isNull);
      expect(MapPoi.fromFeature('feature'), isNull);
      expect(
        MapPoi.fromFeature(_feature(properties: {'class': 'shop'})),
        isNull,
      );
      expect(MapPoi.fromFeature(_feature(properties: {'name': '  '})), isNull);
      expect(MapPoi.fromFeature(_feature(id: null)), isNull);
      expect(MapPoi.fromFeature(_feature(id: '16619270285')), isNull);
      expect(MapPoi.fromFeature(_feature(geometry: null)), isNull);
      expect(
        MapPoi.fromFeature(
          _feature(
            geometry: const {
              'type': 'LineString',
              'coordinates': [
                [13.41, 52.52],
                [13.42, 52.53],
              ],
            },
          ),
        ),
        isNull,
      );
      expect(
        MapPoi.fromFeature(
          _feature(
            geometry: const {
              'type': 'Point',
              'coordinates': [13.41],
            },
          ),
        ),
        isNull,
      );
    });
  });

  test('as a route end it is the place the geocoder names the same', () {
    final suggestion = MapPoi.fromFeature(_feature())!.toSuggestion();

    expect(suggestion.id, 'node/[1661927028]');
    expect(suggestion.name, 'Alexa');
    expect(suggestion.type, 'PLACE');
    expect(suggestion.lat, closeTo(52.5219, 1e-9));
    expect(suggestion.lon, closeTo(13.4132, 1e-9));
    expect(suggestion.stopId, isNull);
  });

  group('every map style', () {
    for (final MapEntry(key: name, value: asset)
        in ThemeProvider.mapStyleUrls.entries) {
      final layers =
          (jsonDecode(File(asset).readAsStringSync()) as Map)['layers'] as List;
      Map? layer(String id) =>
          layers.cast<Map>().where((l) => l['id'] == id).firstOrNull;

      test('$name draws the POIs a tap asks for', () {
        for (final id in MapPoi.styleLayerIds) {
          expect(layer(id)?['source-layer'], 'poi', reason: id);
          expect(layer(id)?['type'], 'symbol', reason: id);
        }
      });

      test('$name draws house numbers', () {
        expect(layer('housenumber')?['source-layer'], 'housenumber');
      });

      test('$name leaves stops to the app, which draws its own', () {
        for (final id in MapPoi.styleLayerIds) {
          final filter = jsonEncode(layer(id)?['filter']);
          expect(filter, contains('["bus","railway","aerialway"],false,true'));
        }
      });
    }
  });
}
