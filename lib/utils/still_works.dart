import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'changeover.dart';
import 'geo_utils.dart';
import 'itinerary_leg_utils.dart';
import 'journey_graph.dart' show GraphRide;
import 'leg_notices.dart';
import 'station_names.dart';
import 'time_utils.dart';
import 'trip_plan_relations.dart';
import 'trip_plan_summary.dart';
import 'trip_ways.dart';

/// Where a plan breaks: the first change likely missed, or the first ride
/// cancelled, whichever comes first. Worked out from live data alone.
class PlanBreak {
  const PlanBreak._({required this.along, this.change, this.cancelled});

  /// How far along the plan the rider still gets, as [JoiningPoint.along]
  /// counts: to the change's station on the ride arriving there, or to the
  /// cancelled ride's boarding station.
  final int along;

  /// The change likely missed, when that is the break.
  final Changeover? change;

  /// The cancelled ride, when that is the break.
  final Leg? cancelled;

  /// [itinerary]'s break, or null while it still works.
  ///
  /// With [boardedAt], only what a rider boarding the ride at that leg has
  /// ahead of them: neither the rides before it nor the change to it.
  static PlanBreak? of(Itinerary itinerary, {int boardedAt = 0}) {
    final legs = itinerary.legs;
    int arrivingAt(Changeover change) =>
        change.arriving == null ? -1 : legs.indexOf(change.arriving!);
    final missed = changeoversOf(
      buildDisplayLegs(legs),
    ).where((c) => c.isMissed && arrivingAt(c) >= boardedAt).firstOrNull;
    final missedAlong = missed == null ? null : arrivingAt(missed) * 2 + 1;
    final cancelledAt = legs.indexWhere(
      (leg) => leg.isRide && leg.cancelled,
      boardedAt,
    );
    final cancelledAlong = cancelledAt < 0 ? null : cancelledAt * 2;
    if (missedAlong == null && cancelledAlong == null) return null;
    if (cancelledAlong != null &&
        (missedAlong == null || cancelledAlong < missedAlong)) {
      return PlanBreak._(along: cancelledAlong, cancelled: legs[cancelledAt]);
    }
    return PlanBreak._(along: missedAlong!, change: missed);
  }
}

/// A plan that still works for a rider on a broken one, and every place
/// they can still board it, latest first: the rider knows where they are,
/// so every place is named and none is guessed.
class WorkingPlan {
  const WorkingPlan(this.plan, this.places, {Itinerary? asItRuns})
    : _asItRuns = asItRuns;

  final SavedTrip plan;
  final List<JoiningPoint> places;

  /// The plan with the open one's times for the rides both take; null for
  /// its own.
  final Itinerary? _asItRuns;

  /// Where the plan works from, when it breaks before that: it can't be
  /// taken whole any more, only from there on. Null when it can.
  JoiningPoint? get onlyFrom =>
      PlanBreak.of(_asItRuns ?? plan.itinerary) == null ? null : places.first;

  /// Whether the plan can be taken from its own first ride.
  bool get isTakenFromItsStart {
    final first = plan.itinerary.legs.indexWhere((leg) => leg.isRide);
    return places.any((place) => place.rideIndex == first);
  }
}

