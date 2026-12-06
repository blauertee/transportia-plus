import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/services/saved_trips_service.dart';
import 'package:transportia/utils/app_log.dart';

import '../support/trip_plans_fixture.dart';

class _Quiet implements SavedTripsListener {
  @override
  void mainChanged(SavedTrip main) {}
  @override
  void renamed(SavedTrip main) {}
  @override
  void removed(String group) {}
  @override
  void pruned(List<String> groups) {}
}

void main() {
  final originalSink = AppLog.sink;
  final originalListener = SavedTripsService.listener;
  late List<LogRecord> logged;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    SavedTripsService.listener = _Quiet();
    logged = [];
    AppLog.sink = (record, {required toPlatform}) => logged.add(record);
  });
  tearDown(() {
    AppLog.sink = originalSink;
    SavedTripsService.listener = originalListener;
  });

  List<String> edits() => [
    for (final record in logged)
      if (record.name == 'SavedTripsService') record.message,
  ];

  test('logs each plan edit by what it did, never by place', () async {
    final a = SavedTrip.fromItinerary(
      itinerary: tripPlanA(),
      fromName: 'Alexanderplatz',
      toName: 'Augustusplatz',
    );
    final b = SavedTrip.fromItinerary(
      itinerary: tripPlanB(),
      fromName: 'Alexanderplatz',
      toName: 'Augustusplatz',
    );

    await SavedTripsService.saveTrip(a);
    await SavedTripsService.saveTrip(b, into: a.id);
    await SavedTripsService.makeMain(b.id);
    await SavedTripsService.renameTrip(a.id, 'Fair');
    await SavedTripsService.removeGroup(a.id);

    expect(edits(), [
      'Saved a trip: 0 trip(s) gone, 1 with a new Plan A',
      'Saved as a plan of a trip: 0 trip(s) gone, 0 with a new Plan A',
      'Made a plan Plan A: 0 trip(s) gone, 1 with a new Plan A',
      'Trip renamed',
      'Removed a trip with its plans: 1 trip(s) gone, 0 with a new Plan A',
    ]);
    final text = logged.map((r) => r.format()).join('\n');
    expect(text, isNot(contains('platz')));
    expect(text, isNot(contains('Fair')));
  });
}
