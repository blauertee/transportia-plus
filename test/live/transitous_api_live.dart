// Drives every endpoint against the real api.transitous.org.
//
// Deliberately not named `*_test.dart`, so `flutter test` skips it: it needs
// the network and asserts on live timetable data. Run it explicitly after
// touching the API layer, or when the server is upgraded:
//
//     flutter test test/live/transitous_api_live.dart
@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/planner_place.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/time_selection.dart';
import 'package:transportia/services/journey_graph_service.dart';
import 'package:transportia/services/routing_service.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/api/endpoints/geocode_endpoint.dart';
import 'package:transportia/api/endpoints/map_endpoint.dart';
import 'package:transportia/api/endpoints/misc_endpoints.dart';
import 'package:transportia/api/endpoints/plan_endpoint.dart';
import 'package:transportia/api/endpoints/reach_endpoint.dart';
import 'package:transportia/api/endpoints/stoptimes_endpoint.dart';
import 'package:transportia/api/endpoints/trip_endpoint.dart';
import 'package:transportia/api/nominatim_client.dart';
import 'package:transportia/api/params/plan_params.dart';
import 'package:transportia/api/transitous_api_exception.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/place_details.dart';
import 'package:transportia/models/transitous/itinerary_id.dart';
import 'package:transportia/services/itinerary_refresh_service.dart';
import 'package:transportia/services/trip_details_service.dart';
import 'package:transportia/services/trip_repair_service.dart';
import 'package:transportia/services/trip_stitch_service.dart';
import 'package:transportia/utils/plan_parts.dart';
import 'package:transportia/utils/trip_match.dart';
import 'package:transportia/utils/trip_ways.dart';

const alexanderplatz = 'de-DELFI_de:11000:900100003';

