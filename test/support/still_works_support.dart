import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/saved_trip.dart';
import 'package:transportia/utils/still_works.dart';
import 'package:transportia/utils/trip_ways.dart';

/// The plans among [others] that still work for a rider on [base], which is no
/// plan itself.
List<WorkingPlan> stillWorkingBeside(
  Itinerary base,
  Iterable<SavedTrip> others, {
  required DateTime now,
}) => plansThatStillWork(TripWays(others, open: base), now: now);

/// Why [other] no longer works for that rider.
String whyLostBeside(
  Itinerary base,
  SavedTrip other, {
  required DateTime now,
}) => whyNoLongerWorks(TripWays([other], open: base), other, now: now);
