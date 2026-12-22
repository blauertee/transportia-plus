import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/utils/favorite_icons.dart';
import 'package:transportia/utils/favorite_pins.dart';

const Color _accent = Color(0xFF00758C);

FavoritePlace _favourite(
  String id, {
  String name = 'Alexanderplatz',
  String? label,
  double lat = 52.5219,
  double lon = 13.4132,
  String iconName = FavoritePlace.defaultIconName,
  String type = 'PLACE',
}) => FavoritePlace(
  id: id,
  name: name,
  label: label,
  lat: lat,
  lon: lon,
  type: type,
  iconName: iconName,
  addedAt: DateTime.utc(2026, 1, 1),
);

List<Map<String, dynamic>> _features(List<FavoritePlace> favourites) =>
    (favoritePinFeatures(favourites, _accent)['features'] as List)
        .cast<Map<String, dynamic>>();

void main() {
  group('favoritePinFeatures', () {
    test('no favourites draws no pins', () {
      final collection = favoritePinFeatures(const [], _accent);

      expect(collection['type'], 'FeatureCollection');
      expect(collection['features'], isEmpty);
      expect(favoritePinIcons(const []), isEmpty);
    });

    test('every favourite becomes a pin, stations and addresses alike', () {
      final features = _features([
        _favourite('fav_home', iconName: 'lucide:house'),
        _favourite(
          'fav_hbf',
          name: 'Berlin Hauptbahnhof',
          lat: 52.5251,
          lon: 13.3694,
          type: 'STOP',
        ),
      ]);

      expect(features.map((f) => f['id']), ['fav_home', 'fav_hbf']);
    });

    test('a pin sits at the place, longitude first as GeoJSON wants', () {
      final feature = _features([_favourite('fav_a')]).single;

      expect(feature['geometry'], {
        'type': 'Point',
        'coordinates': [13.4132, 52.5219],
      });
    });

    test(
      'a pin is named as the list names it: the alias when there is one',
      () {
        final features = _features([
          _favourite('fav_a', label: 'Work'),
          _favourite('fav_b', label: '  '),
        ]);

        expect(features[0]['properties']['name'], 'Work');
        expect(features[1]['properties']['name'], 'Alexanderplatz');
      },
    );

    test('a pin wears the icon the rider picked for the place', () {
      final feature = _features([
        _favourite('fav_a', iconName: 'lucide:coffee'),
      ]).single;

      expect(
        feature['properties']['icon'],
        favoritePinImageId(iconForFavorite('lucide:coffee'), _accent),
      );
    });

    test('the rider\'s order decides which name wins a collision', () {
      final features = _features([
        _favourite('fav_a'),
        _favourite('fav_b'),
        _favourite('fav_c'),
      ]);

      expect(features.map((f) => f['properties']['sortKey']), [0, 1, 2]);
    });
  });

  group('favoritePinIcons', () {
    test('asks for each icon once, however many places share it', () {
      final icons = favoritePinIcons([
        _favourite('fav_a', iconName: 'lucide:house'),
        _favourite('fav_b', iconName: 'lucide:house'),
        _favourite('fav_c'),
      ]);

      expect(icons, {
        iconForFavorite('lucide:house'),
        iconForFavorite(FavoritePlace.defaultIconName),
      });
    });

    test('two icons never share an image', () {
      final house = favoritePinImageId(
        iconForFavorite('lucide:house'),
        _accent,
      );
      final coffee = favoritePinImageId(
        iconForFavorite('lucide:coffee'),
        _accent,
      );

      expect(house, isNot(coffee));
    });

    test('nor do two accent colours', () {
      final icon = iconForFavorite('lucide:house');

      expect(
        favoritePinImageId(icon, _accent),
        isNot(favoritePinImageId(icon, const Color(0xFF8E24AA))),
      );
    });
  });
}
