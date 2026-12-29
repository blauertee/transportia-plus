import '../models/itinerary.dart';
import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../models/transit_mode_group.dart';
import '../models/trip_group.dart';
import 'geo_utils.dart';
import 'journey_graph.dart'
    show GraphRide, kChangeMargin, kStopoverMeters, meetsAtStation;
import 'time_utils.dart';

/// Ends of two journeys this close count as the same place.
const double kSameEndMeters = 1000;

/// Departures this close on the same day can be options for one journey.
const Duration kSameJourneyWindow = Duration(hours: 3);

/// Whether [candidate] looks like another plan for the trip [plan] belongs
/// to: another way to where it goes ([isAnotherWay]), or one sharing a
/// long-distance ride with it.
bool looksLikeSameJourney(SavedTrip candidate, SavedTrip plan) =>
    isAnotherWay(candidate, plan) ||
    _sharesLongDistanceRide(candidate.itinerary, plan.itinerary);

/// Whether [candidate], as it is, is another way to where [plan] goes:
///
/// * from the same place, both ends within [kSameEndMeters], with
///   departures within [kSameJourneyWindow] on the same day;
/// * or from elsewhere, while [plan] is under way: nobody takes both.
///
/// Return trips never match: their ends are swapped.
bool isAnotherWay(SavedTrip candidate, SavedTrip plan) {
  if (_sameEnds(candidate, plan)) {
    final (a, b) = (candidate.departureTime, plan.departureTime);
    if (isSameDay(a, b, tz: plan.departureTz) &&
        a.difference(b).abs() <= kSameJourneyWindow) {
      return true;
    }
  }
  return _getsToEndOf(candidate, plan) &&
      candidate.departureTime.isBefore(plan.arrivalTime) &&
      plan.departureTime.isBefore(candidate.arrivalTime);
}

bool _sameEnds(SavedTrip a, SavedTrip b) =>
    _near(a.fromLat, a.fromLon, b.fromLat, b.fromLon) &&
    _near(a.toLat, a.toLon, b.toLat, b.toLon);

/// Whether [candidate] comes from elsewhere to where [plan] ends. One that
/// starts there too is only a last stretch of the way, or the way back.
bool _getsToEndOf(SavedTrip candidate, SavedTrip plan) =>
    _near(candidate.toLat, candidate.toLon, plan.toLat, plan.toLon) &&
    !_near(candidate.fromLat, candidate.fromLon, plan.toLat, plan.toLon);

/// Whether [candidate] leaves where [plan] starts, as [_getsToEndOf].
bool _leavesStartOf(SavedTrip candidate, SavedTrip plan) =>
    _near(candidate.fromLat, candidate.fromLon, plan.fromLat, plan.fromLon) &&
    !_near(candidate.toLat, candidate.toLon, plan.fromLat, plan.fromLon);

/// The upcoming trips [candidate] could be another plan of, soonest first:
/// those with a plan it is [like].
List<TripGroup> matchingTrips(
  SavedTrip candidate,
  List<TripGroup> groups, {
  required DateTime now,
  bool Function(SavedTrip candidate, SavedTrip plan) like =
      looksLikeSameJourney,
}) => [
  for (final group in groups)
    if (!group.isPastAt(now) &&
        !_isIn(group, candidate) &&
        group.plans.any((plan) => like(candidate, plan)))
      group,
];

/// Whether [candidate] is saved in [group] already, as a plan or a part of
/// one.
bool _isIn(TripGroup group, SavedTrip candidate) =>
    SavedJourney.find(group.plans, candidate.id, candidate.itinerary) != null;

/// The trip a save that goes with [matches] may take the place of: the only
/// one, and only while it has no other plans. Choosing between trips, or
/// between the plans of one, is left to the rider in Saved trips.
TripGroup? replaceableTrip(List<TripGroup> matches) =>
    matches.length == 1 && !matches.single.hasPlans ? matches.single : null;

