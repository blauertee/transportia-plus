import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_api_exception.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/utils/app_log.dart';
import 'package:transportia/utils/journey_graph.dart';

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/fake_planner.dart';
import '../support/journey_fixtures.dart';
import '../support/trip_ways_fixture.dart';

List<Itinerary> _load(String name) => ItineraryResponse.fromJson(
  jsonDecode(File('test/fixtures/transitous/$name.json').readAsStringSync())
      as Map<String, dynamic>,
).itineraries;

/// The trips [journey] rides, in order.
List<String> _tripsOf(Itinerary journey) => [
  for (final leg in journey.legs)
    if (leg.isRide) leg.tripId!,
];

void main() {
  final results = _load('plan_journey_graph');
  final onward = _load('plan_journey_graph_onward');
  final viaIngolstadt = results.firstWhere(
    (it) => it.legs.any((leg) => leg.displayName == 'ICE 1009'),
  );
  final ice1009 = viaIngolstadt.legs.firstWhere(
    (leg) => leg.displayName == 'ICE 1009',
  );
  final joined = continueAfter(viaIngolstadt, ice1009, onward);

  /// [journey] as the planner gives it back: with an id.
  Itinerary planned(Itinerary journey, {String id = 'planned'}) =>
      Itinerary.fromJson({...journey.sourceJson!, 'id': id});

  group('planEach', () {
    test('takes each planned journey, with its id', () async {
      final asked = <ItineraryId>[];
      var i = 0;
      final found = await JourneyGraphService.planEach(
        joined,
        fetch: (id, _) async {
          asked.add(id);
          return planned(joined[i++], id: 'id$i');
        },
      );

      expect(asked, hasLength(joined.length));
      expect(found.journeys.map((it) => it.id), ['id1', 'id2']);
      expect(found.unchecked, 0);
    });

    test('asks with a walk where the locked ride is got off', () async {
      final asked = <ItineraryId>[];
      await JourneyGraphService.planEach(
        [joined.first],
        fetch: (id, _) async {
          asked.add(id);
          return planned(joined.first);
        },
      );

      expect(asked.single.legs, hasLength(joined.first.legs.length + 1));
    });

    test('leaves out and counts journeys when planning fails', () async {
      final found = await JourneyGraphService.planEach(
        joined,
        fetch: (_, _) async => throw Exception('offline'),
      );

      expect(found.journeys, isEmpty);
      expect(found.unchecked, joined.length);
    });

    test('leaves out a journey the planner answers with other rides', () async {
      final found = await JourneyGraphService.planEach(
        joined,
        fetch: (_, _) async => planned(joined.last),
      );

      expect(found.journeys.single.id, 'planned');
      expect(found.unchecked, 0);
      expect(found.turnedDown, 1);
    });

    test('leaves out a journey that comes back without an id', () async {
      final found = await JourneyGraphService.planEach([
        joined.first,
      ], fetch: (_, _) async => Itinerary.fromJson(joined.first.sourceJson!));

      expect(found.journeys, isEmpty);
      expect(found.unchecked, 0);
      expect(found.turnedDown, 1);
    });

    test('tells no answer apart from a journey turned down', () async {
      var asked = 0;
      final found = await JourneyGraphService.planEach(
        joined,
        fetch: (_, _) async =>
            asked++ == 0 ? throw Exception('offline') : planned(joined.first),
      );

      expect(found.journeys, isEmpty);
      expect(found.unchecked, 1);
      expect(found.turnedDown, 1);
    });
  });

  group('planWhole', () {
    test('keeps a journey that has an id of its own', () async {
      final own = planned(joined.first, id: 'own');

      final whole = await JourneyGraphService.planWhole(
        own,
        fetch: (_, _) async => fail('nothing to ask'),
      );

      expect(whole.journey, same(own));
    });

    /// What planning [joined]'s first journey comes to when the request
    /// fails with [error].
    Future<NotPlanned?> problemWith(Object error) async =>
        (await JourneyGraphService.planWhole(
          joined.first,
          fetch: (_, _) async => throw error,
        )).problem;

    test('can be tried again when the planner gave no answer', () async {
      for (final error in [
        Exception('offline'),
        TransitousApiException('timed out'),
        TransitousApiException('too many requests', statusCode: 429),
        TransitousApiException('bad gateway', statusCode: 502),
      ]) {
        final problem = await problemWith(error);
        expect(problem, NotPlanned.unreachable, reason: '$error');
        expect(problem!.canRetry, isTrue);
      }
    });

    test('is not to be tried again when the planner refused it', () async {
      final problem = await problemWith(
        TransitousApiException('invalid leg structure', statusCode: 400),
      );

      expect(problem, NotPlanned.refused);
      expect(problem!.canRetry, isFalse);
    });

    test('logs which check turned a journey down', () async {
      final logged = <String>[];
      final sink = AppLog.sink;
      AppLog.sink = (record, {required toPlatform}) =>
          logged.add(record.message);
      addTearDown(() => AppLog.sink = sink);

      await JourneyGraphService.planWhole(
        joined.first,
        fetch: (_, _) async => planned(joined.last),
      );
      await JourneyGraphService.planWhole(
        joined.first,
        fetch: (_, _) async => Itinerary.fromJson(joined.first.sourceJson!),
      );

      expect(
        logged,
        containsAllInOrder([
          'Joined journey left out: otherRides',
          'Joined journey left out: noId',
        ]),
      );
    });
  });

  test('asks for a rented way to the first ride no wider than it is', () async {
    // Any vehicle within the server's two hours takes it past its timeout.
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final json =
        jsonDecode(
              File(
                'test/fixtures/transitous/plan_itinerary_rental.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final journey = Itinerary.fromJson({...json}..remove('id'));
    http.Request? sent;
    final before = TransitousClient.instance;
    addTearDown(() => TransitousClient.instance = before);
    TransitousClient.instance = TransitousClient(
      httpClient: MockClient((request) async {
        sent = request;
        return http.Response.bytes(utf8.encode(jsonEncode(json)), 200);
      }),
    );

    final whole = await JourneyGraphService.planWhole(
      journey,
      fetch: await JourneyGraphService.joinedFetcher(RoutingOptions.defaults),
    );

    expect(whole.journey?.id, json['id']);
    final query = sent!.url.queryParameters;
    // 17 minutes, and five of room.
    expect(query['maxPreTransitTime'], '${22 * 60}');
    expect(query['preTransitRentalProviders'], 'de-DottBerlin');
    expect(query['detailedLegs'], 'true');
    final asked = (jsonDecode(sent!.body) as Map)['id']['legs'] as List;
    expect(asked.map((leg) => leg['mode']), ['RENTAL', 'SUBWAY', 'WALK']);
  });

  group('staying on past Leipzig Hbf, to Erfurt', () {
    const ice91ToErfurt = Timed(
      'ice 91',
      hauptbahnhof,
      (8, 55),
      erfurt,
      (10, 50),
      calls: {leipzig: (10, 5)},
    );
    // Leipzig Hbf as another feed has it.
    const leipzigElsewhere = FixturePlace(
      'Leipzig, Hauptbahnhof',
      51.3452,
      12.3810,
      stopId: 'other_leipzig',
    );
    final planA = timed([s5, ice91, ic2447]);
    final lock = RideLock(
      planA,
      planA.legs.firstWhere((leg) => leg.tripId == 'ice 91'),
    );
    final service = timed([ice91ToErfurt]).legs.single;

    /// The rides of the ways left of [onward], searched from Erfurt.
    Future<List<String>> waysOn(
      List<List<Timed>> onward, {
      bool hasViaLeft = false,
    }) async {
      final found = [for (final rides in onward) timed(rides)];
      final ways = await JourneyGraphService.stayingOn(
        lock,
        trip: (_) async => service,
        plan: (_, _) async => found,
        fetch: plannerOf([planA, ...found]),
        hasViaLeft: hasViaLeft,
      );
      expect(ways.unchecked + ways.turnedDown, 0);
      return ways.journeys.map(ridesIn).toList();
    }

    const back = Timed('ice 692', erfurt, (11, 30), leipzigElsewhere, (12, 15));
    const re50Later = Timed('re50', leipzig, (12, 25), dresden, (14, 5));
    const through = Timed(
      'ice 1554',
      erfurt,
      (11, 35),
      dresden,
      (13, 40),
      calls: {leipzigElsewhere: (12, 20)},
    );
    const past = Timed('ec 7', erfurt, (11, 40), dresden, (14, 0));

    test('leaves out going back there to change', () async {
      expect(
        await waysOn([
          [back, re50Later],
        ]),
        isEmpty,
      );
    });

    test('leaves out a train that calls there on its way', () async {
      expect(
        await waysOn([
          [through],
        ]),
        isEmpty,
      );
    });

    test('keeps a way that does not come back', () async {
      expect(
        await waysOn([
          [back, re50Later],
          [past],
        ]),
        ['S5 ICE 91 EC 7'],
      );
    });

    test('keeps the way back while a via stop is still ahead', () async {
      expect(
        await waysOn([
          [back, re50Later],
        ], hasViaLeft: true),
        ['S5 ICE 91 ICE 692 RE50'],
      );
    });
  });

  group('comesBackTo', () {
    final close = hauptbahnhof.north(250, 'Next stop');
    final next = FixturePlace(close.name, close.lat, close.lon, stopId: 'next');
    List<Leg> onward(List<Timed> rides) => timed(rides).legs;
    final hbf = timed([s5]).legs.single.to;

    test('is not going on from a stop close by', () {
      expect(
        comesBackTo(hbf, onward([Timed('m1', next, (8, 10), zoo, (8, 20))])),
        isFalse,
      );
    });

    test('is going away from a stop close by and back', () {
      expect(
        comesBackTo(
          hbf,
          onward([
            Timed('m1', next, (8, 10), zoo, (8, 20)),
            const Timed('re1', zoo, (8, 30), hauptbahnhof, (8, 36)),
          ]),
        ),
        isTrue,
      );
    });

    test('is nothing with no ride left', () {
      expect(comesBackTo(hbf, const []), isFalse);
    });

    test('is not passing it on a train nobody can board there', () {
      final json = timed([
        const Timed(
          're1',
          zoo,
          (8, 30),
          ostkreuz,
          (8, 50),
          calls: {hauptbahnhof: (8, 36)},
        ),
      ]).sourceJson!;
      final leg = (json['legs'] as List).single as Map<String, dynamic>;
      final stop = (leg['intermediateStops'] as List).single as Map;
      expect(comesBackTo(hbf, Itinerary.fromJson(json).legs), isTrue);

      stop['pickupType'] = 'NOT_ALLOWED';
      expect(comesBackTo(hbf, Itinerary.fromJson(json).legs), isFalse);
    });
  });

  group('staying on the locked ride', () {
    // ICE 1009 got off one stop before Ingolstadt: staying on to Ingolstadt
    // is the way on that a search from that stop cannot find.
    final stops = ice1009.intermediateStops;
    final before = stops.last;
    final short = ice1009.sliceBetween(ice1009.from, before);
    final lock = RideLock(
      viaIngolstadt.withLegs([
        for (final leg in viaIngolstadt.legs)
          if (leg == ice1009) short else leg,
      ]),
      short,
    );

    test('finds the stop after where the ride gets off', () {
      expect(stopAfter(ice1009, short)?.stopId, ice1009.to.stopId);
      expect(stopAfter(ice1009, ice1009), isNull);
    });

    test('rides on to the next stop and changes there', () {
      final (joined, ride) = stayOn(
        lock,
        ice1009,
        ice1009.to,
        onward.first,
        margin: JourneyGraphService.changeMargin,
      )!;

      expect(ride.to.stopId, ice1009.to.stopId);
      expect(ride.from.stopId, ice1009.from.stopId);
      expect(joined.legs, contains(ride));
      expect(joined.legs, isNot(contains(short)));
      expect(joined.endTime, onward.first.endTime);
    });

    test('drops a change at the next stop made in less than the margin', () {
      expect(
        stayOn(
          lock,
          ice1009,
          ice1009.to,
          onward.first,
          margin:
              onward.first.startTime.difference(ice1009.endTime) +
              const Duration(minutes: 1),
        ),
        isNull,
      );
    });

    test('carries on in the same ride when the search does', () async {
      // From the stop before Ingolstadt, the search boards ICE 1009 again.
      final again = Itinerary(
        duration: 0,
        startTime: before.timeAtStop!,
        endTime: onward.first.endTime,
        transfers: 1,
        legs: [ice1009.sliceBetween(before, ice1009.to), ...onward.first.legs],
      );

      final (joined, ride) = stayOn(
        lock,
        ice1009,
        before,
        again,
        margin: JourneyGraphService.changeMargin,
      )!;

      expect(ride.to.stopId, ice1009.to.stopId);
      expect(joined.legs.where((leg) => leg.tripId == ice1009.tripId), [ride]);
    });

    final staying = [
      for (final continuation in onward)
        if (stayOn(
              lock,
              ice1009,
              ice1009.to,
              continuation,
              margin: JourneyGraphService.changeMargin,
            )
            case (final joined, _))
          joined,
    ];

    test('plans each as one journey, from the stop after', () async {
      DateTime? searchedAt;
      final found = await JourneyGraphService.stayingOn(
        lock,
        trip: (_) async => ice1009,
        plan: (from, at) async {
          expect(from.stopId, ice1009.to.stopId);
          searchedAt = at;
          return onward;
        },
        fetch: (id, _) async => planned(
          staying.firstWhere(
            (it) => listEquals(_tripsOf(it), [
              for (final leg in id.legs)
                if (leg.tripId.isNotEmpty) leg.tripId,
            ]),
          ),
        ),
      );

      expect(searchedAt, ice1009.to.timeAtTerminus);
      expect(found.journeys, isNotEmpty);
      expect(found.unchecked, 0);
      expect(
        found.journeys.first.legs.any((leg) => leg.tripId == ice1009.tripId),
        true,
      );
    });

    test('leaves out and counts what the planner could not plan', () async {
      final found = await JourneyGraphService.stayingOn(
        lock,
        trip: (_) async => ice1009,
        plan: (_, _) async => onward,
        fetch: (_, _) async => throw Exception('offline'),
      );

      expect(found.journeys, isEmpty);
      expect(found.unchecked, greaterThan(0));
    });

    test('finds nothing at the end of the line', () async {
      final found = await JourneyGraphService.stayingOn(
        RideLock(viaIngolstadt, ice1009),
        trip: (_) async => ice1009,
        plan: (_, _) async => fail('nothing to search'),
        fetch: (_, _) async => fail('nothing to plan'),
      );

      expect(found.journeys, isEmpty);
      expect(found.unchecked, 0);
    });

    test('merges with the changes, by arrival, each journey once', () {
      final changing = joined;
      final merged = JourneyGraphService.mergeOnward(changing, [
        joined.last,
        // The way the lock was found: on the same vehicles as the first
        // change, and no sooner.
        lock.itinerary,
      ]);

      expect(merged, changing);
      final arrivals = merged.map((it) => it.endTime).toList();
      expect(arrivals, [...arrivals]..sort());
    });

    test('leaves out staying on for the same vehicles, a stop later', () {
      // Staying on to Ingolstadt and boarding the onward train there,
      // when changing a stop earlier boards the very same train.
      final (stayingOn, _) = stayOn(
        lock,
        ice1009,
        ice1009.to,
        onward.first,
        margin: JourneyGraphService.changeMargin,
      )!;
      final changing = stayingOn.withLegs([
        for (final leg in stayingOn.legs)
          if (leg.tripId == ice1009.tripId) short else leg,
      ]);

      expect(JourneyGraphService.mergeOnward([changing], [stayingOn]), [
        changing,
      ]);
    });

    test('keeps staying on that arrives earlier on the same vehicles', () {
      final (stayingOn, _) = stayOn(
        lock,
        ice1009,
        ice1009.to,
        onward.first,
        margin: JourneyGraphService.changeMargin,
      )!;
      final later = stayingOn.legs.last;
      final changing = Itinerary(
        duration: stayingOn.duration + 600,
        startTime: stayingOn.startTime,
        endTime: stayingOn.endTime.add(const Duration(minutes: 10)),
        transfers: stayingOn.transfers,
        legs: [
          for (final leg in stayingOn.legs)
            if (leg.tripId == ice1009.tripId) short else leg,
        ],
      );

      expect(later, isNotNull);
      expect(JourneyGraphService.mergeOnward([changing], [stayingOn]), [
        stayingOn,
        changing,
      ]);
    });
  });
}