/// The plans among [others] a rider on [base] can still switch to, by when
/// their latest boarding leaves. [others] leaves out [base]'s own plan.
///
/// A plan counts when one of its joining points with [base] is still
/// reachable: at or before the break (past it the rider never gets there on
/// [base]), and its ride leaving after the rider gets there, with any walk
/// to it, and after [now], by live times. From there on the plan must not
/// break itself; what is wrong before is no matter to a rider who comes on
/// [base]. A ride both take runs as [base] has it, whenever the other plan
/// was last checked.
///
/// Until [base] leaves, the rider is still at its start, and a plan yet to
/// leave from there counts too, whether it leaves before [base] or after.
/// Where [base]'s first ride is cancelled it never leaves.
List<WorkingPlan> plansThatStillWork(
  Itinerary base,
  Iterable<SavedTrip> others, {
  required DateTime now,
}) {
  final limit = PlanBreak.of(base)?.along;
  final working = <WorkingPlan>[];
  for (final other in others) {
    final plan = withRidesAsIn(other.itinerary, [base]);
    final places = [
      for (final point in relatePlans(base, plan).joiningPoints)
        if ((limit == null || point.along <= limit) &&
            _reachable(base, point, now) &&
            _breakAfter(plan, point) == null)
          point,
    ];
    final start = PlanBreak.of(plan) == null
        ? _atTheStart(base, plan, now)
        : null;
    if (places.isEmpty && start == null) continue;
    // One place per ride: where both plans walk to the stop it leaves from,
    // it is met on getting off the ride before and again at that stop.
    final rides = <int>{};
    working.add(
      WorkingPlan(other, [
        for (final place in places.reversed)
          if (rides.add(place.rideIndex)) place,
        // On a ride both plans take there is nothing to switch to yet, so
        // it is only named where the plan can be boarded nowhere else.
        if (start != null &&
            (places.isEmpty || !_takes(base, start.ride)) &&
            rides.add(start.rideIndex))
          start,
      ], asItRuns: plan),
    );
  }
  working.sort(
    (a, b) =>
        a.places.first.ride.startTime.compareTo(b.places.first.ride.startTime),
  );
  return working;
}

/// Of [working], the plan that gets in first where [base] does, taken whole:
/// what the itinerary's head shows. [soonestArrival] goes by every way the
/// plans make together, and never gets in later. A plan ending somewhere
/// else makes no arrival there. Null when nothing still works.
WorkingPlan? soonestArriving(
  List<WorkingPlan> working, {
  required SavedTrip base,
}) {
  final arriving = [
    for (final option in working)
      if (!endsElsewhere(base, option.plan)) option,
  ];
  if (arriving.isEmpty) return null;
  return arriving.reduce(
    (a, b) => b.plan.arrivalTime.isBefore(a.plan.arrivalTime) ? b : a,
  );
}

/// A way through the trip that still works for the rider on the open one.
class WorkingWay {
  const WorkingWay(this.way, {required this.isFromStart});

  final TripWay way;

  /// Whether it is taken from its own start, which the rider has yet to
  /// leave, rather than from somewhere on the open journey.
  final bool isFromStart;

  DateTime get arrives => way.itinerary.endTime;

  /// Whether several plans together still make the arrival [open] had. A
  /// plan getting in at the same minute has a letter to say so by.
  bool keepsArrivalOf(Itinerary open) =>
      !way.isSaved && isSameMinute(arrives, open.endTime);

  /// When the rider sets off for it from the start of [open]: sooner than
  /// on [open] when it leaves there first. Boarded on the way only, it is
  /// [open] they set off on.
  DateTime leavesFrom(Itinerary open) {
    final own = way.itinerary.startTime;
    return isFromStart && own.isBefore(open.startTime) ? own : open.startTime;
  }
}

/// The ways of [trip] a rider on its open journey can still take, the ones
/// nobody saved too, by when they get in: with the S5 of Plan A cancelled,
/// Plan B's RE1 to the train both share, and Plan A on from it.
///
/// By the rules of [plansThatStillWork], which says where the plans among
/// them are boarded: from the start until it has left, or from any place the
/// rider still gets to on the open journey, and unbroken from there on. A
/// saved way comes before one that isn't and gets in at the same time.
List<WorkingWay> waysThatStillWork(TripWays trip, {required DateTime now}) {
  final open = trip.open;
  if (open == null) throw ArgumentError('No open journey to go on from.');
  final base = open.itinerary;
  final broken = PlanBreak.of(base);
  bool isReached(int along) => broken == null || along <= broken.along;
  final boardings = [
    for (final way in trip.all)
      if (way.isSaved && !identical(way, open))
        for (final point in relatePlans(base, way.itinerary).joiningPoints)
          if (isReached(point.along) && _reachable(base, point, now))
            point.ride,
  ];

  bool worksOnTheWay(TripWay way) {
    if (partingOf(open, way) case final parting?
        when isReached(parting.offOpen * 2 + 1) &&
            _worksFromParting(way, parting, now)) {
      return true;
    }
    final legs = way.itinerary.legs;
    return boardings.any((ride) {
      final at = legs.indexWhere((leg) => leg.isRide && isBoardedAs(leg, ride));
      return at >= 0 && PlanBreak.of(way.itinerary, boardedAt: at) == null;
    });
  }

  final working = [
    for (final way in trip.all)
      if (identical(way, open)) ...[
        if (broken == null) WorkingWay(way, isFromStart: true),
      ] else if (PlanBreak.of(way.itinerary) == null &&
          _atTheStart(base, way.itinerary, now) != null)
        WorkingWay(way, isFromStart: true)
      else if (worksOnTheWay(way))
        WorkingWay(way, isFromStart: false),
  ];
  // In [trip]'s order where they get in together: saved ones first.
  return [
    for (final (_, way)
        in [...working.indexed]..sort((a, b) {
          final by = a.$2.arrives.compareTo(b.$2.arrives);
          return by != 0 ? by : a.$1.compareTo(b.$1);
        }))
      way,
  ];
}