bool _near(double lat1, double lon1, double lat2, double lon2) =>
    coordinateDistanceInMeters(lat1, lon1, lat2, lon2) <= kSameEndMeters;

/// A long-distance train both take is the journey, whatever the way to it. A
/// shared S-Bahn alone is not.
bool _sharesLongDistanceRide(Itinerary a, Itinerary b) {
  bool isLongDistance(Leg leg) =>
      leg.isRide && TransitModeGroup.longDistance.contains(leg.transitMode);
  final rides = {
    for (final leg in a.legs)
      if (isLongDistance(leg)) leg.tripId,
  };
  return b.legs.any((leg) => isLongDistance(leg) && rides.contains(leg.tripId));
}

/// How long after a trip gets in a journey on from where it ended still
/// belongs to it, and how long before it leaves one to where it starts:
/// a visit, a meeting, an evening out. Longer is a trip of its own.
const Duration kContinueWindow = Duration(hours: 12);

/// Which end of a saved trip a journey is joined to.
enum TripEnd {
  /// The trip goes on from where it ends: a further destination.
  destination,

  /// The trip starts further back: an earlier start.
  start,
}

/// Whether every one of [plans] ends at the same station
/// ([TripEnd.destination]), or starts at the same one: a journey on from
/// there, or to there, fits each of them, and none needs asking about.
bool shareEnd(Iterable<SavedTrip> plans, TripEnd end) {
  final places = [
    for (final plan in plans)
      if (plan.itinerary.legs case final legs when legs.isNotEmpty)
        end == TripEnd.destination ? legs.last.to : legs.first.from,
  ];
  if (places.length < plans.length) return false;
  return places.every(
    (place) =>
        coordinateDistanceInMeters(
          place.lat,
          place.lon,
          places.first.lat,
          places.first.lon,
        ) <=
        kStopoverMeters,
  );
}

/// How a journey goes together with one plan of a saved trip, so the two
/// can be one journey: the plan then it, or it then the plan.
enum PlanFit {
  /// It goes on from where the plan ends, once the plan has got in: the
  /// plan goes on with it.
  after,

  /// It gets to where the plan starts before the plan leaves: the plan
  /// starts with it.
  before,

  /// It leaves from a change of the plan: it stands in only for the plan's
  /// legs after that change, so the plan up to there and then it are another
  /// plan of the trip. Not where it
  /// leaves from the plan's own start, with that change nearby: it needs
  /// nothing of the plan.
  branchesOff,

  /// It gets to a change of the plan in time for the ride on from there: it
  /// stands in only for the plan's legs before that change, so it and then
  /// the plan from there are another plan of the trip. Not where it gets to the plan's own destination,
  /// with that change nearby: it is there already.
  joinsIn,
}

/// [plan] and a journey that goes together with it as [fit] says.
class PlanStitch {
  const PlanStitch({
    required this.plan,
    required this.fit,
    required this.ride,
    required this.gap,
  });

  final SavedTrip plan;
  final PlanFit fit;

  /// The plan's ride the journey goes on after ([PlanFit.branchesOff]), or
  /// gets to ([PlanFit.joinsIn]). Null for the other fits, which join at
  /// the plan's end or start.
  final Leg? ride;

  /// The wait where the two meet.
  final Duration gap;

  /// The journey goes on from where the plan ends or leads to where it
  /// starts, so the plan itself goes on: no other plan is needed.
  bool get extendsPlan => fit == PlanFit.after || fit == PlanFit.before;

  /// The end of the trip the journey is joined to.
  TripEnd get end => fit == PlanFit.after || fit == PlanFit.branchesOff
      ? TripEnd.destination
      : TripEnd.start;
}

/// A saved trip [candidate] goes together with, and how, plan by plan.
class TripStitches {
  const TripStitches(this.group, this.stitches);

  final TripGroup group;

  /// One per plan it goes together with, in the trip's order, Plan A first.
  final List<PlanStitch> stitches;

