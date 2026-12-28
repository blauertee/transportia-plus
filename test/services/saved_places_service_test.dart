import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/saved_place.dart';
import 'package:transportia/models/transitous/enums.dart';
import 'package:transportia/services/saved_places_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';

SavedPlace _place({
  required String name,
  String type = 'STOP',
  String? stopId,
  double lat = 52.5,
  double lon = 13.4,
  int? importance,
  List<TransitMode> modes = const [],
  String? tz,
}) => SavedPlace(
  name: name,
  type: type,
  lat: lat,
  lon: lon,
  stopId: stopId,
  importance: importance ?? SavedPlacesService.initialImportance,
  modes: modes,
  tz: tz,
);

TransitousLocationSuggestion _suggestion({
  required String name,
  String? stopId,
  double lat = 52.5,
  double lon = 13.4,
  List<TransitMode> modes = const [],
  String? tz,
}) => TransitousLocationSuggestion(
  id: 'geocoded-$name',
  stopId: stopId,
  name: name,
  lat: lat,
  lon: lon,
  type: 'STOP',
  modes: modes,
  tz: tz,
);

const _rail = [TransitMode.regionalRail, TransitMode.suburban];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('remembering a picked place', () {
    test('the feed id is stored alongside it', () async {
      final updated = await SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.timetable,
        suggestion: _suggestion(name: 'Ostkreuz', stopId: 'de-DELFI_stop:42'),
      );

      expect(updated.single.stopId, 'de-DELFI_stop:42');
    });

    test('picking again backfills an id onto a place stored without one', () {
      // Places kept before ids were recorded cannot open a departure board.
      // Choosing one from search is the moment its id becomes known, so it is
      // the moment to keep it — rather than leaving the entry dead forever.
      final before = [_place(name: 'Ostkreuz')];
      expect(before.single.stopId, isNull);

      final updated = SavedPlacesService.applySelection(
        before,
        _place(name: 'Ostkreuz', stopId: 'de-DELFI_stop:42'),
      );

      expect(updated, hasLength(1), reason: 'backfill must not duplicate');
      expect(updated.single.stopId, 'de-DELFI_stop:42');
    });

    test('a pick without an id does not erase one already stored', () {
      final before = [_place(name: 'Ostkreuz', stopId: 'de-DELFI_stop:42')];

      final updated = SavedPlacesService.applySelection(
        before,
        _place(name: 'Ostkreuz'),
      );

      expect(updated.single.stopId, 'de-DELFI_stop:42');
    });

    test('the id survives a save and load', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [_place(name: 'Ostkreuz', stopId: 'de-DELFI_stop:42')],
      );

      final loaded = await SavedPlacesService.loadPlaces(
        bucket: SavedPlacesBucket.timetable,
      );

      expect(loaded.single.stopId, 'de-DELFI_stop:42');
    });

    test('a place stored before ids existed still reads', () {
      // 1.0.3 wrote no stopId; absent must mean null, not a failed decode.
      final place = SavedPlace.fromJson(const {
        'name': 'Ostkreuz',
        'type': 'STOP',
        'lat': 52.5,
        'lon': 13.4,
        'importance': 15,
      });

      expect(place, isNotNull);
      expect(place!.stopId, isNull);
    });
  });

  group('recording a pick', () {
    Future<List<SavedPlace>> load() =>
        SavedPlacesService.loadPlaces(bucket: SavedPlacesBucket.search);

    test('builds on what is stored, not on an older copy', () async {
      // A screen that loaded the recents when it opened, and another screen
      // that recorded a pick since: the next pick must keep that one.
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.search,
        places: [_place(name: 'Ostkreuz')],
      );
      await SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.search,
        suggestion: _suggestion(name: 'Alexanderplatz', lat: 52.521),
      );

      final updated = await SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.search,
        suggestion: _suggestion(name: 'Ostkreuz'),
      );

      expect(updated.map((p) => p.name), ['Ostkreuz', 'Alexanderplatz']);
      expect((await load()).map((p) => p.name), ['Ostkreuz', 'Alexanderplatz']);
    });

    test('one pick is one step up', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.search,
        places: [_place(name: 'Ostkreuz', importance: 20)],
      );

      await SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.search,
        suggestion: _suggestion(name: 'Ostkreuz'),
      );

      expect(
        (await load()).single.importance,
        20 + SavedPlacesService.importanceStep,
      );
    });

    test('changes started together each keep the other', () async {
      // Each reads before it writes; started at once, neither may read before
      // the other has written.
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.search,
        places: [_place(name: 'Ostkreuz', stopId: 'stop:1')],
      );

      await Future.wait([
        SavedPlacesService.recordSelection(
          bucket: SavedPlacesBucket.search,
          suggestion: _suggestion(name: 'Alexanderplatz', lat: 52.521),
        ),
        SavedPlacesService.recordStop(
          bucket: SavedPlacesBucket.search,
          stopId: 'stop:1',
          modes: _rail,
          tz: null,
        ),
        SavedPlacesService.recordSelection(
          bucket: SavedPlacesBucket.search,
          suggestion: _suggestion(name: 'Warschauer', lat: 52.505),
        ),
      ]);

      final stored = await load();
      expect(stored.map((p) => p.name).toSet(), {
        'Ostkreuz',
        'Alexanderplatz',
        'Warschauer',
      });
      expect(stored.firstWhere((p) => p.name == 'Ostkreuz').modes, _rail);
    });

    test('a nameless suggestion leaves the stored places alone', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.search,
        places: [_place(name: 'Ostkreuz')],
      );

      final updated = await SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.search,
        suggestion: _suggestion(name: '  '),
      );

      expect(updated.single.name, 'Ostkreuz');
      expect(updated.single.importance, SavedPlacesService.initialImportance);
    });
  });

  group('what serves a remembered stop', () {
    test('is stored from the pick', () async {
      final updated = await SavedPlacesService.recordSelection(
        bucket: SavedPlacesBucket.timetable,
        suggestion: _suggestion(name: 'Ostkreuz', modes: _rail),
      );

      expect(updated.single.modes, _rail);
    });

    test('survives a save and load', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [_place(name: 'Ostkreuz', modes: _rail)],
      );

      final loaded = await SavedPlacesService.loadPlaces(
        bucket: SavedPlacesBucket.timetable,
      );

      expect(loaded.single.modes, _rail);
    });

    test('a place stored before modes were still reads, with none', () {
      final place = SavedPlace.fromJson(const {
        'name': 'Ostkreuz',
        'type': 'STOP',
        'lat': 52.5,
        'lon': 13.4,
        'importance': 15,
        'stopId': 'de-DELFI_stop:42',
      });

      expect(place!.modes, isEmpty);
      expect(place.stopId, 'de-DELFI_stop:42');
    });

    test('a mode this build does not know is dropped, not the place', () {
      final place = SavedPlace.fromJson(const {
        'name': 'Ostkreuz',
        'type': 'STOP',
        'lat': 52.5,
        'lon': 13.4,
        'modes': ['HOVERCRAFT', 'TRAM'],
      });

      expect(place!.modes, [TransitMode.tram]);
    });

    test('picking it from the recents keeps what was stored', () {
      // The recents list carries the stored modes back in; a geocoder answer
      // that happens to have none must not wipe them.
      final before = [_place(name: 'Ostkreuz', modes: _rail)];

      final updated = SavedPlacesService.applySelection(
        before,
        _place(name: 'Ostkreuz'),
      );

      expect(updated.single.modes, _rail);
    });

    test('a fresh answer replaces what was stored', () {
      final before = [_place(name: 'Ostkreuz', modes: _rail)];

      final updated = SavedPlacesService.applySelection(
        before,
        _place(name: 'Ostkreuz', modes: const [TransitMode.bus]),
      );

      expect(updated.single.modes, [TransitMode.bus]);
    });
  });

  group('a place met on the map and in the search', () {
    // One cinema, where OpenFreeMap's tile and the geocoder each put it:
    // 29 m apart, as they do for nearly every building.
    SavedPlace tapped({int? importance}) => _place(
      name: 'Kino International',
      type: 'PLACE',
      lat: 52.5206374,
      lon: 13.4230077,
      importance: importance,
    );
    SavedPlace searched({int? importance}) => _place(
      name: 'Kino International',
      type: 'PLACE',
      lat: 52.5208905,
      lon: 13.4229241,
      importance: importance,
    );

    test('is one recent, whichever came first', () {
      for (final (first, second) in [
        (tapped(), searched()),
        (searched(), tapped()),
      ]) {
        final updated = SavedPlacesService.applySelection([first], second);

        expect(updated, hasLength(1));
        expect(updated.single.lat, second.lat);
        expect(
          updated.single.importance,
          SavedPlacesService.initialImportance +
              SavedPlacesService.importanceStep,
        );
      }
    });

    test('stored twice already, becomes one when picked again', () {
      final updated = SavedPlacesService.applySelection([
        searched(importance: 20),
        tapped(importance: 12),
      ], tapped());

      expect(updated, hasLength(1));
      expect(updated.single.importance, 20 + SavedPlacesService.importanceStep);
    });

    test('a branch further off, or another name there, is its own', () {
      final branch = _place(
        name: 'Kino International',
        type: 'PLACE',
        lat: 52.5306,
        lon: 13.423,
      );
      final neighbour = _place(
        name: 'Café Moskau',
        type: 'PLACE',
        lat: 52.5206374,
        lon: 13.4231,
      );

      expect(
        SavedPlacesService.applySelection([tapped()], branch),
        hasLength(2),
      );
      expect(
        SavedPlacesService.applySelection([tapped()], neighbour),
        hasLength(2),
      );
    });

    test('stops of one name side by side stay apart', () {
      // Each platform has a board of its own; merging them would lose one.
      final updated = SavedPlacesService.applySelection([
        _place(name: 'Alexanderplatz', stopId: 'stop:1'),
      ], _place(name: 'Alexanderplatz', stopId: 'stop:2', lat: 52.5003));

      expect({for (final p in updated) p.stopId}, {'stop:1', 'stop:2'});
    });
  });

  group('a departure board filling in modes', () {
    Future<List<SavedPlace>> load() =>
        SavedPlacesService.loadPlaces(bucket: SavedPlacesBucket.timetable);

    test('fills in the stop it is for, and only that stop', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [
          _place(name: 'Ostkreuz', stopId: 'stop:1', importance: 20),
          _place(name: 'Warschauer', stopId: 'stop:2', lat: 52.6),
        ],
      );

      await SavedPlacesService.recordStop(
        bucket: SavedPlacesBucket.timetable,
        stopId: 'stop:1',
        modes: _rail,
        tz: null,
      );

      final loaded = await load();
      expect(loaded.firstWhere((p) => p.stopId == 'stop:1').modes, _rail);
      expect(loaded.firstWhere((p) => p.stopId == 'stop:2').modes, isEmpty);
    });

    test('leaves the order and importance alone', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [
          _place(name: 'Ostkreuz', stopId: 'stop:1', importance: 20),
          _place(name: 'Warschauer', stopId: 'stop:2', lat: 52.6),
        ],
      );

      await SavedPlacesService.recordStop(
        bucket: SavedPlacesBucket.timetable,
        stopId: 'stop:2',
        modes: _rail,
        tz: null,
      );

      final loaded = await load();
      expect([for (final p in loaded) p.name], ['Ostkreuz', 'Warschauer']);
      expect(loaded.first.importance, 20);
    });

    test('a board that names no modes changes nothing', () async {
      await SavedPlacesService.savePlaces(
        bucket: SavedPlacesBucket.timetable,
        places: [_place(name: 'Ostkreuz', stopId: 'stop:1', modes: _rail)],
      );

      await SavedPlacesService.recordStop(
        bucket: SavedPlacesBucket.timetable,
        stopId: 'stop:1',
        modes: const [],
        tz: null,
      );

      expect((await load()).single.modes, _rail);
    });

    test('a stop that is not remembered is not added', () async {
      await SavedPlacesService.recordStop(
        bucket: SavedPlacesBucket.timetable,
        stopId: 'stop:9',
        modes: _rail,
        tz: null,
      );

      expect(await load(), isEmpty);
    });
  });

  group('a remembered place this build cannot read', () {
    test('is skipped, not the whole list', () async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            // Literal, as a released build would have written it.
            'saved_places_search': jsonEncode([
              _place(name: 'Alexanderplatz').toJson(),
              {'name': 42, 'type': 'STOP', 'lat': 52.5, 'lon': 13.4},
              _place(name: 'Ostkreuz', lat: 52.503, lon: 13.469).toJson(),
            ]),
          });

      final places = await SavedPlacesService.loadPlaces(
        bucket: SavedPlacesBucket.search,
      );

      expect(places.map((p) => p.name), ['Alexanderplatz', 'Ostkreuz']);
    });

    test(
      'a value that is not JSON reads as empty rather than throwing',
      () async {
        SharedPreferencesAsyncPlatform.instance =
            InMemorySharedPreferencesAsync.withData({
              'saved_places_timetable': '[{"name":',
            });

        final places = await SavedPlacesService.loadPlaces(
          bucket: SavedPlacesBucket.timetable,
        );

        expect(places, isEmpty);
      },
    );
  });

  group('the time zone of a remembered place', () {
    const london = 'Europe/London';
    Future<SavedPlace> stored() async => (await SavedPlacesService.loadPlaces(
      bucket: SavedPlacesBucket.search,
    )).single;
    Future<void> store(SavedPlace place) => SavedPlacesService.savePlaces(
      bucket: SavedPlacesBucket.search,
      places: [place],
    );
    Future<void> pick({String? tz}) => SavedPlacesService.recordSelection(
      bucket: SavedPlacesBucket.search,
      suggestion: _suggestion(name: 'St Pancras', tz: tz),
    );

    test('is kept with it', () async {
      await pick(tz: london);
      expect((await stored()).tz, london);
    });

    test('is none in what earlier versions stored, which reads as before, and '
        'writes no key', () async {
      // Literal, as a released build wrote it.
      const old = {
        'name': 'St Pancras',
        'type': 'STOP',
        'lat': 52.5,
        'lon': 13.4,
        'importance': 15,
        'stopId': 'stop:1',
        'city': 'London',
        'countryCode': 'GB',
        'modes': ['HIGHSPEED_RAIL'],
      };
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.withData({
            'saved_places_search': jsonEncode([old]),
          });

      final place = await stored();
      expect(place.tz, isNull);
      expect(place.toJson(), old);
    });

    test('comes with the place found again, and stays when picked from the '
        'recents of before', () async {
      await store(_place(name: 'St Pancras'));
      await pick(tz: london);
      expect((await stored()).tz, london);
      await pick();
      expect((await stored()).tz, london);
    });

    test('is filled in from a journey, where there is none', () async {
      await store(_place(name: 'St Pancras'));
      await SavedPlacesService.recordZone(52.6, 13.4, london);
      expect((await stored()).tz, isNull);

      await SavedPlacesService.recordZone(52.5, 13.4, london);
      expect((await stored()).tz, london);

      await SavedPlacesService.recordZone(52.5, 13.4, 'Europe/Paris');
      expect((await stored()).tz, london);
    });

    test('is filled in from a board, though it names no modes', () async {
      await store(_place(name: 'St Pancras', stopId: 'stop:1', modes: _rail));
      await SavedPlacesService.recordStop(
        bucket: SavedPlacesBucket.search,
        stopId: 'stop:1',
        modes: const [],
        tz: london,
      );
      expect((await stored()).tz, london);
      expect((await stored()).modes, _rail);
    });
  });
}
