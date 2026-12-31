import '../models/saved_trip.dart';
import 'duration_formatter.dart';
import 'geo_utils.dart';
import 'one_train.dart';
import 'station_names.dart';
import 'time_utils.dart';
import 'trip_plan_relations.dart';

/// Two plans starting, or ending, further apart than this start, or end,
/// somewhere else.
const double kSameStartMeters = 1000;

/// One plan of a trip as its row says it, against the trip's Plan A: what it
/// is for, and what choosing it costs.
class PlanSummary {
  const PlanSummary({required this.relation, required this.cost});

  final PlanRelation relation;

  /// What choosing it costs against Plan A: "+30m", "+1h 31m", or
  /// "12m earlier"; null when they arrive together. For a plan ending
  /// somewhere else, where it ends instead: "to Potsdam Hbf".
  final String? cost;
}

/// [plan] against [main], its trip's Plan A.
PlanSummary summarizePlan(SavedTrip main, SavedTrip plan) {
  final [base, other] = withOneIdPerTrain([main.itinerary, plan.itinerary]);
  final relation = relatePlans(
    base,
    other,
    startsElsewhere: startsElsewhere(main, plan),
  );
  return PlanSummary(
    relation: relation,
    // Its arrival is somewhere else, so it costs nothing against A's.
    cost: endsElsewhere(main, plan)
        ? 'to ${shortStationName(plan.toName)}'
        : arrivalCost(main.arrivalTime, plan.arrivalTime),
  );
}

/// Whether [plan] starts at another place than [main].
bool startsElsewhere(SavedTrip main, SavedTrip plan) =>
    coordinateDistanceInMeters(
      main.fromLat,
      main.fromLon,
      plan.fromLat,
      plan.fromLon,
    ) >
    kSameStartMeters;

/// Whether [plan] ends at another place than [main], as a plan joined on
/// to only one of a trip's plans does.
bool endsElsewhere(SavedTrip main, SavedTrip plan) =>
    coordinateDistanceInMeters(main.toLat, main.toLon, plan.toLat, plan.toLon) >
    kSameStartMeters;

/// [other]'s arrival against [base]'s, in words: "+30m", "+1h 31m",
/// "12m earlier", or null within a minute.
String? arrivalCost(DateTime base, DateTime other) {
  final difference = other.difference(base);
  if (difference.inMinutes.abs() < 1) return null;
  if (difference.isNegative) {
    return '${_span(-difference)} earlier';
  }
  return '+${_span(difference)}';
}

String _span(Duration d) => formatDuration(d.inSeconds);

/// When [plan] leaves and gets in, as a plan's row and its sheet say it:
/// "09:12 – 10:40".
String planTimes(SavedTrip plan) =>
    '${formatTime(plan.departureTime, tz: plan.departureTz)} – '
    '${formatTime(plan.arrivalTime, tz: plan.arrivalTz)}';

/// The day [trip] is on, and [planTimes]: "Tomorrow, Tue 29 Dec 09:12 – 10:40".
String tripWhen(SavedTrip trip) =>
    '${formatRelativeDay(trip.departureTime, tz: trip.departureTz)} '
    '${planTimes(trip)}';
