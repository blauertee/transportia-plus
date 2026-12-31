import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/utils/journey_graph.dart';

import '../support/plan_fixtures.dart';

List<Itinerary> _load(String name) => ItineraryResponse.fromJson(
  jsonDecode(File('test/fixtures/transitous/$name.json').readAsStringSync())
      as Map<String, dynamic>,
).itineraries;

void main() {
  // Wildau → Lindau Insel: two results that both take ICE 1507 to München,
  // one over ICE 1009 to Ingolstadt; and the search on from Ingolstadt.
  final results = _load('plan_journey_graph');
  final onward = _load('plan_journey_graph_onward');
  final viaIngolstadt = results.firstWhere(
    (it) => it.legs.any((leg) => leg.displayName == 'ICE 1009'),
  );
  final ice1009 = viaIngolstadt.legs.firstWhere(
    (leg) => leg.displayName == 'ICE 1009',
  );

  group('JourneyGraph.build', () {
    test('draws a ride two results share once, between their columns', () {
      final graph = JourneyGraph.build(results);
      final ice1507 = graph.rides.where(
        (ride) => ride.leg.displayName == 'ICE 1507',
      );

      expect(ice1507, hasLength(1));
      expect(ice1507.single.itineraries, hasLength(2));
      expect(ice1507.single.slot, 0.5);
    });

    test('orders the results by departure', () {
      final graph = JourneyGraph.build(results.reversed.toList());
      final starts = graph.itineraries.map((it) => it.startTime).toList();

      expect(starts, [...starts]..sort());
    });

    test(
      'puts results leaving together next to those they share rides with',
      () {
        // EST 9036 first; then two on EST 9040, one of which takes the same
        // TGV on as the first. That one goes next to it.
        final graph = JourneyGraph.build(_load('plan_same_departure'));
        final tgv = graph.rides.singleWhere(
          (ride) => ride.leg.displayName == 'TGV INOUI 2465',
        );
        final est9040 = graph.rides.singleWhere(
          (ride) => ride.leg.displayName == 'EST 9040',
        );

        expect(tgv.itineraries, [0, 1]);
        expect(est9040.itineraries, [1, 2]);
      },
    );
  });

  group('JourneyGraph.build, results that share rides after the start', () {
    // Pankow → Potsdam: at 10:00 on foot to the S2, at 10:01 by U2, at 10:05
    // by tram 50 to the same S2, and on the same rides from there.
    final graph = JourneyGraph.build(_load('plan_shared_after_first_mile'));

    test('puts results that share rides side by side', () {
      final s2 = graph.rides.where((ride) => ride.leg.displayName == 'S2');
      final shared = s2.firstWhere((ride) => ride.itineraries.length > 1);

      expect(shared.itineraries, [0, 1]);
      expect(
        graph.itineraries[1].legs.any((leg) => leg.displayName == '50'),
        isTrue,
      );
    });

    test('keeps departure order where nothing is shared', () {
      final u2 = [
        for (final (i, it) in graph.itineraries.indexed)
          if (it.legs.any((leg) => leg.displayName == 'U2')) i,
      ];
      final starts = [for (final i in u2) graph.itineraries[i].startTime];

      expect(starts, [...starts]..sort());
    });
  });

  group('JourneyGraph.build, results that get off one train apart', () {
    // Köln → Amsterdam: four results by coach over Rotterdam, all on the
    // same coach and then the same Intercity. The first and last stay on
    // it to Amsterdam Centraal; the two between get off at Leiden.
    final graph = JourneyGraph.build(_load('plan_split_ride'));
    final intercity = graph.rides.singleWhere(
      (ride) =>
          ride.leg.mode == 'REGIONAL_RAIL' &&
          ride.leg.from.name == 'Rotterdam Centraal',
    );

    test('draws the train once, across every result on it', () {
      expect(intercity.itineraries, [0, 1, 2, 3]);
      expect(intercity.end, intercity.legOf(0).endTime);
    });

    test('knows where each result gets off it', () {
      final offAt = {
        for (final i in intercity.itineraries) intercity.legOf(i).to.name,
      };

      expect(offAt, {'Amsterdam Centraal', 'Leiden Centraal'});
    });

    test('changes off it where the results changing get off', () {
      final off = graph.changes.where((change) => change.from == intercity);

      expect(off.map((change) => change.alighting.name).toSet(), {
        'Leiden Centraal',
      });
      for (final change in off) {
        expect(change.off.endTime.isBefore(intercity.end), isTrue);
      }
    });
  });

  group('JourneyGraph.build, results boarding one train apart', () {
    // Alexanderplatz → München Hbf: one result boards ICE 371 at Berlin
    // Hbf, the other at Südkreuz eight minutes later.
    final results = _load('plan_one_train');
    ({GraphRide ice, int hbf, int suedkreuz}) ice371(JourneyGraph graph) {
      final ice = graph.rides.singleWhere(
        (ride) => ride.leg.displayName == 'ICE 371',
      );
      int boardsAt(String name) => ice.itineraries.singleWhere(
        (i) => ice.legOf(i).from.name.contains(name),
      );
      return (
        ice: ice,
        hbf: boardsAt('Hauptbahnhof'),
        suedkreuz: boardsAt('Südkreuz'),
      );
    }

    test('draws the train once, from where the first gets on', () {
      final graph = JourneyGraph.build(results);
      final (:ice, :hbf, :suedkreuz) = ice371(graph);

      expect(ice.itineraries, [0, 1]);
      expect(ice.start, ice.legOf(hbf).startTime);
      expect(ice.legOf(suedkreuz).startTime.isAfter(ice.start), isTrue);
      expect(ice.keys, hasLength(2));
    });

    test('changes onto it where each result gets on', () {
      final graph = JourneyGraph.build(results);
      final (:ice, :hbf, :suedkreuz) = ice371(graph);
      final onto = {
        for (final change in graph.changes)
          if (change.to == ice) change.boarding.name: change.on,
      };

      expect(onto.values.toSet(), {ice.legOf(hbf), ice.legOf(suedkreuz)});
      // Getting on midway is on the scale, for the change to end at.
      expect(graph.events, contains(ice.legOf(suedkreuz).startTime));
    });

    test(
      'a result starting on it midway, on foot to nowhere, is beside it',
      () {
        // The Südkreuz result as a plan from Südkreuz itself: no walk and no
        // ride before ICE 371, so nothing leads from its column to the bar.
        final trimmed = results[1].withLegs([
          ...results[1].legs.skipWhile((leg) => leg.displayName != 'ICE 371'),
        ]);
        final graph = JourneyGraph.build([results.first, trimmed]);
        final ice = graph.rides.singleWhere(
          (ride) => ride.leg.displayName == 'ICE 371',
        );
        final fromSuedkreuz = graph.departures.singleWhere(
          (end) => end.ride == ice,
        );

        expect(ice.itineraries, hasLength(2));
        expect(fromSuedkreuz.hasStreetLeg, isFalse);
        expect(fromSuedkreuz.slot, isNot(ice.slot));
        expect(fromSuedkreuz.besideRide, isTrue);
        // Every other end sits on its ride, or walks to it.
        for (final end in [...graph.departures, ...graph.arrivals]) {
          if (end != fromSuedkreuz) expect(end.besideRide, isFalse);
        }
      },
    );

    test('is one under another trip id, and two by another number', () {
      // The second result's ICE 371 under an id of its own, as another
      // timetable has it. Its name alone doesn't make it the same train.
      int barsWith(Map<String, dynamic> change) {
        final json =
            jsonDecode(
                  File(
                    'test/fixtures/transitous/plan_one_train.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>;
        final legs = ((json['itineraries'] as List)[1] as Map)['legs'] as List;
        legs
            .cast<Map<String, dynamic>>()
            .firstWhere((leg) => leg['displayName'] == 'ICE 371')
            .addAll({'tripId': 'another-trip', ...change});
        final graph = JourneyGraph.build(
          ItineraryResponse.fromJson(json).itineraries,
        );
        return graph.rides
            .where((ride) => ride.leg.displayName == 'ICE 371')
            .length;
      }

      expect(barsWith({}), 1);
      expect(barsWith({'tripShortName': 'ICE 1371'}), 2);
    });
  });

  group('JourneyGraph.build, results that share a ride apart', () {
    // A takes rides P, Q and R; B only P and Q; C only R. B goes next to
    // A, which it shares more with, so C, also on R, is one further on.
    Map<String, dynamic> journey(List<(String, int)> rides) {
      final legs = [
        for (final (trip, hour) in rides)
          ...planItineraryJson(
                departure: DateTime.utc(2026, 12, 21, hour),
                tripId: trip,
                routeName: trip,
                withEdgeWalks: false,
              )['legs']
              as List,
      ];
      return {
        ...planItineraryJson(departure: DateTime.utc(2026, 12, 21, 8)),
        'startTime': (legs.first as Map)['startTime'],
        'endTime': (legs.last as Map)['endTime'],
        'legs': legs,
      };
    }

    final graph = JourneyGraph.build([
      for (final rides in [
        [('P', 8), ('Q', 9), ('R', 10)],
        [('P', 8), ('Q', 9)],
        [('R', 10)],
      ])
        Itinerary.fromJson(journey(rides)),
    ]);

    test('draws it again for results with others between them', () {
      final r = graph.rides.where((ride) => ride.leg.displayName == 'R');

      expect(
        [for (final ride in r) ride.itineraries],
        [
          [0],
          [2],
        ],
      );
      // Still one ride, to lock.
      expect(r.map((ride) => ride.key).toSet(), hasLength(1));
    });
  });

  group('JourneyGraph ends', () {
    final graph = JourneyGraph.build(results);

    test('has a departure and an arrival for every result', () {
      final leaving = graph.departures.expand((end) => end.itineraries);
      final arriving = graph.arrivals.expand((end) => end.itineraries);

      expect(leaving.toList()..sort(), [
        for (var i = 0; i < graph.columnCount; i++) i,
      ]);
      expect(arriving.toList()..sort(), [
        for (var i = 0; i < graph.columnCount; i++) i,
      ]);
    });

    test('leaves and arrives when the result does, walks included', () {
      for (final end in graph.departures) {
        final itinerary = graph.itineraries[end.itineraries.first];
        expect(end.time, itinerary.startTime);
        expect(end.ride.leg, itinerary.legs.firstWhere((leg) => leg.isRide));
        // Every result walks to S Wildau first.
        expect(end.hasStreetLeg, isTrue);
      }
      for (final end in graph.arrivals) {
        expect(end.time, graph.itineraries[end.itineraries.first].endTime);
      }
    });

    test('knows how the way to the first ride goes, and how long', () {
      for (final end in graph.departures) {
        final itinerary = graph.itineraries[end.itineraries.first];
        expect(end.riddenLeg, isNull);
        expect(
          end.streetTime.inSeconds,
          itinerary.firstMileLegs.fold<int>(
            0,
            (sum, leg) => sum + leg.duration,
          ),
        );
      }
    });

    test('puts every end on the scale', () {
      for (final end in [...graph.departures, ...graph.arrivals]) {
        expect(graph.events, contains(end.time));
      }
      expect(
        graph.start,
        graph.departures
            .map((end) => end.time)
            .reduce((a, b) => a.isBefore(b) ? a : b),
      );
    });

    test('is centred across the results it is the end of', () {
      for (final end in graph.arrivals) {
        expect(end.slot, (end.firstColumn + end.lastColumn) / 2);
      }
    });
  });

  group('continueAfter', () {
    final joined = continueAfter(viaIngolstadt, ice1009, onward);

    test('keeps the journey up to the ride, then each onward result', () {
      expect(joined, hasLength(onward.length));
      for (var i = 0; i < joined.length; i++) {
        final legs = joined[i].legs;
        final cut = legs.indexWhere((leg) => leg.displayName == 'ICE 1009');
        expect(legs.sublist(0, cut + 1), [
          for (final leg in viaIngolstadt.legs.take(cut + 1)) leg,
        ]);
        expect(legs.sublist(cut + 1), onward[i].legs);
        expect(joined[i].startTime, viaIngolstadt.startTime);
        expect(joined[i].endTime, onward[i].endTime);
      }
    });

    test('carries no server id and no fare from either half', () {
      for (final itinerary in joined) {
        expect(itinerary.id, isNull);
        expect(itinerary.fare, isNull);
        expect(itinerary.ticketInfo, isEmpty);
      }
    });

    test('counts the changes of the whole journey', () {
      for (final itinerary in joined) {
        final rides = itinerary.legs.where((leg) => !leg.isStreet).length;
        expect(itinerary.transfers, rides - 1);
      }
    });

    test('has a snapshot that parses back into the same journey', () {
      for (final itinerary in joined) {
        final snapshot = Itinerary.fromJson(itinerary.sourceJson!);
        expect(snapshot.legs, hasLength(itinerary.legs.length));
        expect(snapshot.startTime, itinerary.startTime);
        expect(snapshot.endTime, itinerary.endTime);
        expect(snapshot.transfers, itinerary.transfers);
      }
    });

    test('joins nothing to a journey that does not take the ride', () {
      final other = results.firstWhere((it) => it != viaIngolstadt);

      expect(continueAfter(other, ice1009, onward), isEmpty);
    });
  });

  group('plannerItineraryId', () {
    final joined = continueAfter(viaIngolstadt, ice1009, onward).first;
    final cut = joined.legs.indexWhere((leg) => leg.displayName == 'ICE 1009');

    test('puts a walk between the locked ride and the next one', () {
      // The search on from Ingolstadt boards straight away.
      expect(joined.legs[cut + 1].isStreet, isFalse);

      final legs = plannerItineraryId(joined)!.legs;

      expect(legs, hasLength(joined.legs.length + 1));
      final walk = legs[cut + 1];
      expect(walk.mode, 'WALK');
      expect(walk.tripId, isEmpty);
      expect(walk.fromId, ice1009.to.stopId);
      expect(walk.toId, joined.legs[cut + 1].from.stopId);
      expect(legs[cut + 2].tripId, joined.legs[cut + 1].tripId);
    });

    test('puts no walk in where one is already there', () {
      final before = viaIngolstadt.legs.indexOf(ice1009);
      expect(viaIngolstadt.legs[before + 1].isStreet, isTrue);

      final legs = plannerItineraryId(viaIngolstadt)!.legs;

      expect(legs, hasLength(viaIngolstadt.legs.length));
    });

    test('puts a walk at every change without one, older ones too', () {
      // Joined on to a journey that lost its own change walks when it was
      // joined: the planner has to be asked for all of them, or it reads
      // the older ones as staying seated and answers with other rides.
      final bare = joined.withLegs([
        for (final (i, leg) in joined.legs.indexed)
          if (!leg.isStreet || i == 0 || i == joined.legs.length - 1) leg,
      ]);
      final rides = bare.legs.where((leg) => leg.isRide).length;

      final legs = plannerItineraryId(bare)!.legs;

      expect(legs, hasLength(bare.legs.length + rides - 1));
      for (var i = 1; i < legs.length; i++) {
        final twoRides =
            legs[i - 1].tripId.isNotEmpty && legs[i].tripId.isNotEmpty;
        expect(twoRides, isFalse, reason: 'legs ${i - 1} and $i');
      }
    });

    test('puts no walk where the vehicle carries on as another trip', () {
      final rb15 = joined.legs[cut + 1];
      final interlined = Leg.fromJson({
        ...rb15.sourceJson!,
        'tripId': 'another trip',
        'interlineWithPreviousLeg': true,
      });
      final journey = joined.withLegs([
        ...joined.legs.sublist(0, cut + 2),
        interlined,
        ...joined.legs.sublist(cut + 2),
      ]);

      expect(
        plannerItineraryId(journey)!.legs,
        hasLength(journey.legs.length + 1),
      );
    });

    test('puts no walk after a locked ride that is the last leg', () {
      final last = Itinerary(
        duration: 0,
        startTime: joined.startTime,
        endTime: ice1009.endTime,
        transfers: 0,
        legs: joined.legs.sublist(0, cut + 1),
      );

      expect(plannerItineraryId(last)!.legs, hasLength(cut + 1));
    });
  });

  group('takePlanned', () {
    final joined = continueAfter(viaIngolstadt, ice1009, onward).first;
    final cut = joined.legs.indexWhere((leg) => leg.displayName == 'ICE 1009');
    // ICE 1009 gets in at 14:58, RB15 leaves at 15:11.
    final walkJson =
        viaIngolstadt.legs[viaIngolstadt.legs.indexOf(ice1009) + 1].sourceJson!;

    /// [joined] as the planner answers it: with a walk of [walk] put in
    /// after ICE 1009, and [id].
    Itinerary answer({
      Duration walk = const Duration(minutes: 5),
      String? id = 'planned',
    }) {
      final json = joined.sourceJson!;
      final legs = [...json['legs'] as List]
        ..insert(cut + 1, {...walkJson, 'duration': walk.inSeconds});
      return Itinerary.fromJson({
        ...json,
        'legs': legs,
        if (id != null) 'id': id,
      });
    }

    test('takes the planner\'s journey, with its id and change walk', () {
      final planned = answer();

      final taken = takePlanned(joined, planned).journey;

      expect(taken, same(planned));
      expect(taken!.id, 'planned');
      expect(taken.hasBareChange, isFalse);
    });

    test('takes nothing without an id', () {
      final taken = takePlanned(joined, answer(id: null));

      expect(taken, (journey: null, problem: NotPlanned.noId));
    });

    test('takes nothing that rides other trains', () {
      final other = continueAfter(viaIngolstadt, ice1009, onward).last;
      final planned = Itinerary.fromJson({
        ...other.sourceJson!,
        'id': 'planned',
      });

      final taken = takePlanned(joined, planned);

      expect(taken, (journey: null, problem: NotPlanned.otherRides));
    });

    test('takes nothing with a change its walk does not fit in', () {
      // The planner walks the rider across anyway, after RB15 has left.
      final taken = takePlanned(
        joined,
        answer(walk: const Duration(minutes: 14)),
      );

      expect(taken, (journey: null, problem: NotPlanned.changeDoesNotFit));
    });

    test('takes a change its walk just fits in', () {
      expect(
        takePlanned(joined, answer(walk: const Duration(minutes: 13))).journey,
        isNotNull,
      );
    });

    test('takes a ride the timetable renumbered as the same ride', () {
      final planned = answer();
      final json = planned.sourceJson!;
      final legs = [
        for (final leg in (json['legs'] as List).cast<Map<String, dynamic>>())
          leg['displayName'] == 'RB15 (84284)'
              ? {...leg, 'tripId': 'renumbered'}
              : leg,
      ];

      final taken = takePlanned(
        joined,
        Itinerary.fromJson({...json, 'legs': legs}),
      ).journey;

      expect(taken!.legs.map((leg) => leg.tripId), contains('renumbered'));
    });

    test('keeps a stopover, taking only the walks it lacks', () {
      // Somewhere in Berlin between S46 and ICE 1009: two walks in a row,
      // which the planner is asked for as one.
      final berlin = joined.legs.indexWhere((leg) => leg.displayName == 'S46');
      final stopover = joined.withLegs([
        ...joined.legs.sublist(0, berlin + 2),
        joined.legs[berlin + 1],
        ...joined.legs.sublist(berlin + 2),
      ]);
      expect(hasStopover(stopover), isTrue);

      final taken = takePlanned(stopover, answer()).journey!;

      expect(taken.id, isNull);
      expect(taken.hasBareChange, isFalse);
      expect(taken.legs, hasLength(stopover.legs.length + 1));
      expect(
        taken.legs.sublist(0, berlin + 3),
        stopover.legs.sublist(0, berlin + 3),
      );
      expect(taken.sourceJson, isNotNull);
    });
  });

  group('a trip joined on to in two legs, on the same train', () {
    // A journey to a stop before Ingolstadt on ICE 1009, then one on from
    // there on the same ICE: joined, the trip is in two legs, and the
    // planner answers it as one.
    final mid =
        ice1009.intermediateStops[ice1009.intermediateStops.length ~/ 2];
    final first = ice1009.sliceBetween(ice1009.from, mid);
    final second = ice1009.sliceBetween(mid, ice1009.to);
    final halves = viaIngolstadt.withLegs([
      for (final leg in viaIngolstadt.legs)
        if (leg == ice1009) ...[first, second] else leg,
    ]);
    final planned = Itinerary.fromJson({
      ...viaIngolstadt.sourceJson!,
      'id': 'planned',
    });

    test('is asked for with no walk between the two legs', () {
      expect(halves.hasBareChange, isFalse);
      expect(plannerItineraryId(halves)!.legs, hasLength(halves.legs.length));
    });

    test('is the same journey as the planner\'s one leg', () {
      expect(isSameJoinedJourney(halves, planned), isTrue);
      expect(takePlanned(halves, planned).journey, same(planned));
    });

    test('takes the walk at the change after it', () {
      // And lost the walk on to RB15 at Ingolstadt when it was joined.
      final after = halves.legs.indexOf(second) + 1;
      final bare = halves.withLegs([
        for (final (i, leg) in halves.legs.indexed)
          if (i != after) leg,
      ]);
      final cut = bare.legs.indexOf(second);
      expect(Leg.isBareChange(bare.legs[cut], bare.legs[cut + 1]), isTrue);

      final filled = withChangeWalksFrom(bare, planned)!;

      expect(filled.hasBareChange, isFalse);
      expect(filled.legs.sublist(0, cut + 1), bare.legs.sublist(0, cut + 1));
      expect(filled.legs[cut + 1].isStreet, isTrue);
    });
  });

  group('a shared vehicle to the first ride or from the last', () {
    // Kottbusser Tor → Alexanderplatz: a walk, a Dott scooter, a walk, the
    // U5 and a walk; and the planner's answers when asked for it again.
    Itinerary read(String name) => Itinerary.fromJson(
      jsonDecode(File('test/fixtures/transitous/$name.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    // As joined in the app: with no id.
    final json = read('plan_itinerary_rental').sourceJson!;
    final journey = Itinerary.fromJson({...json}..remove('id'));
    final u5 = journey.legs[3];
    final swapped = read('refresh_itinerary_rental_swapped');

    String? vehicle(Itinerary itinerary) =>
        itinerary.legs.map((leg) => leg.rental).nonNulls.single.systemName;

    test('is asked for as one leg in its mode, at the start', () {
      final legs = plannerItineraryId(journey)!.legs;

      expect(legs.map((leg) => leg.mode), ['RENTAL', 'SUBWAY', 'WALK']);
      final toRide = legs.first;
      expect(toRide.tripId, isEmpty);
      expect(toRide.fromLat, journey.legs.first.fromLat);
      expect(toRide.fromLon, journey.legs.first.fromLon);
      expect(toRide.toId, u5.from.stopId);
      expect(toRide.scheduledStart, journey.legs.first.startTime);
      expect(toRide.scheduledEnd, u5.startTime);
    });

    test('is asked for as one leg in its mode, at the end', () {
      final back = journey.withLegs([u5, ...journey.firstMileLegs]);

      final legs = plannerItineraryId(back)!.legs;

      expect(legs.map((leg) => leg.mode), ['SUBWAY', 'RENTAL']);
      expect(legs.last.toLat, journey.legs[2].toLat);
    });

    test('is asked for as park and ride, or as a pick-up at the end', () {
      Leg drive(Leg leg) =>
          Leg.fromJson({...leg.sourceJson!, 'mode': 'CAR', 'rental': null});
      final car = [drive(journey.legs[1]), journey.legs[2]];

      final there = plannerItineraryId(journey.withLegs([...car, u5]))!;
      final back = plannerItineraryId(journey.withLegs([u5, ...car]))!;

      expect(there.legs.map((leg) => leg.mode), ['CAR_PARKING', 'SUBWAY']);
      expect(back.legs.map((leg) => leg.mode), ['SUBWAY', 'CAR_DROPOFF']);
    });

    test('stays the one the rider picked, with the planner\'s id', () {
      // The planner looks for any vehicle, and found a bike instead.
      expect(vehicle(swapped), 'Call a Bike');

      final taken = takePlanned(journey, swapped).journey!;

      expect(taken.id, swapped.id);
      expect(vehicle(taken), 'Dott berlin');
      expect(taken.firstMileLegs, hasLength(3));
      for (final leg in taken.legs) {
        expect(leg.legGeometry?.points, isNotEmpty, reason: leg.mode);
      }
      // It leaves when the scooter's walk does, not the bike's.
      expect(taken.startTime, journey.startTime);
      expect(taken.plannedStartTime, journey.startTime);
      expect(taken.duration, journey.duration);
      final stored = Itinerary.fromJson(taken.sourceJson!);
      expect(stored.id, swapped.id);
      expect(vehicle(stored), 'Dott berlin');
    });

    test('stays, and the walk with it, when it is not found again', () {
      final none = read('refresh_itinerary_rental_none');
      expect(none.legs.where((leg) => leg.cancelled), hasLength(2));

      final taken = takePlanned(journey, none).journey!;

      expect(vehicle(taken), 'Dott berlin');
      expect(taken.legs.any((leg) => leg.cancelled), isFalse);
      expect(taken.legs, hasLength(journey.legs.length));
    });
  });

  group('withChangeWalksFrom', () {
    final joined = continueAfter(viaIngolstadt, ice1009, onward).first;
    final cut = joined.legs.indexWhere((leg) => leg.displayName == 'ICE 1009');

    test('puts the planner\'s walk in at a change with none', () {
      final walk = viaIngolstadt.legs[viaIngolstadt.legs.indexOf(ice1009) + 1];
      final planned = joined.withLegs([
        ...joined.legs.sublist(0, cut + 1),
        walk,
        ...joined.legs.sublist(cut + 1),
      ]);

      final filled = withChangeWalksFrom(joined, planned)!;

      expect(filled.legs, planned.legs);
      expect(
        Itinerary.fromJson(filled.sourceJson!).legs,
        hasLength(planned.legs.length),
      );
    });

    test('is null for other rides', () {
      final other = continueAfter(viaIngolstadt, ice1009, onward).last;

      expect(withChangeWalksFrom(joined, other), isNull);
    });
  });

  group('everyChangeFits', () {
    final noon = DateTime.utc(2026, 12, 22, 12);

    /// A ride in at [arrives] past noon, a walk of [walk], and a ride out at
    /// [leaves], planned and [late] by so many minutes.
    Itinerary change({
      required int arrives,
      required int walk,
      required int leaves,
      int arrivesLate = 0,
      int leavesLate = 0,
      bool walkCancelled = false,
    }) {
      String at(int minutes) =>
          noon.add(Duration(minutes: minutes)).toIso8601String();
      Map<String, dynamic> leg(
        String? trip,
        int start,
        int end, {
        int startsLate = 0,
        int endsLate = 0,
        bool cancelled = false,
      }) => {
        'mode': trip == null ? 'WALK' : 'SUBURBAN',
        'tripId': ?trip,
        'startTime': at(start + startsLate),
        'endTime': at(end + endsLate),
        'scheduledStartTime': at(start),
        'scheduledEndTime': at(end),
        'duration': (end - start) * 60,
        'cancelled': cancelled,
        'from': {'name': 'A', 'lat': 52.5, 'lon': 13.4},
        'to': {'name': 'B', 'lat': 52.5, 'lon': 13.4},
      };
      return Itinerary.fromJson({
        'duration': 0,
        'startTime': at(-20),
        'endTime': at(leaves + 20),
        'transfers': 1,
        'legs': [
          leg('s7', -20, arrives, endsLate: arrivesLate),
          leg(null, arrives, arrives + walk, cancelled: walkCancelled),
          leg('re1', leaves, leaves + 20, startsLate: leavesLate),
        ],
      });
    }

    test('takes a late train the walk would miss on time', () {
      // In at 14:54, a minute's walk, out planned 14:54 and running 14:57.
      expect(
        everyChangeFits(change(arrives: 0, walk: 1, leaves: 0, leavesLate: 3)),
        isTrue,
      );
    });

    test('takes the train just as it leaves, and not after', () {
      Itinerary late(int by) =>
          change(arrives: 0, walk: 3, leaves: 0, leavesLate: by);

      expect(everyChangeFits(late(3)), isTrue);
      expect(everyChangeFits(late(2)), isFalse);
    });

    test('takes a change a delay costs but the plan leaves time for', () {
      expect(
        everyChangeFits(
          change(arrives: 0, walk: 3, leaves: 5, arrivesLate: 10),
        ),
        isTrue,
      );
    });

    test('takes nothing that fits by neither', () {
      expect(everyChangeFits(change(arrives: 0, walk: 1, leaves: -4)), isFalse);
      expect(
        everyChangeFits(
          change(arrives: 0, walk: 5, leaves: 0, arrivesLate: 2, leavesLate: 4),
        ),
        isFalse,
      );
    });

    test('takes nothing the planner found no walk for', () {
      expect(
        everyChangeFits(
          change(arrives: 0, walk: 1, leaves: 10, walkCancelled: true),
        ),
        isFalse,
      );
    });

    test('holds for a journey as the planner searched it', () {
      for (final itinerary in results) {
        expect(everyChangeFits(itinerary), isTrue);
      }
    });

    test('ignores staying seated in one trip over two legs', () {
      final rb15 = onward.first.legs.first;
      final stops = rb15.intermediateStops;
      final halves = onward.first.withLegs([
        rb15.sliceBetween(rb15.from, stops.first),
        rb15.sliceBetween(stops.first, rb15.to),
        ...onward.first.legs.skip(1),
      ]);

      expect(everyChangeFits(halves), isTrue);
    });
  });

  group('RideLock', () {
    final lock = RideLock(viaIngolstadt, ice1009);

    test('has the rides up to it, or from it on when it is to be caught', () {
      final rides = viaIngolstadt.legs.where((leg) => leg.isRide).toList();
      final at = rides.indexOf(ice1009);

      expect(lock.rides, rides.sublist(0, at + 1));
      expect(lock.ridesFrom, rides.sublist(at));
    });
  });

  group('GraphStation.isAt', () {
    test('goes by the number, whatever the feed and the platform', () {
      const station = GraphStation(
        id: 'de-DELFI_de:08111:6115',
        name: 'Hauptbahnhof',
      );
      expect(
        station.isAt(
          const GraphStation(
            id: 'at-Rail_de:08111:6115:1:1',
            name: 'Stuttgart Hauptbahnhof',
          ),
        ),
        isTrue,
      );
      expect(
        station.isAt(
          const GraphStation(id: 'de-DELFI_de:08222:2417', name: 'Mannheim'),
        ),
        isFalse,
      );
    });

    test('goes by where it is when the numbers have nothing in common', () {
      const found = GraphStation(
        id: 'at-Rail_ch:23026:688:91:3',
        name: 'Zürich HB',
        lat: 47.3781,
        lon: 8.5375,
      );
      expect(
        found.isAt(
          const GraphStation(
            id: 'ch_Parentch:1:sloid:3000',
            name: 'Zürich HB',
            lat: 47.3786,
            lon: 8.5364,
          ),
        ),
        isTrue,
      );
      // Another station, even by the same name.
      expect(
        found.isAt(
          const GraphStation(
            id: 'x_1',
            name: 'Zürich HB',
            lat: 47.39,
            lon: 8.5364,
          ),
        ),
        isFalse,
      );
    });

    test('goes by the name where one of them is nowhere', () {
      const zurich = GraphStation(id: 'a_1', name: 'Zürich HB');
      expect(
        zurich.isAt(
          const GraphStation(id: 'b_2', name: 'Zürich HB', lat: 47, lon: 8),
        ),
        isTrue,
      );
      expect(zurich.isAt(const GraphStation(id: 'b_3', name: 'Bern')), isFalse);
    });
  });

  group('GraphScale', () {
    final graph = JourneyGraph.build(results);

    test('is linear where every ride and street leg has room for its text', () {
      // Zoomed in far enough for the shortest walk to the first ride or from
      // the last to hold its station name, its node and its time.
      final scale = GraphScale(graph, 30);

      expect(scale.stretchedSpans, isEmpty);
      final minutes = graph.end.difference(graph.start).inMinutes;
      expect(scale.height, closeTo(minutes * 30, 1));
    });

    test('makes room on a short street leg for its text', () {
      final scale = GraphScale(graph, 10);

      for (final end in graph.arrivals.where((end) => end.hasStreetLeg)) {
        final height = scale.yOf(end.time) - scale.yOf(end.ride.leg.endTime);
        expect(height, greaterThanOrEqualTo(48 - 1e-9));
      }
    });

    test('stretches short stretches when zoomed out', () {
      final scale = GraphScale(graph, 0.3);

      expect(scale.stretchedSpans, isNotEmpty);
      for (final ride in graph.rides) {
        final height =
            scale.yOf(ride.leg.endTime) - scale.yOf(ride.leg.startTime);
        expect(height, greaterThanOrEqualTo(20 - 1e-9));
      }
    });

    test('makes room for a badge under a ride', () {
      final ride = graph.rides.firstWhere(
        (ride) => ride.leg.displayName == 'S46',
      );
      final badges = RideBadges(keys: {ride.key}, rideHeight: 28, overhang: 9);
      final scale = GraphScale(graph, 0.3, badges: badges);
      final height =
          scale.yOf(ride.leg.endTime) - scale.yOf(ride.leg.startTime);

      expect(height, greaterThanOrEqualTo(28 - 1e-9));
    });

    test('makes a ride as tall as its name needs', () {
      final ride = graph.rides.firstWhere(
        (ride) => ride.leg.displayName == 'S46',
      );
      final scale = GraphScale(
        graph,
        0.3,
        badges: RideBadges(heights: {ride.key: 48}),
      );
      final height =
          scale.yOf(ride.leg.endTime) - scale.yOf(ride.leg.startTime);

      expect(height, greaterThanOrEqualTo(48 - 1e-9));
    });

    test('makes room for a badge under a long name', () {
      final ride = graph.rides.firstWhere(
        (ride) => ride.leg.displayName == 'S46',
      );
      final scale = GraphScale(
        graph,
        0.3,
        badges: RideBadges(
          keys: {ride.key},
          rideHeight: 28,
          overhang: 9,
          heights: {ride.key: 48},
        ),
      );
      final height =
          scale.yOf(ride.leg.endTime) - scale.yOf(ride.leg.startTime);

      // The badge needs 8 more than the shortest bar's 20.
      expect(height, greaterThanOrEqualTo(48 + 8 - 1e-9));
    });

    test('takes a change that cannot be made, boarding before arriving', () {
      // ICE 1009 into Ingolstadt 25 minutes late: the next train leaves
      // before it gets in.
      final json =
          jsonDecode(jsonEncode(viaIngolstadt.sourceJson))
              as Map<String, dynamic>;
      final ice = (json['legs'] as List).firstWhere(
        (leg) => leg['displayName'] == 'ICE 1009',
      );
      ice['endTime'] = DateTime.parse(
        ice['endTime'] as String,
      ).add(const Duration(minutes: 25)).toUtc().toIso8601String();
      final late = JourneyGraph.build([Itinerary.fromJson(json)]);

      expect(() => GraphScale(late, 0.3), returnsNormally);
      expect(GraphScale(late, 0.3).height, greaterThan(0));
    });

    test('fits the first arrival into the height it is given', () {
      final zoom = graph.fitPxPerMinute(graph.firstArrival, 600);
      final scale = GraphScale(graph, zoom);

      expect(scale.yOf(graph.firstArrival), lessThanOrEqualTo(600));
      expect(scale.yOf(graph.firstArrival), greaterThan(590));
    });

    test('fits what lies between two moments as well', () {
      final from = graph.itineraries.last.startTime;
      final zoom = graph.fitPxPerMinute(graph.end, 600, from: from);
      final scale = GraphScale(graph, zoom);

      expect(
        scale.yOf(graph.end) - scale.yOf(from),
        inInclusiveRange(590, 600),
      );
    });

    group('with a line', () {
      final first = graph.arrivals.reduce(
        (a, b) => a.time.isBefore(b.time) ? a : b,
      );
      GraphLine lineAt(DateTime time) => GraphLine(time, roomBelow: (_) => 70);

      test('makes the room asked for above it', () {
        final at = first.time.add(const Duration(minutes: 1));
        final scale = GraphScale(graph, 0.3, line: lineAt(at));
        expect(
          scale.yOf(at) - scale.yOf(first.time),
          greaterThanOrEqualTo(70 - 1e-9),
        );
      });

      test('makes none for what gets in with it or after', () {
        final plain = GraphScale(graph, 0.3);
        // On the rider's clock, where the results are in UTC.
        final scale = GraphScale(
          graph,
          0.3,
          line: lineAt(first.time.toLocal()),
        );
        expect(scale.height, plain.height);
        expect(scale.yOf(first.time.toLocal()), plain.yOf(first.time));
      });

      test('needs none where it is off the graph', () {
        final plain = GraphScale(graph, 0.3);
        for (final at in [
          graph.start.subtract(const Duration(hours: 1)),
          graph.end.add(const Duration(hours: 1)),
        ]) {
          expect(GraphScale(graph, 0.3, line: lineAt(at)).height, plain.height);
        }
      });
    });
  });

  group('packColumns', () {
    final graph = JourneyGraph.build(results);
    GraphRide ride(String name, int column) => graph.rides.firstWhere(
      (ride) =>
          ride.leg.displayName == name && ride.itineraries.contains(column),
    );
    GraphBox box(
      GraphRide ride,
      double top,
      double bottom, {
      double half = 15,
    }) => GraphBox(ride, left: half, right: half, top: top, bottom: bottom);
    const gaps = [0.0, 40.0, 40.0];

    test('puts columns with nothing side by side as close as allowed', () {
      final xs = packColumns(
        3,
        [box(ride('S46', 0), 0, 50), box(ride('S46', 1), 60, 90)],
        minGaps: gaps,
        margin: 8,
      );

      expect(xs, [0, 40, 80]);
    });

    test('keeps what is side by side at the same time apart', () {
      final xs = packColumns(
        3,
        [
          box(ride('S46', 0), 0, 50),
          // A wide name beside it in the next column.
          box(ride('RE2', 1), 20, 35, half: 40),
        ],
        minGaps: gaps,
        margin: 8,
      );

      expect(xs[1], 15 + 40 + 8);
      expect(xs[2], xs[1] + 40);
    });

    test('moves a shared ride with the last column that takes it', () {
      final ice1507 = ride('ICE 1507', 0);
      final xs = packColumns(
        3,
        [box(ice1507, 0, 200), box(ride('ICE 1009', 2), 100, 300, half: 50)],
        minGaps: gaps,
        margin: 8,
      );

      final centre = (xs[0] + xs[1]) / 2;
      expect(xs[2] - centre, 15 + 50 + 8);
    });

    test('keeps apart two rides ending in the same column', () {
      // The coach all four take, and a train only the last two take into
      // the stop it leaves from: its name there is beside the coach's.
      final split = JourneyGraph.build(_load('plan_split_ride'));
      final coach = split.rides.firstWhere((ride) => ride.leg.mode == 'COACH');
      final train = split.rides.firstWhere(
        (ride) => ride.itineraries.length == 2 && ride.firstColumn == 2,
      );
      final xs = packColumns(
        4,
        [box(coach, 100, 300), box(train, 50, 110, half: 60)],
        minGaps: const [0, 40, 40, 40],
        margin: 8,
      );

      double centre(GraphSpan ride) =>
          (xs[ride.firstColumn] + xs[ride.lastColumn]) / 2;
      expect(centre(train) - centre(coach), 15 + 60 + 8);
    });

    test('keeps every pair of bars clear in the real results', () {
      final scale = GraphScale(graph, 1);
      final bars = [
        for (final ride in graph.rides)
          box(ride, scale.yOf(ride.leg.startTime), scale.yOf(ride.leg.endTime)),
      ];
      final xs = packColumns(
        graph.columnCount,
        bars,
        minGaps: List.filled(graph.columnCount, 0),
        margin: 8,
      );

      double centre(GraphSpan ride) =>
          (xs[ride.firstColumn] + xs[ride.lastColumn]) / 2;
      for (final a in bars) {
        for (final b in bars) {
          if (a.span.slot >= b.span.slot || !a.overlapsInTime(b)) continue;
          expect(centre(b.span) - centre(a.span), greaterThanOrEqualTo(38));
        }
      }
    });
  });
}
