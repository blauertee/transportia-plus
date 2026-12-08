import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import 'duration_formatter.dart';
import 'geo_utils.dart';
import 'time_utils.dart';
import 'trip_plan_relations.dart';

/// Two plans starting further apart than this start somewhere else.
const double kSameStartMeters = 1000;

/// One plan of a trip as its row says it, against the trip's Plan A: what it
/// is for, the rides worth showing, and when it goes and gets in.
class PlanSummary {
  const PlanSummary({
    required this.relation,
    required this.rides,
    required this.times,
    required this.cost,
  });

  final PlanRelation relation;

  /// The plan's own rides from where it parts from Plan A: what a rider
  /// switching to it would take.
  final List<Leg> rides;

  /// "Berlin Hbf 09:55 – 11:26" for a plan that parts at a change, else
  /// "10:29 – 12:27".
  final String times;

  /// What choosing it costs against Plan A: "+30 min", "+1h 31m", or
  /// "12 min earlier"; null when they arrive together.
  final String? cost;

  String get role => relation.wording;
}

/// [plan] against [main], its trip's Plan A.
PlanSummary summarizePlan(SavedTrip main, SavedTrip plan) {
  final startsElsewhere =
      coordinateDistanceInMeters(
        main.fromLat,
        main.fromLon,
        plan.fromLat,
        plan.fromLon,
      ) >
      kSameStartMeters;
  final relation = relatePlans(
    main.itinerary,
    plan.itinerary,
    startsElsewhere: startsElsewhere,
  );
  final legs = plan.itinerary.legs;
  final parts = switch (relation.role) {
    PlanRole.missedChange || PlanRole.earlierFromChange => true,
    _ => false,
  };
  final from = parts ? relation.branchPoint : null;
  final rides = [
    for (var i = from?.rideIndex ?? 0; i < legs.length; i++)
      if (legs[i].isRide) legs[i],
  ];
  final end = formatTime(plan.arrivalTime);
  final times = from == null
      ? '${formatTime(plan.departureTime)} – $end'
      : '${from.stationName} ${formatTime(from.ride.startTime)} – $end';
  return PlanSummary(
    relation: relation,
    rides: rides,
    times: times,
    cost: arrivalCost(main.arrivalTime, plan.arrivalTime),
  );
}

/// [other]'s arrival against [base]'s, in words: "+30 min", "+1h 31m",
/// "12 min earlier", or null within a minute.
String? arrivalCost(DateTime base, DateTime other) {
  final difference = other.difference(base);
  if (difference.inMinutes.abs() < 1) return null;
  if (difference.isNegative) {
    return '${_span(-difference)} earlier';
  }
  return '+${_span(difference)}';
}

String _span(Duration d) =>
    d.inMinutes < 60 ? '${d.inMinutes} min' : formatDuration(d.inSeconds);

/// [group]'s plans in the order every screen lists them: Plan A, then
/// [otherPlans].
List<SavedTrip> plansInOrder(TripGroup group) => [
  group.main,
  for (final other in otherPlans(group)) other.plan,
];

/// [group]'s plans besides A, as its card lists them: backups for Plan A's
/// changes first (they are what the rider looks for when a change goes
/// wrong), then the rest by departure.
List<({SavedTrip plan, PlanSummary summary})> otherPlans(TripGroup group) {
  final others = [
    for (final plan in group.plans.skip(1))
      (plan: plan, summary: summarizePlan(group.main, plan)),
  ];
  others.sort((a, b) {
    final aBackup = a.summary.relation.role == PlanRole.missedChange;
    final bBackup = b.summary.relation.role == PlanRole.missedChange;
    if (aBackup != bBackup) return aBackup ? -1 : 1;
    return a.plan.departureTime.compareTo(b.plan.departureTime);
  });
  return others;
}