/// Whether a rider on the open journey of [trip] can still board [way] at
/// [place], one of the places it leaves the open journey at, and get through
/// from there.
bool isStillBoardable(
  TripWays trip,
  TripWay way,
  JoiningPoint place, {
  required DateTime now,
}) {
  final open = trip.open!;
  final (base, other) = (open.itinerary, way.itinerary);
  if (!place.onArrival) {
    return PlanBreak.of(other) == null && _atTheStart(base, other, now) != null;
  }
  final broken = PlanBreak.of(base);
  if (broken != null && place.along > broken.along) return false;
  if (partingOf(open, way) case final parting?
      when parting.at == place.rideIndex) {
    return _worksFromParting(way, parting, now);
  }
  return _reachable(base, place, now) && _breakAfter(other, place) == null;
}

/// Whether [way] works for a rider getting off the train it shares with
/// theirs: the change there, which it was planned with, and all after it.
bool _worksFromParting(TripWay way, Parting parting, DateTime now) =>
    _departure(parting.ride).isAfter(now) &&
    PlanBreak.of(way.itinerary, boardedAt: parting.off) == null;

/// Of the ways that still work, the one that gets in first where the open
/// journey of [trip] does: the arrival its rider can still make. A way
/// ending somewhere else makes no arrival there. Null when nothing still
/// works.
WorkingWay? soonestArrival(TripWays trip, {required DateTime now}) =>
    waysThatStillWork(
      trip,
      now: now,
    ).where((working) => working.way.endsWith(trip.open!)).firstOrNull;

/// The arrival still made by [working], put together from several plans, in
/// a sentence: "With Plan B to ICE 597, then Plan A, you arrive at 11:35."
/// Null for a way that is a plan: that one says so itself.
String? stillMadeMessage(WorkingWay? working) {
  if (working == null) return null;
  final words = wayInWords(working.way);
  if (words == null) return null;
  return 'With $words, you arrive at ${formatTime(working.arrives)}.';
}

/// Why [other] is not among [plansThatStillWork] for a rider on [base]:
/// "ICE 91 left at 09:55", "ICE 91 is cancelled". Its own break first, as
/// met from the latest place the rider can board it, then the ride where it
/// would have been boarded: from [base], or failing that from the start both
/// share.
String whyNoLongerWorks(
  Itinerary base,
  SavedTrip other, {
  required DateTime now,
}) {
  final plan = withRidesAsIn(other.itinerary, [base]);
  final points = relatePlans(base, plan).joiningPoints;
  final limit = PlanBreak.of(base)?.along;
  final before = [
    for (final point in points)
      if (limit == null || point.along <= limit) point,
  ];
  final boarded =
      before.where((point) => _reachable(base, point, now)).lastOrNull ??
      _atTheStart(base, plan, now) ??
      before.lastOrNull;
  final broken = boarded == null
      ? PlanBreak.of(plan)
      : _breakAfter(plan, boarded);
  if (broken != null) {
    if (broken.cancelled case final ride?) {
      return '${_rideName(ride)} is cancelled';
    }
    final station = shortStationName(broken.change!.placeName);
    return 'Its change at $station will likely be missed';
  }
  final fromTheStart = before.isEmpty
      ? _whyNotFromTheStart(base, plan, now)
      : null;
  if (fromTheStart != null) return fromTheStart;
  if (points.isEmpty) return 'It can’t be reached from this plan';
  // Every place before the break is out of reach, or there is none.
  final point = before.lastOrNull ?? points.first;
  final ride = point.ride;
  final leaves = _leaves(point);
  if (before.isNotEmpty && !leaves.isAfter(now)) {
    return '${_rideName(ride)} left at ${formatTime(leaves)}';
  }
  return 'You won’t get to ${point.boardingName} in time';
}