  /// The plans it extends: it goes on from their end, or leads to their
  /// start.
  List<PlanStitch> get extending => [
    for (final stitch in stitches)
      if (stitch.extendsPlan) stitch,
  ];

  /// The shortest wait where it meets any plan, to pick the closest trip.
  Duration get gap =>
      stitches.map((s) => s.gap).reduce((a, b) => a < b ? a : b);
}

/// How [candidate] goes together with each plan of [group]: on from where
/// it ends or to where it starts first, and only failing that branching
/// off or joining in at a change. Empty when it does not fit the trip at
/// all.
///
/// The way back is not a trip going on: a journey from where a plan ends
/// to where it started is left to be a trip of its own, unless
/// [allowReturn] (the rider asked to add a destination to this trip, and
/// chose that one).
///
/// Not under way at the same time as a plan, it is taken for a way to or from
/// a change of it only where it meets the plan within [apart] there.
List<PlanStitch> stitchesInto(
  SavedTrip candidate,
  TripGroup group, {
  bool allowReturn = false,
  Duration margin = kChangeMargin,
  Duration apart = kSameJourneyWindow,
}) => [
  for (final plan in group.plans)
    if (plan.id != candidate.id)
      if (stitchWith(
            candidate,
            plan,
            allowReturn: allowReturn,
            margin: margin,
            apart: apart,
          )
          case final stitch?)
        stitch,
];

/// Those of [stitches] that meet a plan at a change, all as the first of them
/// does, and one for each train: where two plans ride the same one there, the
/// first stands for both, as every way to it goes with every way on from it.
List<PlanStitch> trainsAtChange(List<PlanStitch> stitches) {
  final found = <PlanStitch>[];
  final trains = <String>{};
  for (final stitch in stitches) {
    final ride = stitch.ride;
    if (ride == null || stitch.extendsPlan) continue;
    if (found.isNotEmpty && found.first.fit != stitch.fit) continue;
    if (trains.add(GraphRide.trainOf(ride))) found.add(stitch);
  }
  return found;
}

/// Whether [candidate] is another way to where [group] goes: [isAnotherWay]
/// for a plan that goes there. A plan ending at a change of Plan A says
/// nothing about where the trip goes.
bool isAnotherWayTo(SavedTrip candidate, TripGroup group) =>
    _wholePlans(group).any((plan) => isAnotherWay(candidate, plan));

/// Whether [candidate] goes all the way [group] does, from where it starts to
/// where it ends.
bool goesAllTheWay(SavedTrip candidate, TripGroup group) =>
    _wholePlans(group).any((plan) => _sameEnds(candidate, plan));

/// The plans of [group] without those that only get to a change of Plan A, or
/// only leave from one.
Iterable<SavedTrip> _wholePlans(TripGroup group) => group.plans.where((plan) {
  if (plan.id == group.main.id || _sameEnds(plan, group.main)) return true;
  final stitch = stitchWith(plan, group.main, apart: kContinueWindow);
  return stitch == null || stitch.extendsPlan;
});

/// The upcoming trips [candidate] goes together with, the one it meets
/// with the shortest wait first.
List<TripStitches> stitchableTrips(
  SavedTrip candidate,
  List<TripGroup> groups, {
  required DateTime now,
}) {
  final found = [
    for (final group in groups)
      if (!group.isPastAt(now) && !_isIn(group, candidate))
        if (stitchesInto(candidate, group) case final stitches
            when stitches.isNotEmpty)
          TripStitches(group, stitches),
  ];
  return found..sort((a, b) => a.gap.compareTo(b.gap));
}

