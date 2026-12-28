import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/saved_trips_service.dart';

import '../support/trip_plans_fixture.dart';

void main() {
  final plan = SavedTrip.fromItinerary(itinerary: tripPlanA());

  test('a trip stored before has none, and stores nothing for it', () {
    expect(plan.takenAnyway, isNull);
    expect(plan.toJson().containsKey('takenAnyway'), isFalse);
    expect(SavedTrip.fromJson(plan.toJson()).takenAnyway, isNull);
    // Whatever else may stand there is no ride.
    expect(
      SavedTrip.fromJson({...plan.toJson(), 'takenAnyway': 1}).takenAnyway,
      isNull,
    );
  });

  test('a ride taken all the same comes back, and can be let go', () {
    final taken = plan.takingAnyway('ice');
    expect(SavedTrip.fromJson(taken.toJson()).takenAnyway, 'ice');
    expect(taken.takingAnyway(null).toJson(), plan.toJson());
  });

  test('it stays with the plan through all that changes about it', () {
    final taken = plan.takingAnyway('ice');
    expect(taken.withLabel('Work').takenAnyway, 'ice');
    expect(taken.asPlan(group: 'g', letter: 'B').takenAnyway, 'ice');
    expect(
      taken.withLiveItinerary(tripPlanALate(2), at: DateTime(2030)).takenAnyway,
      'ice',
    );
    final old = tripPlanA().legs[3].tripId!;
    expect(
      plan.takingAnyway(old).withRenumberedRides({old: 'new'}).takenAnyway,
      'new',
    );
  });

  test('the service keeps it with that plan alone', () async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.forgetLoaded();
    await SavedTripsService.saveTrip(plan);
    await SavedTripsService.saveTrip(
      SavedTrip.fromItinerary(itinerary: tripPlanC()),
      into: plan.group,
    );
    await SavedTripsService.takeAnyway(plan.id, 'ice');
    SavedTripsService.forgetLoaded();
    final stored = await SavedTripsService.getSavedTrips();
    expect(
      {for (final it in stored) it.letter: it.takenAnyway},
      {'A': 'ice', 'B': null},
    );
  });
}
