import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/providers/journey_locks_controller.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/services/routing_options_service.dart';
import 'package:transportia/utils/journey_graph.dart';

import '../support/fake_planner.dart';
import '../support/journey_fixtures.dart';

final _nine = DateTime.utc(2030, 6, 1, 9);

ViaStopOption _via(FixturePlace place, {int stay = 0}) => ViaStopOption(
  stopId: place.stopId!,
  name: place.name,
  minimumStay: Duration(minutes: stay),
  lat: place.lat,
  lon: place.lon,
);

GraphStation _station(FixturePlace place) =>
    GraphStation(id: place.stopId!, name: place.name);

RoutingOptions _through(List<ViaStopOption> via) => RoutingOptions(via: via);

/// What each lock's search asks the planner, through the app's own client.
void main() {
  // Potsdam → Hauptbahnhof → Alexanderplatz → Ostkreuz.
  final found = journey(
    departure: _nine,
    rides: const [
      FixtureRide(potsdam, hauptbahnhof, tripId: 're1'),
      FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's5'),
      FixtureRide(alexanderplatz, ostkreuz, tripId: 's7'),
    ],
  );
  final [re1, s5, s7] = found.legs.where((leg) => leg.isRide).toList();
  // Zoo calls after Hauptbahnhof, if the rider stays on.
  final wholeRe1 = journeyJson(
    departure: _nine,
    rides: const [FixtureRide(potsdam, zoo, tripId: 're1')],
  );
  final onward = journeyJson(
    departure: re1.endTime.add(const Duration(minutes: 30)),
    rides: const [
      FixtureRide(hauptbahnhof, alexanderplatz, tripId: 's9'),
      FixtureRide(alexanderplatz, ostkreuz, tripId: 's75'),
    ],
  );
  final wayTo = journeyJson(
    departure: _nine.subtract(const Duration(minutes: 40)),
    rides: const [FixtureRide(potsdam, hauptbahnhof, tripId: 're7')],
  );

  /// The query of every `/plan` sent.
  late List<Map<String, String>> asked;

  setUp(() {
    asked = [];
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    RoutingOptionsService.invalidate();
    final planner = plannerOf([
      found,
      Itinerary.fromJson(onward),
      Itinerary.fromJson(wayTo),
    ]);
    http.Response json(Object? body) => http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('refresh-itinerary')) {
          final id = ItineraryId.fromJson(
            (jsonDecode(request.body) as Map)['id'] as Map<String, dynamic>,
          );
          return json((await planner(id, found)).sourceJson);
        }
        if (path.endsWith('/trip')) {
          final leg = (wholeRe1['legs'] as List).single as Map;
          return json({
            ...wholeRe1,
            'legs': [
              {
                ...leg,
                'intermediateStops': [
                  {
                    ...hauptbahnhof.json(),
                    'arrival': re1.endTime.toIso8601String(),
                    'departure': re1.endTime.toIso8601String(),
                  },
                ],
              },
            ],
          });
        }
        if (!path.endsWith('/plan')) return http.Response('{}', 500);
        final query = request.url.queryParameters;
        asked.add(query);
        return json({
          'itineraries': [if (query['arriveBy'] == 'true') wayTo else onward],
          'nextPageCursor': 'after',
          'previousPageCursor': 'before',
        });
      }),
    );
  });

  tearDown(() {
    TransitousClient.instance = TransitousClient();
    RoutingOptionsService.invalidate();
  });

  JourneyQuery query(RoutingOptions? options) => JourneyQuery(
    from: PlannerPlace.stop(potsdam.stopId!, potsdam.lat, potsdam.lon),
    to: PlannerPlace.stop(ostkreuz.stopId!, ostkreuz.lat, ostkreuz.lon),
    time: TimeSelection(dateTime: _nine, isArriveBy: false),
    options: options,
  );

  /// Asked from [place], the first page.
  Map<String, String> askedFrom(FixturePlace place) =>
      asked.firstWhere((query) => query['fromPlace'] == place.stopId);

  DateTime timeOf(Map<String, String> query) => DateTime.parse(query['time']!);

  Future<JourneyGraphPage> backupFrom(
    Leg ride,
    List<ViaStopOption> own, {
    List<FixturePlace> locked = const [],
    Itinerary? on,
  }) => JourneyGraphService.search(
    JourneyGraphSearch(
      query: query(_through(own)),
      via: [for (final place in locked) _station(place)],
      along: found,
      lock: RideLock(on ?? found, ride),
    ),
  );

  group('a backup', () {
    test('goes on through the rider\'s via stop, and gets an id', () async {
      final page = await backupFrom(re1, [_via(alexanderplatz, stay: 5)]);

      final sent = askedFrom(hauptbahnhof);
      expect(sent['via'], 'alex');
      expect(sent['viaMinimumStay'], '5');
      expect(page.itineraries, isNotEmpty);
      for (final joined in page.itineraries) {
        expect(joined.id, 'planned');
        expect(joined.legs.first.tripId, 're1');
        expect(
          joined.legs.map((leg) => leg.to.name),
          contains('Alexanderplatz'),
        );
      }
    });

    test('does not go back to a via stop behind it', () async {
      await backupFrom(s5, [_via(hauptbahnhof)]);

      expect(askedFrom(alexanderplatz).containsKey('via'), isFalse);
    });

    test('leaves the station it goes on from after the stay there', () async {
      await backupFrom(re1, [_via(hauptbahnhof, stay: 20)]);

      final sent = askedFrom(hauptbahnhof);
      expect(sent.containsKey('via'), isFalse);
      expect(
        timeOf(sent),
        re1.endTime.toUtc().add(const Duration(minutes: 20)),
      );
    });

    test('takes the change margin where the stay is shorter', () async {
      await backupFrom(re1, [_via(hauptbahnhof, stay: 1)]);

      expect(
        timeOf(askedFrom(hauptbahnhof)),
        re1.endTime.toUtc().add(JourneyGraphService.changeMargin),
      );
    });

    test('goes through both, a locked station where it is passed', () async {
      await backupFrom(re1, [_via(ostkreuz)], locked: [alexanderplatz]);

      expect(askedFrom(hauptbahnhof)['via'], 'alex,ostkreuz');
    });

    test('staying on the ride goes through what is still ahead', () async {
      await backupFrom(re1, [_via(zoo), _via(alexanderplatz)]);

      expect(askedFrom(hauptbahnhof)['via'], 'zoo,alex');
      // Zoo is where that search starts.
      expect(askedFrom(zoo)['via'], 'alex');
    });

    test('asks for the pages after it through the same stops', () async {
      final controller = JourneyLocksController(
        query: () => query(_through([_via(alexanderplatz)])),
        initialLock: RideLock(found, re1),
      );
      addTearDown(controller.dispose);
      while (controller.searching) {
        await pumpEventQueue();
      }

      await controller.loadLater();

      expect(asked.last['pageCursor'], 'after');
      expect(asked.last['via'], 'alex');
      expect(asked.last['fromPlace'], 'hbf');
    });

    test('goes by the stored defaults where nothing else is known', () async {
      await RoutingOptionsService.save(_through([_via(alexanderplatz)]));
      RoutingOptionsService.invalidate();

      await JourneyGraphService.search(
        JourneyGraphSearch(query: query(null), lock: RideLock(found, re1)),
      );

      expect(askedFrom(hauptbahnhof)['via'], 'alex');
    });
  });

  group('ways to catch a ride', () {
    Future<JourneyGraphPage> catching(
      Leg ride,
      List<ViaStopOption> own, {
      JourneyQuery? from,
    }) => JourneyGraphService.search(
      JourneyGraphSearch(
        query: from ?? query(_through(own)),
        catchRide: RideLock(found, ride),
      ),
    );

    test('go through a via stop before it, and get an id', () async {
      final page = await catching(s5, [_via(zoo), _via(alexanderplatz)]);

      expect(asked.single['toPlace'], 'hbf');
      expect(asked.single['via'], 'zoo');
      expect(page.itineraries, isNotEmpty);
      expect(page.itineraries.map((it) => it.id).toSet(), {'planned'});
    });

    test('get there in time for the stay', () async {
      await catching(s5, [_via(hauptbahnhof, stay: 20)]);

      expect(asked.single.containsKey('via'), isFalse);
      expect(
        timeOf(asked.single),
        s5.startTime.toUtc().subtract(const Duration(minutes: 20)),
      );
    });

    test('go through it from another start too', () async {
      await catching(
        s7,
        const [],
        from: query(
          _through([_via(hauptbahnhof)]),
        ).startingAt(PlannerPlace.stop(zoo.stopId!, zoo.lat, zoo.lon)),
      );

      expect(asked.single['fromPlace'], 'zoo');
      expect(asked.single['via'], 'hbf');
    });
  });

  test('more than the planner takes is not asked for', () async {
    await expectLater(
      backupFrom(re1, [_via(alexanderplatz), _via(ostkreuz)], locked: [zoo]),
      throwsA(isA<TooManyViaStops>()),
    );
    expect(asked, isEmpty);
  });
}
