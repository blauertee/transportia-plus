import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/transitous_api_exception.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/itinerary_refresh_service.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/services/trip_details_service.dart';
import 'package:transportia/services/trip_repair_service.dart';
import 'package:transportia/utils/journey_graph.dart' show plannerItineraryId;
import 'package:transportia/utils/trip_repair.dart';

import '../support/trip_plans_fixture.dart';

String _capture(String name) =>
    File('test/fixtures/transitous/$name').readAsStringSync();

Itinerary _fixture(String name) =>
    Itinerary.fromJson(jsonDecode(_capture(name)) as Map<String, dynamic>);

Leg _named(Itinerary itinerary, String name) =>
    itinerary.legs.firstWhere((leg) => leg.displayName == name);

http.Response _json(String body, int status) =>
    http.Response(body, status, headers: {'content-type': 'application/json'});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // See test/utils/trip_repair_test.dart for what these captures are.
  final refreshed = _fixture('refresh_itinerary_renumbered.json');
  final rideAnswer = _fixture('refresh_itinerary_ride.json');
  final newIce = _named(rideAnswer, 'ICE 597').tripId!;

  group('a refresh of a journey whose rides were renumbered', () {
    test('takes the new trip ids instead of turning the answer down', () async {
      final planned = tripPlanA();

      final result = await ItineraryRefreshService.refresh(
        planned,
        fetchItinerary: (_) async => refreshed,
        fetchTripDetails: ({required String tripId}) async =>
            fail('should not fall back to /trip'),
      );

      final legs = result.itinerary;
      expect(_named(legs, 'ICE 597').tripId, newIce);
      expect(_named(legs, '4').tripId, _named(refreshed, '4').tripId);
      // The S5 was not found: news about it, and it keeps its id.
      expect(_named(legs, 'S5').cancelled, isTrue);
      expect(_named(legs, 'S5').tripId, _named(planned, 'S5').tripId);
      expect(result.freshness, ItineraryFreshness.changed);
      expect(result.renumbered, {
        _named(planned, 'ICE 597').tripId: newIce,
        _named(planned, '4').tripId: _named(refreshed, '4').tripId,
      });
    });

    test('stores the new ids in the snapshot it would be saved as', () async {
      final result = await ItineraryRefreshService.refresh(
        tripPlanA(),
        fetchItinerary: (_) async => refreshed,
        fetchTripDetails: ({required String tripId}) async =>
            fail('should not fall back to /trip'),
      );

      final reread = Itinerary.fromJson(result.itinerary.sourceJson!);
      expect(_named(reread, 'ICE 597').tripId, newIce);
    });

    test('keeps an id to share and refresh it by', () async {
      final planned = tripPlanA();

      final result = await ItineraryRefreshService.refresh(
        planned,
        fetchItinerary: (_) async => refreshed,
        fetchTripDetails: ({required String tripId}) async =>
            fail('should not fall back to /trip'),
      );

      expect(result.itinerary.id, planned.id);
      expect(plannerItineraryId(result.itinerary), isNotNull);
    });
  });

  group('the per-trip refresh', () {
    test('finds a ride the server no longer knows again', () async {
      final planned = tripPlanA();
      final asked = <String>[];

      final result = await ItineraryRefreshService.refresh(
        planned,
        fetchTripDetails: ({required String tripId}) async =>
            throw TransitousApiException('trip not found', statusCode: 404),
        findAgain: (ride) async {
          asked.add(ride.displayName!);
          return refoundRide(ride, rideAnswer);
        },
      );

      expect(asked..sort(), ['4', 'ICE 597', 'S5']);
      final ice = _named(result.itinerary, 'ICE 597');
      expect(ice.tripId, newIce);
      // Still this journey's stretch of the line, not all of it.
      expect(ice.fromName, _named(planned, 'ICE 597').fromName);
      expect(ice.toName, _named(planned, 'ICE 597').toName);
      expect(result.freshness, ItineraryFreshness.live);
      expect(result.renumbered, {_named(planned, 'ICE 597').tripId: newIce});
      expect(plannerItineraryId(result.itinerary), isNotNull);
    });

    test('only looks again when the server says the trip is gone', () async {
      final result = await ItineraryRefreshService.refresh(
        tripPlanA(),
        fetchTripDetails: ({required String tripId}) async =>
            throw TransitousApiException('timed out'),
        findAgain: (ride) async => fail('the server never answered'),
      );

      expect(result.freshness, ItineraryFreshness.unreachable);
      expect(result.renumbered, isEmpty);
    });
  });

  group('trip details', () {
    final ice = _named(tripPlanA(), 'ICE 597');
    late List<String> requests;

    setUp(() {
      requests = [];
      TransitousClient.instance = TransitousClient(
        httpClient: MockClient((request) async {
          final tripId = request.url.queryParameters['tripId'];
          requests.add('${request.method} ${request.url.path} ${tripId ?? ''}');
          if (request.url.path.endsWith('/refresh-itinerary')) {
            return _json(_capture('refresh_itinerary_ride.json'), 200);
          }
          if (tripId == ice.tripId) {
            return _json(_capture('trip_not_found.json'), 404);
          }
          return _json(_capture('trip.json'), 200);
        }),
      );
    });

    tearDown(() => TransitousClient.instance = TransitousClient());

    test('of a renumbered ride load under its new id', () async {
      final trip = await TripDetailsService.fetchTripDetails(
        tripId: ice.tripId!,
        ride: ice,
      );

      expect(trip.legs, isNotEmpty);
      expect(requests, [
        'GET /api/v6/trip ${ice.tripId}',
        'POST /api/v6/refresh-itinerary ',
        'GET /api/v6/trip $newIce',
      ]);
    });

    test('without the ride they came from still fail', () async {
      await expectLater(
        TripDetailsService.fetchTripDetails(tripId: ice.tripId!),
        throwsA(
          isA<TransitousApiException>().having(
            (e) => e.statusCode,
            'statusCode',
            404,
          ),
        ),
      );
    });

    test('of a ride not found again fail as before', () async {
      await expectLater(
        TripDetailsService.fetchTripDetails(
          tripId: ice.tripId!,
          ride: ice,
          findAgain: (_) async => null,
        ),
        throwsA(isA<TransitousApiException>()),
      );
    });

    test('a 404 is the trip gone; no answer is not', () {
      expect(
        TripRepairService.isTripGone(
          TransitousApiException('trip not found', statusCode: 404),
        ),
        isTrue,
      );
      expect(
        TripRepairService.isTripGone(TransitousApiException('timed out')),
        isFalse,
      );
    });
  });

  group('a saved trip whose rides were renumbered', () {
    final planned = tripPlanA();
    final renumbered = {_named(planned, 'ICE 597').tripId!: newIce};

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      SavedTripsService.savedTripsListenable.value = const [];
    });

    test('keeps its id, rides the new one, and covers how it reads now', () {
      final trip = SavedTrip.fromItinerary(itinerary: planned);

      final repaired = trip.withRenumberedRides(renumbered);

      expect(repaired.id, trip.id);
      expect(repaired.group, trip.group);
      expect(_named(repaired.itinerary, 'ICE 597').tripId, newIce);
      expect(repaired.covers(SavedTrip.idOf(repaired.itinerary)!), isTrue);
      expect(repaired.covers(trip.id), isTrue);
    });

    test('is read back under the id it was saved under', () {
      final trip = SavedTrip.fromItinerary(itinerary: planned);

      final read = SavedTrip.fromJson(
        trip.withRenumberedRides(renumbered).toJson(),
      );

      expect(read.id, trip.id);
      expect(read.group, trip.group);
      expect(_named(read.itinerary, 'ICE 597').tripId, newIce);
    });

    test('is left alone when there is nothing to repair', () {
      final trip = SavedTrip.fromItinerary(itinerary: planned);
      final repaired = trip.withRenumberedRides(renumbered);

      expect(trip.withRenumberedRides(const {}), same(trip));
      expect(repaired.withRenumberedRides(renumbered), same(repaired));
    });

    test('keeps the repair from a check that found a ride cancelled', () async {
      final trip = SavedTrip.fromItinerary(itinerary: planned);
      await SavedTripsService.saveTrip(trip);

      await SavedTripsService.storeLiveItinerary(
        id: trip.id,
        refreshed: planned,
        didRefresh: true,
        freshness: ItineraryFreshness.changed,
        renumbered: renumbered,
      );

      final stored = (await SavedTripsService.getSavedTrips()).single;
      expect(stored.id, trip.id);
      expect(_named(stored.itinerary, 'ICE 597').tripId, newIce);
      // Not the cancelled answer: the times stay as they were.
      expect(stored.liveUpdatedAt, isNull);
    });
  });
}
