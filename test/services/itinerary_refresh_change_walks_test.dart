import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/api/endpoints/trip_endpoint.dart';
import 'package:transportia/api/transitous_client.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/routing_options.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/itinerary_refresh_service.dart';

import '../support/trip_plans_fixture.dart';

/// A journey joined in the app while the planner was out of reach boards
/// one ride straight off another. Refreshed, it gets the walks at its
/// changes back, and an id to share it by.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final joined = tripPlanAWithoutChangeWalks();
  // What the planner answers for it asked with the walks put in: Plan A.
  final planned = tripPlanA();

  Future<ItineraryRefreshResult> refresh(Itinerary fresh) =>
      ItineraryRefreshService.refresh(
        joined,
        fetchItinerary: (_) async => fresh,
        fetchTripDetails: ({required String tripId}) async =>
            fail('should not fall back to /trip'),
      );

  List<String> modes(Itinerary it) => [for (final leg in it.legs) leg.mode];

  group('a change with no walk', () {
    test('is told apart from one with a walk, and from staying seated', () {
      expect(joined.hasChangeWithoutWalk, isTrue);
      expect(planned.hasChangeWithoutWalk, isFalse);

      final s5 = joined.legs[1];
      expect(s5.changesStraightTo(joined.legs[2]), isTrue);
      expect(s5.changesStraightTo(s5), isFalse, reason: 'the same trip');
      expect(joined.legs.first.changesStraightTo(s5), isFalse);
    });

    test('is asked for with its transfers in detail', () {
      RefreshItineraryOptions params(Itinerary it) => RoutingOptions.defaults
          .toRefreshParams(itinerary: it, serverLimit: Duration.zero);

      expect(params(joined).detailedTransfers, isTrue);
      expect(params(planned).detailedTransfers, isFalse);
    });
  });

  group('a refresh of a journey with no walk at its changes', () {
    test('takes the walks the planner sends', () async {
      final result = await refresh(planned);

      expect(modes(joined), [
        'WALK',
        'SUBURBAN',
        'HIGHSPEED_RAIL',
        'TRAM',
        'WALK',
      ]);
      expect(modes(result.itinerary), modes(planned));
      expect(result.itinerary.hasChangeWithoutWalk, isFalse);
      expect(result.itinerary.legs[2].distance, planned.legs[2].distance);
      expect(result.freshness, ItineraryFreshness.live);
    });

    test('gets an id to share and refresh it by', () async {
      final result = await refresh(planned);

      expect(joined.id, isNull);
      expect(result.itinerary.id, planned.id);
      final reread = Itinerary.fromJson(result.itinerary.sourceJson!);
      expect(reread.id, planned.id);
      expect(modes(reread), modes(planned));
    });

    test('keeps the id of one that has its own', () async {
      final own = planned.withLegs(planned.legs, id: 'own');

      final result = await ItineraryRefreshService.refresh(
        own,
        fetchItinerary: (_) async => planned,
      );

      expect(result.itinerary.id, 'own');
    });

    test('is stored as the same saved trip, with the walks', () async {
      final trip = SavedTrip.fromItinerary(itinerary: joined);
      final result = await refresh(planned);

      final stored = SavedTrip.fromJson(
        trip
            .withLiveItinerary(result.itinerary, at: DateTime.utc(2026))
            .toJson(),
      );

      expect(stored.id, trip.id);
      expect(stored.group, trip.group);
      expect(modes(stored.itinerary), modes(planned));
      expect(stored.itinerary.id, planned.id);
    });

    test('turns down two walks where it changed straight', () async {
      final extra = planned.withLegs([
        ...planned.legs.sublist(0, 3),
        planned.legs[2],
        ...planned.legs.sublist(3),
      ]);
      var tripLookups = 0;

      final result = await ItineraryRefreshService.refresh(
        joined,
        fetchItinerary: (_) async => extra,
        fetchTripDetails: ({required String tripId}) async {
          tripLookups++;
          throw StateError('offline');
        },
      );

      expect(tripLookups, 3);
      expect(result.freshness, ItineraryFreshness.unreachable);
      expect(result.itinerary, same(joined));
    });

    test('leaves it as it was when the planner is out of reach', () async {
      final result = await ItineraryRefreshService.refresh(
        joined,
        fetchItinerary: (_) async => throw StateError('offline'),
        fetchTripDetails: ({required String tripId}) async =>
            throw StateError('offline'),
      );

      expect(result.freshness, ItineraryFreshness.unreachable);
      expect(result.itinerary, same(joined));
    });
  });

  group('the request for a journey with no walk at its changes', () {
    late List<http.Request> requests;

    setUp(() {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      requests = [];
      final answer = jsonEncode(
        (jsonDecode(
              File(
                'test/fixtures/transitous/plan_trip_plans.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>)['itineraries'][0],
      );
      TransitousClient.instance = TransitousClient(
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            answer,
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
    });

    tearDown(() => TransitousClient.instance = TransitousClient());

    test(
      'puts a walk in between the rides, as the planner takes them',
      () async {
        final result = await ItineraryRefreshService.refresh(
          joined,
          options: RoutingOptions.defaults,
        );

        final request = requests.single;
        expect(request.url.path, endsWith('/refresh-itinerary'));
        expect(request.url.queryParameters['detailedTransfers'], 'true');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final sent = [
          for (final leg in (body['id'] as Map)['legs'] as List)
            (leg as Map)['mode'],
        ];
        expect(sent, modes(planned));
        expect(result.itinerary.id, planned.id);
      },
    );
  });
}