/// How [candidate] goes together with [plan], as [stitchesInto] says; null
/// when it does not.
PlanStitch? stitchWith(
  SavedTrip candidate,
  SavedTrip plan, {
  bool allowReturn = false,
  Duration margin = kChangeMargin,
  Duration apart = kSameJourneyWindow,
}) {
  final journey = candidate.itinerary;
  final planned = plan.itinerary;
  final ownRides = [
    for (final leg in journey.legs)
      if (leg.isRide) leg,
  ];
  final planRides = [
    for (final leg in planned.legs)
      if (leg.isRide) leg,
  ];
  final goesBack = _near(
    candidate.toLat,
    candidate.toLon,
    plan.fromLat,
    plan.fromLon,
  );
  final comesBack = _near(
    candidate.fromLat,
    candidate.fromLon,
    plan.toLat,
    plan.toLon,
  );

  // On from where the plan ends, once it has got in.
  if ((allowReturn || !goesBack) &&
      _near(candidate.fromLat, candidate.fromLon, plan.toLat, plan.toLon)) {
    final gap = candidate.departureTime.difference(plan.arrivalTime);
    final changes =
        ownRides.isEmpty ||
        planRides.isEmpty ||
        !ownRides.first.startTime.isBefore(planRides.last.endTime.add(margin));
    if (!gap.isNegative &&
        gap <= kContinueWindow &&
        changes &&
        meetsAtStation(planned, journey)) {
      return PlanStitch(plan: plan, fit: PlanFit.after, ride: null, gap: gap);
    }
  }

  // To where the plan starts, before it leaves.
  if ((allowReturn || !comesBack) &&
      _near(candidate.toLat, candidate.toLon, plan.fromLat, plan.fromLon)) {
    final gap = plan.departureTime.difference(candidate.arrivalTime);
    final changes =
        ownRides.isEmpty ||
        planRides.isEmpty ||
        !planRides.first.startTime.isBefore(ownRides.last.endTime.add(margin));
    if (!gap.isNegative &&
        gap <= kContinueWindow &&
        changes &&
        meetsAtStation(journey, planned)) {
      return PlanStitch(plan: plan, fit: PlanFit.before, ride: null, gap: gap);
    }
  }

  if (ownRides.isEmpty) return null;

  // Under way at the same time, the rider takes one of the two, so a long
  // wait where they meet is no sign of two trips.
  final longestWait =
      candidate.departureTime.isBefore(plan.arrivalTime) &&
          plan.departureTime.isBefore(candidate.arrivalTime)
      ? kContinueWindow
      : apart;

  // Off at a change: the latest one that leaves time to make it, so as much
  // of the plan stays as can.
  if (allowReturn || !goesBack) {
    for (final ride in planRides.reversed.skip(1)) {
      if (ride.cancelled) continue;
      if (!_near(
        candidate.fromLat,
        candidate.fromLon,
        ride.to.lat,
        ride.to.lon,
      )) {
        continue;
      }
      if (_leavesStartOf(candidate, plan) &&
          !isNearer(
            (candidate.fromLat, candidate.fromLon),
            (ride.to.lat, ride.to.lon),
            than: (plan.fromLat, plan.fromLon),
          )) {
        continue;
      }
      final gap = ownRides.first.startTime.difference(ride.endTime);
      if (gap < margin || gap > longestWait) continue;
      return PlanStitch(
        plan: plan,
        fit: PlanFit.branchesOff,
        ride: ride,
        gap: gap,
      );
    }
  }

  // In at a change: the earliest one it makes, so as much of the plan stays
  // as can.
  if (allowReturn || !comesBack) {
    for (final ride in planRides.skip(1)) {
      if (ride.cancelled) continue;
      if (!_near(
        candidate.toLat,
        candidate.toLon,
        ride.from.lat,
        ride.from.lon,
      )) {
        continue;
      }
      if (_getsToEndOf(candidate, plan) &&
          !isNearer(
            (candidate.toLat, candidate.toLon),
            (ride.from.lat, ride.from.lon),
            than: (plan.toLat, plan.toLon),
          )) {
        continue;
      }
      final gap = ride.startTime.difference(ownRides.last.endTime);
      if (gap < margin || gap > longestWait) continue;
      return PlanStitch(plan: plan, fit: PlanFit.joinsIn, ride: ride, gap: gap);
    }
  }
  return null;
}