/// Where a rider yet to leave on [base] boards [other] instead: its first
/// ride, from the start both share. Null once either has left at [now], by
/// live times (a plan starting with a walk leaves when the walk does), or
/// when [other] starts somewhere else.
JoiningPoint? _atTheStart(Itinerary base, Itinerary other, DateTime now) {
  final baseRide = base.legs.indexWhere((leg) => leg.isRide);
  final rideIndex = other.legs.indexWhere((leg) => leg.isRide);
  if (baseRide < 0 || rideIndex < 0) return null;
  final hasLeft =
      !base.startTime.isAfter(now) && !base.legs[baseRide].cancelled;
  if (hasLeft || !other.startTime.isAfter(now)) return null;
  if (!_startSamePlace(base, other)) return null;
  return startPoint(
    openRide: baseRide,
    ride: other.legs[rideIndex],
    rideIndex: rideIndex,
  );
}

/// Why [other] can't be taken from the start it shares with [base]: its
/// first ride has left, or the time to walk to it has passed. Null when it
/// starts somewhere else, or when neither says why.
String? _whyNotFromTheStart(Itinerary base, Itinerary other, DateTime now) {
  final ride = other.legs.where((leg) => leg.isRide).firstOrNull;
  if (ride == null || !_startSamePlace(base, other)) return null;
  final leaves = _departure(ride);
  if (!leaves.isAfter(now)) {
    return '${_rideName(ride)} left at ${formatTime(leaves)}';
  }
  if (!base.startTime.isAfter(now)) return null;
  return 'You won’t get to ${shortStationName(ride.from.name)} in time';
}

/// Whether [other] starts at the same place as [base], as a trip's plans
/// are told apart by.
bool _startSamePlace(Itinerary base, Itinerary other) {
  final a = base.legs.firstOrNull;
  final b = other.legs.firstOrNull;
  if (a == null || b == null) return false;
  return coordinateDistanceInMeters(
        a.fromLat,
        a.fromLon,
        b.fromLat,
        b.fromLon,
      ) <=
      kSameStartMeters;
}

/// What breaks [other] for a rider boarding it at [point], or null when the
/// rest of it still works.
PlanBreak? _breakAfter(Itinerary other, JoiningPoint point) =>
    PlanBreak.of(other, boardedAt: point.rideIndex);

/// Whether [plan] takes [ride] too.
bool _takes(Itinerary plan, Leg ride) => plan.legs.any(
  (leg) => leg.isRide && GraphRide.keyOf(leg) == GraphRide.keyOf(ride),
);

/// Whether [point]'s ride is still to leave at [now], and the rider on
/// [base] gets to it.
bool _reachable(Itinerary base, JoiningPoint point, DateTime now) =>
    _leaves(point).isAfter(now) && _getsThereInTime(base, point);

/// Whether the rider on [base] is at [point]'s ride before it leaves, by
/// live times: off their own ride, and any walk to it done.
bool _getsThereInTime(Itinerary base, JoiningPoint point) {
  if (!point.onArrival) return true;
  final ride = base.legs[point.legIndex];
  final there = (ride.to.arrival ?? ride.endTime).add(point.walk);
  return !_leaves(point).isBefore(there);
}

DateTime _leaves(JoiningPoint point) => _departure(point.ride);

DateTime _departure(Leg ride) => ride.from.departure ?? ride.startTime;

/// Until this long before a trip's first departure, getting another way
/// means searching the trip again; from then on, from where the rider is.
const Duration kRecoverFromHereBefore = Duration(minutes: 45);

/// Whether the way out of a broken plan starts from where the rider is
/// (they are on their way, or about to be) rather than from the trip's
/// start at its time: a cancellation known the evening before is a new
/// search for the morning, not one from wherever the rider is tonight.
bool recoversFromHere(DateTime firstDeparture, DateTime now) =>
    !now.isBefore(firstDeparture.subtract(kRecoverFromHereBefore));

String _rideName(Leg leg) =>
    leg.displayName ?? leg.routeShortName ?? 'the ride';

