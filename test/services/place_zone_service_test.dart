import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/my_location.dart';
import 'package:transportia/models/routing_params.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/transitous/match.dart';
import 'package:transportia/services/place_zone_service.dart';
import 'package:transportia/services/saved_places_service.dart';
import 'package:transportia/services/transitous_geocode_service.dart';

import '../support/phone_zone.dart';

const _newYork = 'America/New_York';

String _fixture(String name) =>
    File('test/fixtures/transitous/$name.json').readAsStringSync();

/// Penn Station as the geocoder answers for it.
TransitousLocationSuggestion _pennStation() =>
    TransitousLocationSuggestion.fromMatch(
      Match.fromJson(
        (jsonDecode(_fixture('geocode_new_york')) as List).first
            as Map<String, dynamic>,
      ),
    );

TransitousLocationSuggestion _point(double lat, double lon) =>
    TransitousLocationSuggestion(
      id: 'map-$lat',
      name: 'A point',
      lat: lat,
      lon: lon,
      type: 'PLACE',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  usePhoneZone('Europe/Berlin');

  /// What was asked for, and what answers it.
  late List<Map<String, String>> asked;
  late FutureOr<String> Function(Map<String, String> query) answer;

  setUp(() {
    asked = [];
    answer = (_) => _fixture('stoptimes_new_york');
    PlaceZoneService.forgetAsked();
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        asked.add(request.url.queryParameters);
        return http.Response.bytes(
          utf8.encode(await answer(request.url.queryParameters)),
          200,
        );
      }),
    );
  });
  tearDown(() => TransitousClient.instance = TransitousClient());

  test('the geocoder names no zone in New York', () {
    for (final match in jsonDecode(_fixture('geocode_new_york')) as List) {
      expect(match, isNot(contains('tz')));
    }
  });

  test('a stop is asked for by its id, once', () async {
    final both = await Future.wait([
      PlaceZoneService.zoneOf(_pennStation()),
      PlaceZoneService.zoneOf(_pennStation()),
    ]);
    expect(both, [_newYork, _newYork]);
    expect(await PlaceZoneService.zoneOf(_pennStation()), _newYork);

    expect(asked, hasLength(1));
    expect(asked.single, containsPair('stopId', 'us-Amtrak_NYP'));
    expect(asked.single, containsPair('n', '1'));
  });

  test('a point is asked for around it, wider only where nothing is', () async {
    answer = (query) => _fixture(
      query['radius'] == '300' ? 'stoptimes_none' : 'stoptimes_new_york',
    );
    expect(await PlaceZoneService.zoneOf(_point(44.26, -72.57)), _newYork);
    expect([for (final query in asked) query['radius']], ['300', '1500']);
    expect(asked.first['center'], '44.260000,-72.570000');
  });

  test(
    'where nothing leaves at all there is none, and it is asked once',
    () async {
      answer = (_) => _fixture('stoptimes_none');
      final nowhere = _point(44.428, -110.588);
      expect(await PlaceZoneService.zoneOf(nowhere), isNull);
      expect(asked, hasLength(3));
      expect(await PlaceZoneService.zoneOf(nowhere), isNull);
      expect(asked, hasLength(3));
    },
  );

  test('nothing is asked for My Location, or a place that has one', () async {
    expect(await PlaceZoneService.zoneOf(myLocationSuggestion), isNull);
    expect(
      await PlaceZoneService.zoneOf(_pennStation().inZone('Asia/Tokyo')),
      'Asia/Tokyo',
    );
    expect(asked, isEmpty);
  });

  test('offline there is none, and another time it is asked again', () async {
    answer = (_) => throw const SocketException('offline');
    expect(await PlaceZoneService.zoneOf(_pennStation()), isNull);

    answer = (_) => _fixture('stoptimes_new_york');
    expect(await PlaceZoneService.zoneOf(_pennStation()), _newYork);
  });

  test('it stays with the recent it was picked as', () async {
    await SavedPlacesService.recordSelection(
      bucket: SavedPlacesBucket.search,
      suggestion: _pennStation(),
    );
    await PlaceZoneService.zoneOf(_pennStation());

    final recents = await SavedPlacesService.loadPlaces(
      bucket: SavedPlacesBucket.search,
    );
    expect(recents.single.tz, _newYork);
  });

  group('a search', () {
    // 11:30, picked while the phone's clock was all there was.
    RoutingParams search({bool arriveBy = false, bool now = false}) =>
        RoutingParams(
          from: _pennStation(),
          to: _point(41.88, -87.64),
          time: now
              ? TimeSelection.now()
              : TimeSelection(
                  dateTime: DateTime.utc(2026, 12, 29, 10, 30),
                  isArriveBy: arriveBy,
                ),
        );

    test('goes out for 11:30 there', () async {
      final settled = await PlaceZoneService.settled(search());
      expect(settled.time.dateTime, DateTime.utc(2026, 12, 29, 16, 30));
      expect(settled.timeTz, _newYork);
      expect(settled.from!.stopId, 'us-Amtrak_NYP');
    });

    test('asks for the end the time is about', () async {
      await PlaceZoneService.settled(search(arriveBy: true));
      expect(asked.single['center'], '41.880000,-87.640000');
    });

    test('waits for nothing to leave now', () async {
      final now = search(now: true);
      expect(await PlaceZoneService.settled(now), same(now));
      expect(asked, isEmpty);
    });

    testWidgets('waits only briefly, then goes by the phone’s clock', (
      tester,
    ) async {
      answer = (_) => Completer<String>().future;
      final asSearched = search();
      RoutingParams? settled;
      unawaited(
        PlaceZoneService.settled(asSearched).then((it) => settled = it),
      );
      await tester.pump(const Duration(milliseconds: 1900));
      expect(settled, isNull);
      await tester.pump(const Duration(milliseconds: 200));
      expect(settled, same(asSearched));
      // The client gives up on its own later.
      await tester.pump(const Duration(minutes: 5));
    });
  });
}