void main() {
  test('plan with the full option set', () async {
    final response = await PlanEndpoint.plan(
      PlanParams(
        fromPlace: '52.520000,13.405000',
        toPlace: '53.551100,9.993700',
        time: DateTime.now().toUtc().add(const Duration(hours: 2)),
        numItineraries: 2,
        maxTransfers: 4,
        additionalTransferTime: const Duration(minutes: 5),
        pedestrianSpeed: 1.2,
        cyclingSpeed: 4.2,
        elevationCosts: ElevationCosts.low,
        useRoutedTransfers: true,
        requireBikeTransport: false,
        noCompulsoryReservation: true,
        preTransitModes: const [TransitMode.walk],
        maxPreTransitTime: const Duration(minutes: 15),
        postTransitModes: const [TransitMode.walk],
        maxPostTransitTime: const Duration(minutes: 15),
        directModes: const [TransitMode.walk],
        maxDirectTime: const Duration(minutes: 30),
        transitModes: const [TransitMode.transit],
        withFares: true,
        detailedLegs: true,
        numLegAlternatives: 1,
        realtimeMode: RealtimeMode.realtime,
      ),
    );
    expect(response.itineraries, isNotEmpty);
    // ignore: avoid_print
    print('plan: ${response.itineraries.length} itineraries');
  });

  test('plan with a via stop', () async {
    final response = await PlanEndpoint.plan(
      PlanParams(
        fromPlace: '52.520000,13.405000',
        toPlace: '53.551100,9.993700',
        via: const [
          ViaStop(
            stopId: 'de-DELFI_de:11000:900003201',
            minimumStay: Duration(minutes: 5),
          ),
        ],
        numItineraries: 1,
        time: DateTime.now().toUtc().add(const Duration(hours: 2)),
      ),
    );
    expect(response.itineraries, isNotEmpty);
  });

  test('trip and refresh-itinerary in both forms', () async {
    final plan = await PlanEndpoint.plan(
      PlanParams(
        fromPlace: '52.520000,13.405000',
        toPlace: '53.551100,9.993700',
        numItineraries: 1,
        time: DateTime.now().toUtc().add(const Duration(hours: 2)),
      ),
    );
    final itinerary = plan.itineraries.first;

    final tripId = itinerary.legs
        .map((l) => l.tripId)
        .firstWhere((id) => id != null && id.isNotEmpty)!;
    final trip = await TripEndpoint.trip(tripId: tripId);
    expect(trip.legs, isNotEmpty);

    // GET form, opaque id.
    final refreshed = await TripEndpoint.refreshItinerary(
      itineraryId: itinerary.id!,
    );
    expect(refreshed.legs, isNotEmpty);
    // ignore: avoid_print
    print('refresh GET: ${refreshed.legs.length} legs');

    // POST form, structured id derived from the legs.
    final byId = await TripEndpoint.refreshItineraryById(
      id: ItineraryId.fromItinerary(itinerary),
    );
    expect(byId.legs, isNotEmpty);
    // ignore: avoid_print
    print('refresh POST: ${byId.legs.length} legs');
  });

  test('a ride renumbered since is found again', () async {
    final plan = await PlanEndpoint.plan(
      PlanParams(
        fromPlace: '52.520000,13.405000',
        toPlace: '53.551100,9.993700',
        numItineraries: 1,
        time: DateTime.now().toUtc().add(const Duration(hours: 2)),
      ),
    );
    final itinerary = plan.itineraries.first;
    // What a timetable release leaves a journey planned before it with:
    // the same rides under trip ids the server no longer knows, and no
    // opaque id that still names the current ones.
    final json =
        jsonDecode(jsonEncode(itinerary.sourceJson)) as Map<String, dynamic>
          ..remove('id');
    for (final leg in json['legs'] as List) {
      final tripId = (leg as Map)['tripId'];
      if (tripId is String && tripId.isNotEmpty) leg['tripId'] = '$tripId-old';
    }
    final stale = Itinerary.fromJson(json);
    final ride = stale.legs.firstWhere((leg) => leg.isRide);
    final current = {
      for (final (i, leg) in stale.legs.indexed)
        if (leg.isRide) leg.tripId!: itinerary.legs[i].tripId!,
    };

    await expectLater(
      TripEndpoint.trip(tripId: ride.tripId!),
      throwsA(predicate<Object>(TripRepairService.isTripGone)),
    );

    final trip = await TripDetailsService.fetchTripDetails(
      tripId: ride.tripId!,
      ride: ride,
    );
    expect(trip.legs.where((l) => l.isRide).first.tripId, current[ride.tripId]);

    final whole = await ItineraryRefreshService.refresh(
      stale,
      fetchItinerary: (i) =>
          TripEndpoint.refreshItineraryById(id: ItineraryId.fromItinerary(i)),
    );
    expect(whole.renumbered, current);

    final perTrip = await ItineraryRefreshService.refresh(
      stale,
      fetchTripDetails: TripEndpoint.trip,
      findAgain: TripRepairService.findAgain,
    );
    expect(perTrip.renumbered, current);
    // ignore: avoid_print
    print('found again: ${current.length} ride(s), ${whole.freshness.name}');
  });

  group('stitched journeys', () {
    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
    });

    /// Alexanderplatz → Potsdam Hauptbahnhof tomorrow morning, with at
    /// least one change.
    Future<(JourneyQuery, Itinerary)> withAChange() async {
      final now = DateTime.now();
      final query = JourneyQuery(
        from: const PlannerPlace.stop(alexanderplatz, 52.5219, 13.4132),
        to: const PlannerPlace.at(52.3915, 13.0670),
        time: TimeSelection(
          dateTime: DateTime(now.year, now.month, now.day + 1, 9),
          isArriveBy: false,
        ),
      );
      final plan = await RoutingService.findRoutesPaginated(
        from: query.from,
        to: query.to,
        timeSelection: query.time,
        options: RoutingOptions.defaults,
      );
      return (
        query,
        plan.itineraries.firstWhere(
          (it) => it.legs.where((leg) => leg.isRide).length >= 2,
        ),
      );
    }

    /// Each change of [journey] has its walk, with a path to draw.
    void expectWalkedChanges(Itinerary journey) {
      expect(journey.hasBareChange, isFalse);
      expect(everyChangeFits(journey), isTrue);
      for (final leg in journey.rideLegs.where((leg) => leg.isStreet)) {
        expect(leg.legGeometry?.points, isNotEmpty);
      }
    }

    test('come back from the planner whole, every change walked', () async {
      final (query, base) = await withAChange();
      final first = base.legs.firstWhere((leg) => leg.isRide);

      final page = await JourneyGraphService.search(
        JourneyGraphSearch(query: query, lock: RideLock(base, first)),
      );

      expect(page.itineraries, isNotEmpty);
      for (final journey in page.itineraries) {
        expect(journey.id, isNotEmpty);
        expectWalkedChanges(journey);
      }
      // ignore: avoid_print
      print(
        'stitched: ${page.itineraries.length} planned whole, '
        '${page.unchecked} not',
      );
    });

    test('put back the walks a journey joined before lost', () async {
      final (query, base) = await withAChange();
      // As a journey joined while the planner was out of reach was stored:
      // its rides back to back.
      final bare = base.withLegs([
        ...base.firstMileLegs,
        ...base.rideLegs.where((leg) => leg.isRide),
        ...base.lastMileLegs,
      ]);
      expect(bare.hasBareChange, isTrue);
      final first = bare.legs.firstWhere((leg) => leg.isRide);

      final page = await JourneyGraphService.search(
        JourneyGraphSearch(query: query, lock: RideLock(bare, first)),
      );

      expect(page.itineraries, isNotEmpty);
      page.itineraries.forEach(expectWalkedChanges);
    });

    test('joined on to the train already ridden is one ride', () async {
      final (_, base) = await withAChange();
      // The ride with the most stops, split at one: a journey to there,
      // and one on from there on the same train.
      final ride = base.legs
          .where((leg) => leg.isRide && leg.intermediateStops.isNotEmpty)
          .reduce(
            (a, b) =>
                b.intermediateStops.length > a.intermediateStops.length ? b : a,
          );
      final mid = ride.intermediateStops[ride.intermediateStops.length ~/ 2];
      final halves = base.withLegs([
        for (final leg in base.legs)
          if (leg == ride) ...[
            ride.sliceBetween(ride.from, mid),
            ride.sliceBetween(mid, ride.to),
          ] else
            leg,
      ]);
      final fetch = await JourneyGraphService.joinedFetcher(
        RoutingOptions.defaults,
      );
      final asked = Itinerary.fromJson({...halves.sourceJson!}..remove('id'));

      final answer = await fetch(plannerItineraryId(asked)!, asked);
      final planned = await JourneyGraphService.planWhole(asked, fetch: fetch);

      // MOTIS answers the two legs as one...
      expect(
        answer.legs.where((leg) => leg.tripId == ride.tripId),
        hasLength(1),
      );
      // ...which is the journey joined.
      expect(planned.journey?.id, isNotEmpty);
    });

    test('a saved plan and a journey off at its change are one', () async {
      final (query, base) = await withAChange();
      final first = base.legs.firstWhere((leg) => leg.isRide);
      // On from where the first ride gets off, as a search of its own.
      final on = await RoutingService.findRoutesPaginated(
        from: PlannerPlace.of(first.toStopId, first.to.lat, first.to.lon),
        to: query.to,
        timeSelection: TimeSelection(
          dateTime: first.endTime.add(const Duration(minutes: 5)),
          isArriveBy: false,
        ),
        options: RoutingOptions.defaults,
      );
      final plan = SavedTrip.fromItinerary(itinerary: base);
      final (candidate, stitch) = [
        for (final journey in on.itineraries)
          if (SavedTrip.fromItinerary(itinerary: journey) case final trip)
            if (stitchWith(trip, plan) case final stitch?) (trip, stitch),
      ].firstWhere((found) => found.$2.fit == PlanFit.branchesOff);

      final (:trip, :problem) = await TripStitchService.join(candidate, stitch);

      // What is stored as another plan, or in the place of the trip.
      expect(problem, isNull);
      expect(trip!.itinerary.id, isNotEmpty);
      expectWalkedChanges(trip.itinerary);
      // Its share link opens: another app asks for it by this id.
      final reopened = await TripEndpoint.refreshItinerary(
        itineraryId: trip.itinerary.id!,
      );
      expect(reopened.legs, hasLength(trip.itinerary.legs.length));
    });

    test(
      'plans taken further, at either end, are read back by their ids',
      () async {
        const berlin = PlannerPlace.stop(
          'de-DELFI_de:11000:900003201',
          52.5251,
          13.3694,
        );
        const leipzig = PlannerPlace.stop(
          'de-DELFI_de:14713:8010205',
          51.3455,
          12.3812,
        );
        const erfurt = PlannerPlace.stop(
          'de-DELFI_de:16051:8010101',
          50.9725,
          11.0380,
        );
        List<String?> rides(Itinerary journey) => [
          for (final leg in journey.legs)
            if (leg.isRide) leg.tripId,
        ];
        final now = DateTime.now();
        Future<List<SavedTrip>> search(
          PlannerPlace from,
          PlannerPlace to,
          DateTime at,
        ) async => [
          for (final journey in (await RoutingService.findRoutesPaginated(
            from: from,
            to: to,
            timeSelection: TimeSelection(dateTime: at, isArriveBy: false),
            options: RoutingOptions.defaults,
          )).itineraries)
            SavedTrip.fromItinerary(itinerary: journey),
        ];
        final plans = await search(
          berlin,
          leipzig,
          DateTime(now.year, now.month, now.day + 1, 9),
        );
        final a = plans.first;
        // By another train than the one A comes in on.
        final on =
            (await search(
              leipzig,
              erfurt,
              a.arrivalTime.add(const Duration(minutes: 5)),
            )).firstWhere(
              (journey) => rides(
                journey.itinerary,
              ).toSet().intersection(rides(a.itinerary).toSet()).isEmpty,
            );
        // Gets in too late for that one, and finds its own way on.
        final b = plans.firstWhere(
          (p) => p.arrivalTime.isAfter(on.departureTime),
        );

        final extended = {
          'joined': await TripStitchService.extend(a, on, TripEnd.destination),
          'own way': await TripStitchService.extend(b, on, TripEnd.destination),
          'from earlier': await TripStitchService.extend(on, a, TripEnd.start),
        };

        for (final MapEntry(key: how, value: trip) in extended.entries) {
          expect(trip, isNotNull, reason: how);
          expect(trip!.id, SavedTrip.idOf(trip.itinerary), reason: how);
          expectWalkedChanges(trip.itinerary);
          final reopened = await TripEndpoint.refreshItinerary(
            itineraryId: trip.itinerary.id!,
          );
          expect(rides(reopened), rides(trip.itinerary), reason: how);
          // ignore: avoid_print
          print('$how: ${reopened.legs.length} legs, read back');
        }
        expect(extended['joined']!.covers(a.id), isTrue);
        expect(extended['own way']!.covers(b.id), isTrue);
        expect(extended['from earlier']!.covers(on.id), isTrue);
      },
    );

    /// Plans as a rider would save them around one long-distance train: ways to
    /// it, and ways on from it.
    Future<List<SavedTrip>> plansAtOneTrain(
      PlannerPlace from,
      PlannerPlace to,
    ) async {
      final now = DateTime.now();
      final query = JourneyQuery(
        from: from,
        to: to,
        time: TimeSelection(
          dateTime: DateTime(now.year, now.month, now.day + 1, 9),
          isArriveBy: false,
        ),
        options: RoutingOptions.defaults,
      );
      final found = await JourneyGraphService.search(
        JourneyGraphSearch(query: query),
      );
      Duration length(Leg ride) => ride.endTime.difference(ride.startTime);
      final (base, train) = [
        for (final journey in found.itineraries)
          if (journey.legs.where((leg) => leg.isRide).toList() case final rides
              when rides.length >= 3)
            (
              journey,
              rides
                  .sublist(1, rides.length - 1)
                  .reduce((a, b) => length(b) > length(a) ? b : a),
            ),
      ].first;
      final lock = RideLock(base, train);
      final there = await JourneyGraphService.search(
        JourneyGraphSearch(query: query, catchRide: lock),
      );
      final on = await JourneyGraphService.search(
        JourneyGraphSearch(query: query, lock: lock),
      );
      return {
        for (final journey in [
          base,
          ...there.itineraries.take(3),
          ...on.itineraries.take(3),
        ])
          if (SavedTrip.fromItinerary(itinerary: journey) case final trip)
            trip.id: trip,
      }.values.toList();
    }

    String said(Itinerary journey) => journey.legs
        .where((leg) => leg.isRide)
        .map((leg) => leg.displayName)
        .join(' + ');

    for (final (name, from, to) in [
      (
        'Alexanderplatz to Augustusplatz, Leipzig',
        const PlannerPlace.at(52.5219, 13.4132),
        const PlannerPlace.at(51.3397, 12.3810),
      ),
      (
        'Hamburg Rathaus to Theaterplatz, Dresden',
        const PlannerPlace.at(53.5503, 9.9927),
        const PlannerPlace.at(51.0540, 13.7352),
      ),
      (
        'Marienplatz, München to Kölner Dom',
        const PlannerPlace.at(48.1374, 11.5755),
        const PlannerPlace.at(50.9413, 6.9583),
      ),
    ]) {
      test('ways its plans make at a shared train: $name', () async {
        final plans = await plansAtOneTrain(from, to);
        final trip = TripWays(plans);
        final unsaved = [
          for (final way in trip.all)
            if (!way.isSaved) way,
        ];
        // ignore: avoid_print
        print('$name: ${plans.length} plans, ${unsaved.length} more ways');
        expect(unsaved, isNotEmpty);
        for (final way in unsaved.take(8)) {
          final (:journey, :problem) = await JourneyGraphService.wayToKeep(way);
          // ignore: avoid_print
          print('  ${said(way.itinerary)}: ${problem?.name ?? 'accepted'}');
          expect(problem, isNull, reason: said(way.itinerary));
          expect(isSameJoinedJourney(way.itinerary, journey!), isTrue);
          expectWalkedChanges(journey);
          // Its share link opens in another app.
          final reopened = await TripEndpoint.refreshItinerary(
            itineraryId: journey.id!,
          );
          expect(said(reopened), said(journey));
        }
      });

      test('one part taken out of a plan: $name', () async {
        final plans = [
          for (final (i, plan) in (await plansAtOneTrain(from, to)).indexed)
            plan.asPlan(group: 'trip', letter: String.fromCharCode(65 + i)),
        ];
        // Two of them at a time, as a third may have the same way there or on.
        final removals = [
          for (final plan in plans)
            for (final other in plans)
              if (other.id != plan.id) PlanRemoval.of([other, plan], plan),
        ].where((removal) => removal.asks).toList();
        // ignore: avoid_print
        print('$name: ${plans.length} plans, ${removals.length} questions');
        expect(removals, isNotEmpty);
        for (final removal in removals.take(4)) {
          for (final part in removal.parts.where((part) => part.canGo)) {
            final (:journey, :problem) = await JourneyGraphService.wayToKeep(
              part.left!,
            );
            // ignore: avoid_print
            print(
              '  ${said(removal.plan.itinerary)} without '
              '${part.way.rides.map((ride) => ride.displayName).join(' + ')}: '
              '${problem?.name ?? said(journey!)}',
            );
            expect(problem, isNull);
            final kept = planWithout(part, removal.plan, journey!).itinerary;
            expect(kept.id, isNotEmpty);
            expectWalkedChanges(kept);
            expect(everyChangeFits(kept), isTrue);
            final reopened = await TripEndpoint.refreshItinerary(
              itineraryId: kept.id!,
            );
            expect(said(reopened), said(kept));
          }
        }
      });
    }

    test('a stored change with no walk is repaired, not changed', () async {
      final (_, base) = await withAChange();
      // Stored with one change's walk lost, planned and refreshed with the
      // same settings.
      final walk = base.rideLegs.firstWhere((leg) => leg.isStreet);
      final json =
          jsonDecode(jsonEncode(base.sourceJson)) as Map<String, dynamic>
            ..remove('id');
      final stored = Itinerary.fromJson(json);
      final bare = stored.withLegs([
        for (final (i, leg) in stored.legs.indexed)
          if (i != base.legs.indexOf(walk)) leg,
      ]);
      expect(bare.hasBareChange, isTrue);

      final result = await ItineraryRefreshService.refresh(
        bare,
        options: RoutingOptions.defaults,
      );

      expect(result.freshness, ItineraryFreshness.live);
      expect(result.itinerary.hasBareChange, isFalse);
      expect(result.itinerary.id, isNotEmpty);
      for (final leg in result.itinerary.rideLegs.where((l) => l.isStreet)) {
        expect(leg.cancelled, isFalse);
        expect(leg.legGeometry?.points, isNotEmpty);
      }
    });

    test('are not taken with a change made after the train has left', () async {
      final (_, base) = await withAChange();
      final arriving = base.legs.firstWhere((leg) => leg.isRide);
      final end = base.legs.indexOf(arriving);
      // A train that left the change station before [arriving] gets in.
      final gone =
          (await StopTimesEndpoint.stopTimes(
            stopId: arriving.to.stopId,
            time: arriving.endTime.subtract(const Duration(minutes: 30)),
            n: 20,
          )).stopTimes.firstWhere(
            (st) =>
                st.tripId != arriving.tripId &&
                (st.place.departure?.isBefore(arriving.endTime) ?? false),
          );
      final trip = (await TripEndpoint.trip(
        tripId: gone.tripId,
        detailedLegs: false,
      )).legs.firstWhere((leg) => leg.isRide);
      final stops = [trip.from, ...trip.intermediateStops, trip.to];
      final at = stops.indexWhere((stop) => stop.stopId == gone.place.stopId);
      final joined = base.withLegs([
        ...base.legs.sublist(0, end + 1),
        trip.sliceBetween(stops[at], stops[at + 1]),
      ]);
      final fetch = await JourneyGraphService.joinedFetcher(
        RoutingOptions.defaults,
      );

      final planned = await fetch(plannerItineraryId(joined)!, joined);

      // MOTIS plans it, walk and all, after the train has gone...
      expect(planned.id, isNotEmpty);
      expect(isSameJoinedJourney(joined, planned), isTrue);
      // ...so the app turns it down itself.
      expect(takePlanned(joined, planned).problem, NotPlanned.changeDoesNotFit);
    });

    // Brandenburger Tor and Potsdam Hauptbahnhof.
    const gate = PlannerPlace.at(52.5163, 13.3777);
    const potsdam = PlannerPlace.at(52.3915, 13.0670);
    const reach = Duration(minutes: 20);

    /// Journeys from [from] to [to], leaving [after] now.
    Future<List<Itinerary>> soon(
      PlannerPlace from,
      PlannerPlace to,
      RoutingOptions options, {
      Duration after = const Duration(minutes: 30),
    }) async => (await RoutingService.findRoutesPaginated(
      from: from,
      to: to,
      timeSelection: TimeSelection(
        dateTime: DateTime.now().add(after),
        isArriveBy: false,
      ),
      options: options,
    )).itineraries;

    for (final (name, from, to, options, mode) in [
      (
        'a shared vehicle to the first ride',
        gate,
        potsdam,
        const RoutingOptions(
          firstMileModes: [TransitMode.rental],
          maxFirstMileTime: reach,
          lastMileSameAsFirst: false,
        ),
        'RENTAL',
      ),
      (
        'a shared vehicle from the last ride',
        potsdam,
        gate,
        const RoutingOptions(
          lastMileModes: [TransitMode.rental],
          maxLastMileTime: reach,
          lastMileSameAsFirst: false,
        ),
        'RENTAL',
      ),
      (
        'park and ride',
        gate,
        potsdam,
        const RoutingOptions(
          firstMileModes: [TransitMode.carParking],
          maxFirstMileTime: reach,
          lastMileSameAsFirst: false,
        ),
        'CAR',
      ),
    ]) {
      test('with $name are planned whole and keep it', () async {
        final found = (await soon(from, to, options)).firstWhere(
          (it) =>
              it.hasTransit &&
              [
                it.firstMileLegs,
                it.lastMileLegs,
              ].any((end) => end.length > 1 && end.any((l) => l.mode == mode)),
        );
        // As joined in the app: the same legs, with no id.
        final joined = Itinerary.fromJson({...found.sourceJson!}..remove('id'));
        final fetch = await JourneyGraphService.joinedFetcher(options);

        // Leg by leg, MOTIS refuses it.
        await expectLater(
          fetch(ItineraryId.fromItinerary(joined), joined),
          throwsA(isA<TransitousApiException>()),
        );
        final whole = await JourneyGraphService.planWhole(joined, fetch: fetch);

        expect(whole.problem, isNull);
        final journey = whole.journey!;
        expect(journey.legs.map((l) => l.mode), joined.legs.map((l) => l.mode));
        expect(
          journey.legs.map((l) => l.rental?.systemName),
          joined.legs.map((l) => l.rental?.systemName),
        );
        for (final leg in journey.legs) {
          expect(leg.cancelled, isFalse);
          expect(leg.legGeometry?.points, isNotEmpty);
        }
        // The id opens as a journey on the same rides, as a link would.
        final opened = await TripEndpoint.refreshItinerary(
          itineraryId: journey.id!,
        );
        expect(isSameJoinedJourney(journey, opened), isTrue);
        // ignore: avoid_print
        print('$name: ${journey.legs.map((l) => l.mode).join(', ')}');
      });
    }

    test('are left out only for changes that fit by no times', () async {
      var asked = 0, late = 0, left = 0;
      final fetch = await JourneyGraphService.joinedFetcher(
        RoutingOptions.defaults,
      );
      // Worked out here again, not by the code under test.
      bool fits(Itinerary journey, {required bool live}) {
        Leg? off;
        var walked = Duration.zero;
        for (final leg in journey.legs) {
          if (leg.isStreet) {
            walked += Duration(seconds: leg.duration);
            continue;
          }
          if (off != null) {
            final arrives = live ? off.endTime : off.scheduledEndTime!;
            final leaves = live ? leg.startTime : leg.scheduledStartTime!;
            if (arrives.add(walked).isAfter(leaves)) return false;
          }
          off = leg;
          walked = Duration.zero;
        }
        return true;
      }

      // Flughafen BER and Hauptbahnhof, over the busiest stations between.
      const airport = PlannerPlace.at(52.3647, 13.5098);
      const central = PlannerPlace.at(52.5251, 13.3694);
      for (final (from, to) in [
        (gate, potsdam),
        (potsdam, gate),
        (potsdam, airport),
        (airport, potsdam),
        (airport, central),
        (central, airport),
      ]) {
        // Leaving now, where the delays are.
        for (final base in await soon(
          from,
          to,
          RoutingOptions.defaults,
          after: Duration.zero,
        )) {
          final rides = base.legs.where((leg) => leg.isRide).toList();
          if (rides.length < 2) continue;
          final getOff = rides.first.to;
          final onward = await RoutingService.findRoutesPaginated(
            from: PlannerPlace.ofTransit(getOff),
            to: to,
            timeSelection: TimeSelection(
              dateTime: rides.first.endTime.add(
                JourneyGraphService.changeMargin,
              ),
              isArriveBy: false,
            ),
            options: RoutingOptions.defaults,
          );
          for (final joined in continueAfter(
            base,
            rides.first,
            onward.itineraries,
          )) {
            final answer = await fetch(plannerItineraryId(joined)!, joined);
            asked++;
            final taken = takePlanned(joined, answer);
            if (taken.journey == null) {
              left++;
              if (taken.problem == NotPlanned.changeDoesNotFit) {
                expect(fits(answer, live: false), isFalse);
                expect(fits(answer, live: true), isFalse);
              }
              // ignore: avoid_print
              print('left out: ${taken.problem!.name}');
            } else if (!fits(taken.journey!, live: false)) {
              late++;
            }
          }
        }
      }
      expect(asked, isPositive);
      // ignore: avoid_print
      print('$asked joined: $late only by a late train, $left left out');
    });
  });

  test('stoptimes and stop', () async {
    final stopTimes = await StopTimesEndpoint.stopTimes(
      stopId: alexanderplatz,
      n: 5,
      withAlerts: true,
      fetchStops: true,
      radius: 30,
    );
    expect(stopTimes.stopTimes, isNotEmpty);

    final stop = await StopTimesEndpoint.stop(stopId: alexanderplatz);
    expect(stop.place.name, isNotEmpty);
    expect(stop.routes, isNotEmpty);
    // ignore: avoid_print
    print('stop: ${stop.place.name}, ${stop.routes.length} routes');
  });

  test('geocode and reverse-geocode', () async {
    final matches = await GeocodeEndpoint.geocode(
      text: 'Alexanderplatz',
      placeLat: 52.52,
      placeLon: 13.405,
      placeBias: 1.5,
    );
    expect(matches, isNotEmpty);

    final reverse = await GeocodeEndpoint.reverseGeocode(
      lat: 52.5215,
      lon: 13.4112,
    );
    expect(reverse, isNotEmpty);
    // ignore: avoid_print
    print('geocode: ${matches.first.name} / ${reverse.first.name}');
  });

  test('a place found by search is found on OpenStreetMap', () async {
    // MOTIS once changed how it writes the id, and the details a place is
    // shown with went missing without an error.
    final matches = await GeocodeEndpoint.geocode(
      text: 'KaDeWe',
      placeLat: 52.52,
      placeLon: 13.405,
      placeBias: 1.5,
    );
    final places = matches.where((m) => m.type == LocationType.place).toList();
    expect(places, isNotEmpty);
    for (final place in places) {
      expect(OsmRef.parse(place.id), isNotNull, reason: place.id);
    }

    final details = await NominatimClient().lookup(
      OsmRef.parse(places.first.id)!,
    );
    expect(details, isNotNull, reason: places.first.id);
    // ignore: avoid_print
    print('place: ${places.first.name} ${places.first.id}');
  });

  test('map endpoints', () async {
    final now = DateTime.now().toUtc();
    final trips = await MapEndpoint.trips(
      zoom: 14,
      minLat: 52.51,
      minLon: 13.39,
      maxLat: 52.53,
      maxLon: 13.42,
      startTime: now,
      endTime: now.add(const Duration(minutes: 10)),
    );
    expect(trips, isNotEmpty);

    final stops = await MapEndpoint.stops(
      minLat: 52.51,
      minLon: 13.39,
      maxLat: 52.53,
      maxLon: 13.42,
    );
    expect(stops, isNotEmpty);

    final initial = await MapEndpoint.initial();
    expect(initial.serverConfig.motisVersion, isNotEmpty);

    final levels = await MapEndpoint.levels(
      minLat: 52.51,
      minLon: 13.39,
      maxLat: 52.53,
      maxLon: 13.42,
    );
    expect(levels, isA<List<double>>());

    final routes = await MapEndpoint.routes(
      zoom: 12,
      minLat: 52.515,
      minLon: 13.400,
      maxLat: 52.525,
      maxLon: 13.415,
    );
    expect(routes.routes, isNotEmpty);

    final details = await MapEndpoint.routeDetails(
      routeIndex: routes.routes.first.routeIndex,
    );
    expect(details.routes, isNotEmpty);
    // ignore: avoid_print
    print(
      'map: ${trips.length} trips, ${stops.length} stops, '
      '${levels.length} levels, ${routes.routes.length} routes, '
      'motis ${initial.serverConfig.motisVersion}',
    );
  });

  test('reachability endpoints', () async {
    final many = await ReachEndpoint.oneToMany(
      oneLat: 52.52,
      oneLon: 13.40,
      many: const [(lat: 52.51, lon: 13.39), (lat: 52.53, lon: 13.41)],
      mode: TransitMode.walk,
      max: const Duration(minutes: 30),
      maxMatchingDistance: 250,
      arriveBy: false,
      withDistance: true,
    );
    expect(many, hasLength(2));
    expect(many.first.isReachable, isTrue);

    final all = await ReachEndpoint.oneToAll(
      oneLat: 52.52,
      oneLon: 13.40,
      maxTravelTime: const Duration(minutes: 15),
      time: DateTime.now().toUtc().add(const Duration(hours: 2)),
    );
    expect(all.all, isNotEmpty);

    final intermodal = await ReachEndpoint.oneToManyIntermodal(
      oneLat: 52.52,
      oneLon: 13.40,
      many: const [(lat: 52.51, lon: 13.39)],
      maxTravelTime: const Duration(minutes: 30),
      time: DateTime.now().toUtc().add(const Duration(hours: 2)),
    );
    expect(intermodal.streetDurations, isNotEmpty);
    // ignore: avoid_print
    print(
      'reach: ${many.length} one-to-many, ${all.all.length} reachable, '
      '${intermodal.streetDurations.length} intermodal',
    );
  });

  test('rentals returns the requested region', () async {
    final rentals = await RentalsEndpoint.rentals(
      minLat: 52.51,
      minLon: 13.39,
      maxLat: 52.52,
      maxLon: 13.40,
      withProviders: true,
      withStations: true,
      withVehicles: true,
      withZones: true,
    );
    expect(rentals.providerGroups, isNotEmpty);
    // The semicolon coordinate form silently answers with providers from
    // elsewhere in the country, so check we actually got Berlin operators.
    expect(
      rentals.providerGroups.map((g) => g.id).join(','),
      contains('Berlin'),
    );
    // ignore: avoid_print
    print('rentals: ${rentals.providerGroups.map((g) => g.id).take(3)}');
  });

  test('health', () async {
    final health = await HealthEndpoint.health();
    expect(health.realtime, isTrue);
  });

  test('debug transfers', () async {
    final debug = await DebugEndpoint.transfers(stopId: alexanderplatz);
    expect(debug.place.name, isNotEmpty);
    expect(debug.transfers, isNotEmpty);
    // ignore: avoid_print
    print(
      'transfers: ${debug.transfers.length} out of ${debug.place.name}, '
      'wheelchair=${debug.hasWheelchairTransfers}',
    );
  });

  test('an unknown stop id is a 404', () async {
    await expectLater(
      DebugEndpoint.transfers(stopId: 'not-a-stop'),
      throwsA(
        isA<TransitousApiException>().having(
          (e) => e.statusCode,
          'statusCode',
          404,
        ),
      ),
    );
  });
}
