import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/providers/journey_locks_controller.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/utils/journey_graph.dart';

List<Itinerary> _load(String name) => ItineraryResponse.fromJson(
  jsonDecode(File('test/fixtures/transitous/$name.json').readAsStringSync())
      as Map<String, dynamic>,
).itineraries;

final _query = JourneyQuery(
  from: const PlannerPlace.at(52.29, 13.63),
  to: const PlannerPlace.at(47.54, 9.68),
  time: TimeSelection(
    dateTime: DateTime.utc(2026, 10, 27, 9, 40),
    isArriveBy: false,
  ),
);

GraphStation _station(String name) =>
    GraphStation(id: 'feed_$name', name: name);

void main() {
  final results = _load('plan_journey_graph');
  final onward = _load('plan_journey_graph_onward');
  final viaIngolstadt = results.firstWhere(
    (it) => it.legs.any((leg) => leg.displayName == 'ICE 1009'),
  );
  final ice1009 = viaIngolstadt.legs.firstWhere(
    (leg) => leg.displayName == 'ICE 1009',
  );

  late List<JourneyGraphSearch> searches;
  late JourneyLocksController controller;

  setUp(() {
    searches = [];
    controller = JourneyLocksController(
      query: () => _query,
      search: (search) async {
        searches.add(search);
        final lock = search.lock;
        if (lock == null) return JourneyGraphPage(results);
        return JourneyGraphPage(
          continueAfter(lock.itinerary, lock.upTo, onward),
        );
      },
    );
  });

  tearDown(() => controller.dispose());

  test('starts with nothing locked and nothing searched', () {
    expect(controller.isLocked, isFalse);
    expect(controller.results, isNull);
    expect(searches, isEmpty);
  });

  test('sends locked stations as via stops', () async {
    controller.toggleStation(_station('Ulm'));
    await pumpEventQueue();

    expect(searches.single.via.single.name, 'Ulm');
    expect(controller.results, results);
  });

  test('refuses a station past what the planner takes', () async {
    controller.toggleStation(_station('Ulm'));
    controller.toggleStation(_station('Augsburg'));
    await pumpEventQueue();
    searches.clear();

    controller.toggleStation(_station('Kempten'));
    await pumpEventQueue();

    expect(searches, isEmpty);
    expect(controller.stations.map((s) => s.name), ['Ulm', 'Augsburg']);
    expect(
      controller.problem,
      'Only 2 via stops are possible. Remove one first.',
    );
  });

  test('does not send a station the fixed part already passes', () async {
    controller.lockRide(viaIngolstadt, ice1009);
    controller.toggleStation(GraphStation.of(ice1009, arriving: true));
    await pumpEventQueue();

    expect(searches.last.lock?.key, GraphRide.keyOf(ice1009));
    expect(searches.last.openVias(const []).stops, isEmpty);
  });

  test('a ride lock shows what goes on from where it gets off', () async {
    controller.lockRide(viaIngolstadt, ice1009);
    await pumpEventQueue();

    expect(controller.results, hasLength(onward.length));
    expect(
      controller.results!.first.legs.map((leg) => leg.displayName),
      contains('ICE 1009'),
    );
  });

  group('letting go', () {
    final ice1507 = results
        .expand((it) => it.legs)
        .firstWhere((leg) => leg.displayName == 'ICE 1507');
    final via1507 = results.firstWhere((it) => it.legs.contains(ice1507));

    test('undoes nothing with nothing locked', () {
      expect(controller.canLetGo, isFalse);
      controller.letGo();
      expect(searches, isEmpty);
    });

    test('takes the latest lock first, whatever kind it is', () async {
      controller
        ..toggleStation(_station('Ulm'))
        ..lockRide(viaIngolstadt, ice1009)
        ..toggleStation(_station('Augsburg'))
        ..letGo();
      expect(controller.stations.map((s) => s.name), ['Ulm']);
      expect(controller.lock, isNotNull);

      controller.letGo();
      expect(controller.lock, isNull);
      expect(controller.stations.map((s) => s.name), ['Ulm']);

      controller.letGo();
      expect(controller.isLocked, isFalse);
      expect(controller.canLetGo, isFalse);
      await pumpEventQueue();
      expect(controller.results, isNull);
    });

    test('a ride locked in another\'s place is one lock', () {
      controller
        ..lockRide(viaIngolstadt, ice1009)
        ..catchRide(via1507, ice1507)
        ..letGo();

      expect(controller.isLocked, isFalse);
    });

    test('passes over what was taken off already', () {
      controller
        ..toggleStation(_station('Ulm'))
        ..lockRide(viaIngolstadt, ice1009)
        ..unlockRide()
        ..letGo();
      expect(controller.isLocked, isFalse);

      controller
        ..toggleStation(_station('Ulm'))
        ..clear();
      expect(controller.canLetGo, isFalse);
    });

    group('on a screen opened on a ride', () {
      setUp(() => controller.openOn(RideLock(viaIngolstadt, ice1009)));

      test('that ride is not one to let go', () {
        expect(controller.isLocked, isTrue);
        expect(controller.canLetGo, isFalse);
      });

      test('it comes back once one in its place is let go', () {
        controller
          ..toggleStation(_station('Ulm'))
          ..catchRide(via1507, ice1507)
          ..letGo();

        expect(controller.lock?.upTo, ice1009);
        expect(controller.catching, isNull);
        expect(controller.locks.rideKeys, {GraphRide.keyOf(ice1009)});
        expect(controller.locks.keepsAfter, isFalse);
        expect(controller.stations.single.name, 'Ulm');

        controller.letGo();
        expect(controller.canLetGo, isFalse);
      });

      test('it stays off once taken off', () {
        controller
          ..unlockRide()
          ..lockRide(via1507, ice1507)
          ..letGo();

        expect(controller.isLocked, isFalse);
      });
    });
  });

  group('what the results keep to', () {
    test('is the locks once their search answered', () async {
      controller.lockRide(viaIngolstadt, ice1009);
      expect(controller.resultsKeepLocks, isFalse);
      await pumpEventQueue();
      expect(controller.resultsKeepLocks, isTrue);

      // Those of the lock before stay until the next one's search answers.
      controller.toggleStation(_station('Ulm'));
      expect(controller.results, isNotNull);
      expect(controller.resultsKeepLocks, isFalse);
      await pumpEventQueue();
      expect(controller.resultsKeepLocks, isTrue);

      controller.retry();
      expect(controller.resultsKeepLocks, isTrue);
    });

    test('is not the locks when their search finds nothing', () async {
      final locks = JourneyLocksController(
        query: () => _query,
        search: (search) async =>
            JourneyGraphPage(search.lock == null ? results : const []),
      );
      addTearDown(locks.dispose);
      locks.toggleStation(_station('Ulm'));
      await pumpEventQueue();
      locks.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(locks.results, results);
      expect(locks.resultsKeepLocks, isFalse);
    });
  });

  group('journeys the planner could not check', () {
    /// A controller whose searches on from a lock find [found], and leave
    /// out [unchecked] the planner could not plan whole.
    JourneyLocksController withUnchecked(
      int unchecked, {
      List<Itinerary>? found,
      List<JourneyGraphSearch>? asked,
    }) => JourneyLocksController(
      query: () => _query,
      search: (search) async {
        asked?.add(search);
        return JourneyGraphPage(
          found ?? continueAfter(search.lock!.itinerary, ice1009, onward),
          unchecked: unchecked,
        );
      },
    );

    test('shows the rest and says how many were left out', () async {
      final locks = withUnchecked(2);
      addTearDown(locks.dispose);

      locks.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(locks.results, hasLength(onward.length));
      expect(locks.problem, 'Could not check 2 more ways.');
      expect(locks.canRetry, isTrue);
    });

    test('says so when none could be checked', () async {
      final locks = withUnchecked(3, found: const []);
      addTearDown(locks.dispose);

      locks.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(locks.problem, 'Could not check the ways found.');
      expect(locks.canRetry, isTrue);
    });

    /// A controller whose searches on from a lock find [found], with
    /// [turnedDown] ways left out for their changes and [unchecked] with no
    /// answer.
    JourneyLocksController withTurnedDown(
      int turnedDown, {
      int unchecked = 0,
      List<Itinerary>? found,
    }) => JourneyLocksController(
      query: () => _query,
      search: (search) async => JourneyGraphPage(
        found ?? continueAfter(search.lock!.itinerary, ice1009, onward),
        unchecked: unchecked,
        turnedDown: turnedDown,
      ),
    );

    test('says changes don\'t work, with no retry, when turned down', () async {
      for (final (turnedDown, found, problem) in [
        (1, null, 'Left out 1 way whose changes don\'t work.'),
        (3, null, 'Left out 3 ways whose changes don\'t work.'),
        (3, const <Itinerary>[], 'No way found whose changes work.'),
      ]) {
        final locks = withTurnedDown(turnedDown, found: found);
        addTearDown(locks.dispose);

        locks.lockRide(viaIngolstadt, ice1009);
        await pumpEventQueue();

        expect(locks.problem, problem);
        expect(locks.canRetry, isFalse);
      }
    });

    test('speaks of those to try again first', () async {
      final locks = withTurnedDown(3, unchecked: 1);
      addTearDown(locks.dispose);

      locks.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(locks.problem, 'Could not check 1 more way.');
      expect(locks.canRetry, isTrue);
    });

    test('a later page turned down keeps an earlier retry', () async {
      final locks = JourneyLocksController(
        query: () => _query,
        search: (search) async {
          final joined = continueAfter(search.lock!.itinerary, ice1009, onward);
          return search.pageCursor == null
              ? JourneyGraphPage(joined, unchecked: 1, later: 'later')
              : JourneyGraphPage(joined, turnedDown: 2);
        },
      );
      addTearDown(locks.dispose);
      locks.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      await locks.loadLater();

      expect(locks.problem, 'Could not check 1 more way.');
      expect(locks.canRetry, isTrue);
    });

    test('searches again as it was on retry', () async {
      final asked = <JourneyGraphSearch>[];
      final locks = withUnchecked(1, asked: asked);
      addTearDown(locks.dispose);
      locks.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      locks.retry();
      await pumpEventQueue();

      expect(asked, hasLength(2));
      expect(asked.last.lock?.key, asked.first.lock?.key);
    });

    test('offers no retry when every journey was checked', () async {
      controller.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(controller.problem, isNull);
      expect(controller.canRetry, isFalse);
    });

    test('offers no retry for a station too many', () async {
      controller.toggleStation(_station('Ulm'));
      controller.toggleStation(_station('Augsburg'));
      await pumpEventQueue();
      controller.toggleStation(_station('Kempten'));

      expect(controller.canRetry, isFalse);
    });
  });

  group('catching a ride', () {
    const elsewhere = PlannerPlace.stop('alex', 52.5219, 13.4132);

    test('searches from where the query starts by default', () async {
      controller.catchRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(searches.single.catchRide?.upTo, ice1009);
      expect(searches.single.query.from, _query.from);
      expect(searches.single.query.to, _query.to);
      expect(controller.catchingFrom, isNull);
    });

    test('searches from the start picked, and names it', () async {
      controller.catchRide(
        viaIngolstadt,
        ice1009,
        from: elsewhere,
        fromName: 'Alexanderplatz',
      );
      await pumpEventQueue();

      expect(searches.single.query.from, elsewhere);
      expect(searches.single.query.to, _query.to);
      expect(searches.single.query.time, _query.time);
      expect(controller.catchingFrom, 'Alexanderplatz');
    });

    test('keeps the start picked as stations are locked', () async {
      controller.catchRide(viaIngolstadt, ice1009, from: elsewhere);
      controller.toggleStation(_station('Ulm'));
      await pumpEventQueue();

      expect(searches.last.query.from, elsewhere);
      expect(searches.last.via.single.name, 'Ulm');
    });

    test('lets go of the start with the ride', () async {
      controller.catchRide(
        viaIngolstadt,
        ice1009,
        from: elsewhere,
        fromName: 'Alexanderplatz',
      );
      controller.lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();
      expect(controller.catchingFrom, isNull);
      expect(searches.last.query.from, _query.from);

      controller.catchRide(viaIngolstadt, ice1009, from: elsewhere);
      controller.unlockRide();
      controller.catchRide(viaIngolstadt, ice1009);
      await pumpEventQueue();
      expect(searches.last.query.from, _query.from);
    });
  });

  test('clearing drops every lock without searching', () async {
    controller.lockRide(viaIngolstadt, ice1009);
    controller.toggleStation(_station('Ulm'));
    await pumpEventQueue();
    searches.clear();

    controller.clear();
    await pumpEventQueue();

    expect(controller.isLocked, isFalse);
    expect(controller.lock, isNull);
    expect(controller.stations, isEmpty);
    expect(controller.results, isNull);
    expect(searches, isEmpty);
  });

  test('opens on a fixed journey and searches on from it at once', () async {
    final opened = JourneyLocksController(
      query: () => _query,
      initialLock: RideLock(viaIngolstadt, ice1009),
      search: (search) async {
        searches.add(search);
        return JourneyGraphPage(continueAfter(viaIngolstadt, ice1009, onward));
      },
    );
    addTearDown(opened.dispose);

    expect(opened.results, [viaIngolstadt]);
    expect(opened.searching, isTrue);
    await pumpEventQueue();

    expect(opened.searching, isFalse);
    expect(opened.results, hasLength(onward.length));
  });

  group('with via stops of the rider\'s own', () {
    /// A controller of a search through [own], asking the planner nothing
    /// it would refuse. It finds [found], a search's own results by default.
    JourneyLocksController through(
      List<String> own, {
      List<Itinerary>? found,
      RideLock? lock,
    }) {
      final options = RoutingOptions(
        via: [
          for (final name in own)
            ViaStopOption(stopId: 'feed_$name', name: name),
        ],
      );
      final controller = JourneyLocksController(
        query: () => JourneyQuery(
          from: _query.from,
          to: _query.to,
          time: _query.time,
          options: options,
        ),
        initialLock: lock,
        search: (search) async {
          if (search.openVias(options.via).stops.length >
              JourneyGraphService.maxVia) {
            throw const TooManyViaStops();
          }
          searches.add(search);
          return JourneyGraphPage(found ?? results);
        },
      );
      addTearDown(controller.dispose);
      return controller;
    }

    List<String> sent(List<String> own) => [
      for (final via in searches.last.openVias([
        for (final name in own) ViaStopOption(stopId: 'feed_$name', name: name),
      ]).stops)
        via.name,
    ];

    test('refuses a station past them, changing nothing', () async {
      final controller = through(['Ulm', 'Augsburg']);

      controller.toggleStation(_station('Kempten'));
      await pumpEventQueue();

      expect(searches, isEmpty);
      expect(controller.stations, isEmpty);
      expect(controller.isLocked, isFalse);
      expect(controller.canLetGo, isFalse);
      expect(controller.results, isNull);
      expect(controller.canRetry, isFalse);
      expect(
        controller.problem,
        'Only 2 via stops are possible. Remove one first.',
      );
    });

    test('keeps what a lock found when it refuses the next', () async {
      final controller = through(['Ulm'])..toggleStation(_station('Augsburg'));
      await pumpEventQueue();
      expect(sent(['Ulm']), ['Ulm', 'Augsburg']);

      controller.toggleStation(_station('Kempten'));
      await pumpEventQueue();

      expect(searches, hasLength(1));
      expect(controller.results, results);
      expect(controller.resultsKeepLocks, isTrue);
      expect(controller.stations.single.name, 'Augsburg');
    });

    test('locks one of them without counting it twice', () async {
      final controller = through(['Ulm', 'Augsburg'])
        ..toggleStation(_station('Ulm'));
      await pumpEventQueue();

      expect(controller.problem, isNull);
      expect(sent(['Ulm', 'Augsburg']), ['Ulm', 'Augsburg']);

      // Let go of, it is still the rider's own.
      controller
        ..lockRide(viaIngolstadt, ice1009)
        ..toggleStation(_station('Ulm'));
      await pumpEventQueue();
      expect(controller.stations, isEmpty);
      expect(sent(['Ulm', 'Augsburg']), ['Ulm', 'Augsburg']);
    });

    test('counts none the locked ride has passed', () async {
      final passed = ice1009.intermediateStops.first.name;
      final own = ['Ulm', passed];
      final controller = through(own)
        ..lockRide(viaIngolstadt, ice1009)
        ..toggleStation(_station('Kempten'));
      await pumpEventQueue();
      expect(controller.problem, isNull);
      expect(sent(own), ['Ulm', 'Kempten']);
      final searched = searches.length;

      // Without the ride it is ahead again, and one too many.
      controller.unlockRide();
      await pumpEventQueue();
      expect(searches, hasLength(searched));
      expect(controller.searching, isFalse);
      expect(controller.resultsKeepLocks, isFalse);
      expect(controller.canRetry, isFalse);
      expect(controller.problem, startsWith('Only 2 via stops'));

      controller.toggleStation(_station('Kempten'));
      await pumpEventQueue();
      expect(controller.isLocked, isFalse);
      expect(controller.problem, isNull);
    });

    test('names them where nothing is found', () async {
      Future<String?> problemWith(List<String> own) async {
        final controller = through(
          own,
          found: const [],
          lock: RideLock(viaIngolstadt, ice1009),
        );
        await pumpEventQueue();
        return controller.problem;
      }

      expect(await problemWith([]), 'Nothing found that keeps these locks.');
      expect(
        await problemWith(['Ulm']),
        'Nothing found that keeps these locks and your via stop.',
      );
      expect(
        await problemWith(['Ulm', 'Augsburg']),
        'Nothing found that keeps these locks and your via stops.',
      );
      // Passed already, it is no reason.
      expect(
        await problemWith([ice1009.from.name]),
        'Nothing found that keeps these locks.',
      );
    });
  });

  group('pages', () {
    late List<JourneyGraphSearch> asked;
    JourneyLocksController paged() {
      asked = [];
      final controller = JourneyLocksController(
        query: () => _query,
        search: (search) async {
          asked.add(search);
          return switch (search.pageCursor) {
            null => JourneyGraphPage(
              [results[1]],
              earlier: search.lock == null ? 'before' : null,
              later: 'after',
            ),
            'before' => JourneyGraphPage([results[0]], earlier: 'before-2'),
            _ => JourneyGraphPage([results[2]]),
          };
        },
      );
      addTearDown(controller.dispose);
      return controller;
    }

    test('adds the page after, with the cursor the search gave', () async {
      final controller = paged()..toggleStation(_station('Ulm'));
      await pumpEventQueue();

      await controller.loadLater();

      expect(asked.last.pageCursor, 'after');
      expect(asked.last.via.single.name, 'Ulm');
      expect(controller.results, [results[1], results[2]]);
      expect(controller.resultsCenter, 0);
      expect(controller.hasLater, isFalse);
    });

    test('adds the page before in front', () async {
      final controller = paged()..toggleStation(_station('Ulm'));
      await pumpEventQueue();

      await controller.loadEarlier();

      expect(controller.results, [results[0], results[1]]);
      expect(controller.resultsCenter, 1);
      expect(controller.hasEarlier, isTrue);

      // A new search starts over.
      controller.toggleStation(_station('Augsburg'));
      await pumpEventQueue();
      expect(controller.resultsCenter, 0);
    });

    test('has nothing earlier on from a locked ride', () async {
      final controller = paged()..lockRide(viaIngolstadt, ice1009);
      await pumpEventQueue();

      expect(controller.hasEarlier, isFalse);
      expect(controller.hasLater, isTrue);
    });

    test('drops a page that lands after the locks changed', () async {
      final controller = paged()..toggleStation(_station('Ulm'));
      await pumpEventQueue();

      final page = controller.loadLater();
      controller.toggleStation(_station('Ulm'));
      await page;
      await pumpEventQueue();

      expect(controller.isLocked, isFalse);
      expect(controller.results, isNull);
    });
  });
}