/// How late [ride] gets in, in whole minutes; 0 when on time or early.
int _minutesLate(Leg ride) {
  final scheduled = ride.scheduledEndTime ?? ride.to.scheduledArrival;
  if (scheduled == null) return 0;
  final late = (ride.to.arrival ?? ride.endTime).difference(scheduled);
  return late.isNegative ? 0 : late.inMinutes;
}

String _sentence(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// What broke, in one sentence: "S5 is 6 min late: you'll likely miss
/// ICE 597 at Berlin Hbf." or "ICE 373 is cancelled." Once the onward
/// ride has left by [now], when each came and went ("ICE 597 left Berlin
/// Hbf at 10:02, S5 got in at 10:05."), since whether the rider made it
/// anyway is beyond the app; with a ride name too long for that, "You most
/// likely missed the change at Berlin Hbf."
String breakMessage(PlanBreak broken, {required DateTime now}) {
  if (broken.cancelled case final ride?) {
    return '${_rideName(ride)} is cancelled.';
  }
  final change = broken.change!;
  final onward = change.departing;
  final station = shortStationName(change.placeName);
  if (change.hasLeftBy(now)) {
    return changeGoneMessage(change, now: now, station: station) ??
        'You most likely missed the change at $station.';
  }
  final what = onward == null
      ? 'the change at $station'
      : '${_rideName(onward)} at $station';
  final miss = 'you’ll likely miss $what.';
  final arriving = change.arriving;
  final late = arriving == null ? 0 : _minutesLate(arriving);
  if (late == 0) return _sentence(miss);
  return '${_rideName(arriving!)} is $late min late: $miss';
}

/// A change at risk, in one sentence: "S5 is 1 min late: 2 min left to
/// change at Berlin Hbf, Track 16 to Track 4."
String atRiskMessage(Changeover change) {
  final gap = change.gap ?? Duration.zero;
  final left = gap.isNegative ? 0 : gap.inMinutes;
  final station = shortStationName(change.placeName);
  final from = change.arriving?.to.track;
  final to = change.departing?.from.track;
  final tracks = from != null && to != null ? ', Track $from to Track $to' : '';
  final text = '$left min left to change at $station$tracks.';
  final arriving = change.arriving;
  final late = arriving == null ? 0 : _minutesLate(arriving);
  if (late == 0) return _sentence(text);
  return '${_rideName(arriving!)} is $late min late: $text';
}

/// Where and when a plan can be boarded: "Berlin Hbf 09:55 · Track 3".
String boardingText(JoiningPoint place) =>
    '${place.boardingName} ${boardingTime(place)}';

/// The other places [option] can be boarded, for a quieter line under its
/// first: "or from Alexanderplatz 10:33". Null when there is only one.
String? alsoBoardedText(WorkingPlan option) {
  final rest = option.places.skip(1);
  if (rest.isEmpty) return null;
  final places = [
    for (final place in rest)
      '${place.boardingName} ${formatTime(_leaves(place))}',
  ];
  return 'or from ${places.join(', ')}';
}

/// When and from which track a plan can be boarded, for a line that
/// already names the station: "09:55 · Track 3".
String boardingTime(JoiningPoint place) {
  final ride = place.ride;
  final track = ride.from.track;
  final time = formatTime(_leaves(place));
  return '$time${track == null ? '' : ' · Track $track'}';
}

/// The plan of [others] that parts from [base] at the change [base]'s leg
/// [arrivingLegIndex] arrives at, for when that change is missed, with
/// where it is boarded there; null when none does, when the rider gets in
/// too late to walk to its ride, or when it breaks itself from there on.
WorkingPlan? planIfMissed(
  Itinerary base,
  Iterable<SavedTrip> others,
  int arrivingLegIndex,
) {
  for (final other in others) {
    final plan = withRidesAsIn(other.itinerary, [base]);
    final relation = relatePlans(base, plan);
    if (relation.role != PlanRole.missedChange) continue;
    final point = relation.branchPoint;
    if (point == null || point.legIndex != arrivingLegIndex) continue;
    if (!point.onArrival || !_getsThereInTime(base, point)) continue;
    if (_breakAfter(plan, point) != null) continue;
    return WorkingPlan(other, [point], asItRuns: plan);
  }
  return null;
}
