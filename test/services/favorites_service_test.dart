import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/services/favorites_service.dart';

FavoritePlace _place({
  String id = 'fav_1',
  String name = 'Hauptbahnhof',
  String? label,
  double lat = 52.525,
  double lon = 13.369,
}) => FavoritePlace(
  id: id,
  name: name,
  label: label,
  lat: lat,
  lon: lon,
  addedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FavoritesService.favoritesListenable.value = const [];
  });

  group('the alias sits on top of the name', () {
    test('an unrenamed place shows what was searched for', () {
      final place = _place();
      expect(place.displayName, 'Hauptbahnhof');
      expect(place.hasAlias, isFalse);
    });

    test('a renamed place shows the alias and keeps the name', () {
      final renamed = _place().copyWith(label: 'Home');
      expect(renamed.displayName, 'Home');
      expect(renamed.name, 'Hauptbahnhof');
      expect(renamed.hasAlias, isTrue);
    });

    test('clearing the alias restores the name rather than emptying it', () {
      final cleared = _place(label: 'Home').copyWith(clearLabel: true);
      expect(cleared.displayName, 'Hauptbahnhof');
      expect(cleared.hasAlias, isFalse);
    });

    test('a blank alias is not an alias', () {
      expect(_place(label: '   ').displayName, 'Hauptbahnhof');
    });

    test('the alias round-trips through storage', () {
      final restored = FavoritePlace.fromJson(_place(label: 'Work').toJson());
      expect(restored.label, 'Work');
      expect(restored.name, 'Hauptbahnhof');
    });
  });

  group('finding a place by where it is', () {
    test('matches the same spot whatever id it arrived with', () async {
      // A place hearted from a search and the same place reached from a deep
      // link carry different ids, and a rider would not call them two places.
      await FavoritesService.saveFavorite(_place());

      final found = FavoritesService.findAt(52.525, 13.369);
      expect(found?.id, 'fav_1');
    });

    test('does not match a different place', () async {
      await FavoritesService.saveFavorite(_place());
      expect(FavoritesService.findAt(48.137, 11.575), isNull);
    });
  });

  group('the heart toggles', () {
    test('keeps a place that is not kept yet', () async {
      final added = await FavoritesService.toggleAt(
        name: 'Alexanderplatz',
        lat: 52.521,
        lon: 13.413,
      );

      expect(added, isNotNull);
      expect(added!.name, 'Alexanderplatz');
      expect(FavoritesService.findAt(52.521, 13.413), isNotNull);
    });

    test('lets go of one that is', () async {
      await FavoritesService.toggleAt(
        name: 'Alexanderplatz',
        lat: 52.521,
        lon: 13.413,
      );
      final removed = await FavoritesService.toggleAt(
        name: 'Alexanderplatz',
        lat: 52.521,
        lon: 13.413,
      );

      expect(removed, isNull);
      expect(FavoritesService.findAt(52.521, 13.413), isNull);
    });

    test('a renamed place is still let go of by its position', () async {
      final added = await FavoritesService.toggleAt(
        name: 'Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
      );
      await FavoritesService.updateFavorite(added!.copyWith(label: 'Home'));

      final removed = await FavoritesService.toggleAt(
        name: 'Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
      );
      expect(removed, isNull);
      expect(FavoritesService.favoritesListenable.value, isEmpty);
    });
  });

  group('a favourite this build cannot read', () {
    // Literal, as a released build would have written it.
    const key = 'favorite_places';

    void seed(List<Object?> entries) {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({key: jsonEncode(entries)});
    }

    test('is skipped, not the whole list', () async {
      seed([
        _place(id: 'fav_1').toJson(),
        {'id': 'fav_broken', 'name': 'No position'},
        _place(id: 'fav_2', lat: 52.4, lon: 13.5).toJson(),
      ]);

      final favourites = await FavoritesService.getFavorites();

      expect(favourites.map((f) => f.id), ['fav_1', 'fav_2']);
    });

    test('does not cost the others their place on the next write', () async {
      seed([
        _place(id: 'fav_1').toJson(),
        {'id': 'fav_broken', 'lat': 'north'},
      ]);

      await FavoritesService.saveFavorite(
        _place(id: 'fav_2', lat: 52.4, lon: 13.5),
      );

      final stored = await SharedPreferencesAsync().getString(key);
      final ids = [
        for (final entry in jsonDecode(stored!) as List) (entry as Map)['id'],
      ];
      expect(ids, ['fav_2', 'fav_1']);
    });
  });

  group('changes made at once', () {
    test('both land', () async {
      await FavoritesService.saveFavorite(_place(id: 'fav_1'));

      await Future.wait([
        FavoritesService.saveFavorite(
          _place(id: 'fav_2', lat: 52.4, lon: 13.5),
        ),
        FavoritesService.updateFavorite(_place(id: 'fav_1', label: 'Home')),
      ]);

      final favourites = await FavoritesService.getFavorites();
      expect(favourites.map((f) => f.id), ['fav_2', 'fav_1']);
      expect(favourites.last.label, 'Home');
    });
  });

  group('a heart tapped before the favourites have loaded', () {
    // Literal, as a released build would have written it.
    void store(List<FavoritePlace> kept) {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            'favorite_places': jsonEncode([for (final f in kept) f.toJson()]),
          });
    }

    Future<List<FavoritePlace>> stored() async {
      final raw = await SharedPreferencesAsync().getString('favorite_places');
      return [
        for (final entry in jsonDecode(raw!) as List)
          FavoritePlace.fromJson(entry as Map<String, dynamic>),
      ];
    }

    test('lets go of a kept place rather than keeping it twice', () async {
      store([_place(id: 'fav_1')]);
      // Nothing loaded yet: what is drawn says the place is not kept.
      expect(FavoritesService.findAt(52.525, 13.369), isNull);

      final kept = await FavoritesService.toggleAt(
        name: 'Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
      );

      expect(kept, isNull);
      expect(await stored(), isEmpty);
    });

    test('keeps a new place beside those already kept', () async {
      store([_place(id: 'fav_1')]);

      await FavoritesService.toggleAt(
        name: 'Alexanderplatz',
        lat: 52.521,
        lon: 13.413,
      );

      expect((await stored()).map((f) => f.name), [
        'Alexanderplatz',
        'Hauptbahnhof',
      ]);
      // And what is drawn catches up.
      expect(FavoritesService.findAt(52.525, 13.369)?.id, 'fav_1');
    });
  });

  group('hearts tapped quickly', () {
    test('twice at once keep it, then let it go', () async {
      final toggles = await Future.wait([
        for (var i = 0; i < 2; i++)
          FavoritesService.toggleAt(
            name: 'Alexanderplatz',
            lat: 52.521,
            lon: 13.413,
          ),
      ]);

      expect(toggles.first, isNotNull);
      expect(toggles.last, isNull);
      expect(await FavoritesService.getFavorites(), isEmpty);
    });

    test('a place kept twice already is let go of in one tap', () async {
      await FavoritesService.saveFavorite(_place(id: 'fav_1'));
      await FavoritesService.saveFavorite(_place(id: 'fav_2'));

      await FavoritesService.toggleAt(
        name: 'Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
      );

      expect(await FavoritesService.getFavorites(), isEmpty);
    });
  });

  group('a stop kept before stop ids were recorded', () {
    FavoritePlace oldStop() => FavoritePlace(
      id: 'fav_old',
      name: 'Hauptbahnhof',
      type: 'STOP',
      lat: 52.525,
      lon: 13.369,
      addedAt: DateTime.utc(2025, 1, 1),
    );

    test('where it is not listed, is filled in rather than let go', () async {
      await FavoritesService.saveFavorite(oldStop());

      final kept = await FavoritesService.toggleAt(
        name: 'Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
        type: 'STOP',
        stopId: 'de:11000:900003201',
        isListed: (f) => f.hasTimetable,
      );

      expect(kept?.id, 'fav_old');
      final favourites = await FavoritesService.getFavorites();
      expect(favourites.single.stopId, 'de:11000:900003201');
    });

    test('where it is listed, is let go as any other', () async {
      await FavoritesService.saveFavorite(oldStop());

      final kept = await FavoritesService.toggleAt(
        name: 'Hauptbahnhof',
        lat: 52.525,
        lon: 13.369,
        type: 'STOP',
        stopId: 'de:11000:900003201',
        isListed: (_) => true,
      );

      expect(kept, isNull);
      expect(await FavoritesService.getFavorites(), isEmpty);
    });
  });

  group('importing several places at once', () {
    test('puts them on top, in their order', () async {
      await FavoritesService.saveFavorite(_place(id: 'fav_old'));

      final added = await FavoritesService.addAll([
        _place(id: 'a', name: 'Alexanderplatz', lat: 52.5219, lon: 13.4132),
        _place(id: 'b', name: 'Fernsehturm', lat: 52.5208, lon: 13.4094),
      ]);

      expect(added, 2);
      final ids = (await FavoritesService.getFavorites()).map((f) => f.id);
      expect(ids, ['a', 'b', 'fav_old']);
      expect(FavoritesService.favoritesListenable.value.map((f) => f.id), [
        'a',
        'b',
        'fav_old',
      ]);
    });

    test('leaves out a place on the same spot as one kept', () async {
      await FavoritesService.saveFavorite(_place(id: 'fav_old'));

      // About 8 m from the kept Hauptbahnhof: another app's rounding.
      final added = await FavoritesService.addAll([
        _place(id: 'near', name: 'Berlin Hbf', lat: 52.52507, lon: 13.369),
      ]);

      expect(added, 0);
      final favourites = await FavoritesService.getFavorites();
      expect(favourites.single.id, 'fav_old');
    });

    test('keeps one of two on the same spot in what is added', () async {
      final added = await FavoritesService.addAll([
        _place(id: 'a'),
        _place(id: 'b', name: 'Hauptbahnhof again'),
      ]);

      expect(added, 1);
      expect((await FavoritesService.getFavorites()).single.id, 'a');
    });

    test('a place just past the radius is its own', () {
      final here = _place();
      // 0.0002° of latitude is about 22 m.
      final there = _place(id: 'b', lat: 52.5252);
      expect(here.isSameSpotAs(there), isFalse);
      expect(here.isSameSpotAs(_place(id: 'c', lat: 52.5251)), isTrue);
    });

    test('nothing to add writes nothing', () async {
      expect(await FavoritesService.addAll(const []), 0);
      expect(await FavoritesService.getFavorites(), isEmpty);
    });
  });

  group('the time zone of a favourite', () {
    const london = 'Europe/London';

    test('is kept with it, and goes into the search with it', () async {
      final kept = await FavoritesService.toggleAt(
        name: 'St Pancras',
        lat: 51.53,
        lon: -0.13,
        tz: london,
      );
      expect(kept!.tz, london);

      final read = (await FavoritesService.getFavorites()).single;
      expect(read.toSuggestion().tz, london);
      expect(read.copyWith(label: 'Eurostar').tz, london);
    });

    test('is none in what earlier versions stored, which reads as before, and '
        'writes no key', () async {
      // Literal, as a released build wrote it.
      const old = {
        'id': 'fav_1',
        'name': 'St Pancras',
        'label': 'Eurostar',
        'type': 'STOP',
        'stopId': 'stop:1',
        'lat': 51.53,
        'lon': -0.13,
        'addedAt': '2026-01-01T00:00:00.000Z',
        'iconName': 'mapPin',
      };
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            'favorite_places': jsonEncode([old]),
          });

      final place = (await FavoritesService.getFavorites()).single;
      expect(place.tz, isNull);
      expect(place.toJson(), old);
    });

    test('is filled in where there is none, and nowhere else', () async {
      await FavoritesService.addAll([
        _place(id: 'here'),
        _place(id: 'there', lat: 52.6),
      ]);
      Map<String, String?> zones() => {
        for (final f in FavoritesService.favoritesListenable.value) f.id: f.tz,
      };

      await FavoritesService.recordZone(52.525, 13.369, london);
      expect(zones(), {'here': london, 'there': null});

      await FavoritesService.recordZone(52.525, 13.369, 'Europe/Paris');
      expect(zones(), {'here': london, 'there': null});
    });
  });
}
