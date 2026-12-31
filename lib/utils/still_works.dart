import 'dart:math' as math;

import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'changeover.dart';
import 'duration_formatter.dart';
import 'geo_utils.dart';
import 'itinerary_leg_utils.dart';
import 'journey_graph.dart' show GraphRide;
import 'leg_notices.dart';
import 'one_train.dart' show getOffTogether;
import 'station_names.dart';
import 'time_utils.dart';
import 'trip_plan_relations.dart';
import 'trip_plan_summary.dart';
import 'trip_ways.dart';
import 'walk_target.dart';
import 'walk_times.dart';

/// Where a plan breaks: the first change likely missed, or the first ride
/// cancelled, whichever comes first; before either, the first service, where
/// setting off as planned is too late for it. Worked out from live data and the
/// clock.
class PlanBreak {
  const PlanBreak._({required this.along, this.change, this.cancelled});

  /// How far along the plan the rider still gets, as [JoiningPoint.along]
  /// counts: to the change's station on the ride arriving there, or to the
  /// cancelled ride's boarding station. Nowhere along it, below 0, for a rider
  /// too late for the first service.
  final int along;

  /// The change likely missed, when that is the break; [settingOff] is one too.
  final Changeover? change;

  /// The way to the first service, when that is the break: the rider is
  /// somewhere on it, or at the stop.
  SettingOff? get settingOff => switch (change) {
    final SettingOff way => way,
    _ => null,
  };

  /// The cancelled ride, when that is the break.
  final Leg? cancelled;

  /// [itinerary]'s break, or null while it still works.
  ///
  /// With [boardedAt], only what a rider boarding the ride at that leg has
  /// ahead of them: neither the rides before it nor the change to it.
  ///
  /// Neither the change to a ride of [takenAnyway] is one, nor any before it:
  /// the rider said they get it all the same. One that doesn't run nobody gets,
  /// whatever they get after it.
  ///
  /// With [now], for the journey the rider is on, also whether they are too
  /// late for its first service. Not for another way they could board: whether
  /// that can still be reached goes by where they come from.
  static PlanBreak? of(
    Itinerary itinerary, {
    DateTime? now,
    int boardedAt = 0,
    Set<String> takenAnyway = const {},
  }) {
    final legs = itinerary.legs;
    final caught = math.max(boardedAt, lastCaught(itinerary, takenAnyway));
    int arrivingAt(Changeover change) =>
        change.arriving == null ? -1 : legs.indexOf(change.arriving!);
    final missed = changeoversOf(
      buildDisplayLegs(legs),
    ).where((c) => c.isMissed && arrivingAt(c) >= caught).firstOrNull;
    final missedAlong = missed == null ? null : arrivingAt(missed) * 2 + 1;
    final cancelledAt = legs.indexWhere(
      (leg) => leg.isRide && leg.cancelled,
      boardedAt,
    );
    final settingOff = now == null ? null : SettingOff.of(legs, now: now);
    if (settingOff != null && settingOff.isMissed) {
      final first = legs.indexOf(settingOff.departing!);
      // Nobody is late for a ride that doesn't run.
      if (first > caught && (cancelledAt < 0 || first < cancelledAt)) {
        return PlanBreak._(along: -1, change: settingOff);
      }
    }
    final cancelledAlong = cancelledAt < 0 ? null : cancelledAt * 2;
    if (missedAlong == null && cancelledAlong == null) return null;
    if (cancelledAlong != null &&
        (missedAlong == null || cancelledAlong < missedAlong)) {
      return PlanBreak._(along: cancelledAlong, cancelled: legs[cancelledAt]);
    }
    return PlanBreak._(along: missedAlong!, change: missed);
  }

  /// The last leg of [itinerary] that is a ride of [takenAnyway] and runs, by
  /// its index; -1 without one.
  static int lastCaught(Itinerary itinerary, Set<String> takenAnyway) =>
      itinerary.legs.lastIndexWhere(
        (leg) =>
            !leg.isStreet &&
            !leg.cancelled &&
            (takenAnyway.contains(nameOfRide(leg)) ||
                takenAnyway.contains(leg.knownAs?.tripId)),
      );

  /// [way]'s, as the riders of its plans see it.
  static PlanBreak? ofWay(TripWay way, {DateTime? now, int boardedAt = 0}) =>
      of(
        way.itinerary,
        now: now,
        boardedAt: boardedAt,
        takenAnyway: way.takenAnyway,
      );
}

/// A plan that still works for a rider on a broken one, and every place
/// they can still board it, latest first. One the clock is past, on a train
/// that ran, is none of them.
class WorkingPlan {
  const WorkingPlan(this.plan, this.places);

  final SavedTrip plan;
  final List<JoiningPoint> places;
}

/// The plans of [trip] a rider on its open journey can still switch to, by when
/// their latest boarding leaves.
///
/// A plan counts when one of its places to board it is still reachable: at or
/// before the break (past it the rider never gets there), and its ride leaving
/// after the rider gets there, with any walk to it, and after [now], by live
/// times. From there on the plan must not break itself; what is wrong before is
/// no matter to a rider who comes on the open journey. Nor does a place count
/// that this has left by its times.
///
/// Until its first ride leaves, the rider is still at its start, and a plan
/// whose own can be reached from there counts too, whether it leaves before or
/// after. Where the open journey has no ride, or its first is cancelled, it
/// never leaves. A plan without any ride can always be taken.
///
/// Too late for the first ride of the open journey, what counts is
/// [isOpenPastFirstRide].
List<WorkingPlan> plansThatStillWork(TripWays trip, {required DateTime now}) {
  final open = trip.open!;
  final base = open.itinerary;
  final missedFirst = PlanBreak.ofWay(open, now: now)?.settingOff;
  final working = <WorkingPlan>[];
  for (final way in trip.all) {
    final plan = way.plan;
    if (plan == null || identical(way, open)) continue;
    if (missedFirst != null) {
      final thereAt = missedFirst.thereAt;
      if (!isOpenPastFirstRide(trip, way, thereAt: thereAt, now: now)) continue;
      working.add(WorkingPlan(plan, [_startOf(way.itinerary, base)]));
      continue;
    }
    final places = _placesStillOpen(open, way, now);
    final start = PlanBreak.ofWay(way) == null
        ? _atTheStart(base, way.itinerary, now)
        : null;
    if (places.isEmpty && start == null) continue;
    // One place per ride: where both plans walk to the stop it leaves from,
    // it is met on getting off the ride before and again at that stop.
    final rides = <int>{};
    working.add(
      WorkingPlan(plan, [
        for (final place in places.reversed)
          if (rides.add(place.rideIndex)) place,
        // On a ride both plans take there is nothing to switch to yet, so
        // it is only named where the plan can be boarded nowhere else.
        if (start != null &&
            (places.isEmpty ||
                start.leavesAnyTime ||
                !_takes(base, start.ride)) &&
            rides.add(start.rideIndex))
          start,
      ]),
    );
  }
  working.sort(
    (a, b) => _leaves(a.places.first).compareTo(_leaves(b.places.first)),
  );
  return working;
}

/// A way through the trip that still works for the rider on the open one.
class WorkingWay {
  WorkingWay(
    this.way, {
    required this.isFromStart,
    this.isStartBehind = false,
    Itinerary? itinerary,
  }) : itinerary = itinerary ?? way.itinerary;

  final TripWay way;

  /// The journey as it can still be made: a way without a ride goes when the
  /// rider does.
  final Itinerary itinerary;

  /// Whether it is taken from its own start, which the rider has yet to
  /// leave, rather than from somewhere on the open journey.
  final bool isFromStart;

  /// It is taken from a start the open journey has left by its times: one with
  /// no ride to miss, or where setting off as planned is too late for their first.
  /// Open to them all the same, but no way on from where that leads them.
  final bool isStartBehind;

  DateTime get arrives => itinerary.endTime;

  /// Whether several plans together still make the arrival [open] had. A
  /// plan getting in at the same minute has a letter to say so by.
  bool keepsArrivalOf(Itinerary open) =>
      !way.isSaved && isSameMinute(arrives, open.endTime);
}

/// The ways of [trip] a rider on its open journey can still take, the ones
/// nobody saved too, by when they get in: with the S5 of Plan A cancelled,
/// Plan B's RE1 to the train both share, and Plan A on from it.
///
/// By the rules of [plansThatStillWork], which says where the plans among
/// them are boarded: from the start until it has left, or from any place the
/// rider still gets to on the open journey, and unbroken from there on. A
/// saved way comes before one that isn't and gets in at the same time.
///
/// A rider too late for the first ride can take whatever else leaves there, and
/// nothing further on along the journey that starts with it.
List<WorkingWay> waysThatStillWork(TripWays trip, {required DateTime now}) {
  final open = trip.open;
  if (open == null) throw ArgumentError('No open journey to go on from.');
  final base = open.itinerary;
  final broken = PlanBreak.ofWay(open, now: now);
  if (broken?.settingOff case final missed?) {
    return _soonestFirst([
      for (final way in trip.all)
        if (isOpenPastFirstRide(trip, way, thereAt: missed.thereAt, now: now))
          WorkingWay(
            way,
            isFromStart: true,
            isStartBehind: !isBoardableAtFirstStop(
              trip,
              way,
              thereAt: missed.thereAt,
              now: now,
            ),
            itinerary: setOffBy(way.itinerary, now: now),
          ),
    ]);
  }
  final places = {
    for (final way in trip.all)
      if (way.plan case final plan? when !identical(way, open))
        plan.id: _placesStillOpen(open, way, now),
  };
  final boardings = [
    for (final point in places.values.expand((points) => points))
      if (!point.leavesAnyTime) point.ride,
  ];

  bool worksOnTheWay(TripWay way) {
    if (way.plan case final plan?) return places[plan.id]!.isNotEmpty;
    if (partingOf(open, way) case final parting?
        when canPartAt(open, way, parting, now: now)) {
      return true;
    }
    if (ownEndOf(open, way) case final end?
        when canEndAlone(open, way, end, now: now)) {
      return true;
    }
    final legs = way.itinerary.legs;
    return boardings.any((ride) {
      final at = legs.indexWhere((leg) => leg.isRide && isBoardedAs(leg, ride));
      return at >= 0 && PlanBreak.ofWay(way, boardedAt: at) == null;
    });
  }

  return _soonestFirst([
    for (final way in trip.all)
      if (identical(way, open)) ...[
        if (broken == null) WorkingWay(way, isFromStart: true),
      ] else if (PlanBreak.ofWay(way) == null &&
          _atTheStart(base, way.itinerary, now) != null)
        WorkingWay(
          way,
          isFromStart: true,
          isStartBehind: _hasLeftStart(base, now),
          itinerary: setOffBy(way.itinerary, now: now),
        )
      else if (worksOnTheWay(way))
        WorkingWay(way, isFromStart: false),
  ]);
}

/// [ways], of a trip in its order, by when they get in; in that order where
/// they do together: saved ones first.
List<WorkingWay> _soonestFirst(List<WorkingWay> ways) => [
  for (final (_, way)
      in [...ways.indexed]..sort((a, b) {
        final by = a.$2.arrives.compareTo(b.$2.arrives);
        return by != 0 ? by : a.$1.compareTo(b.$1);
      }))
    way,
];

/// Every place a rider on [open] could board [way], earliest first: also where
/// [way] gets off a train both take somewhere else than [open] does.
List<JoiningPoint> _placesTo(TripWay open, TripWay way) {
  final points = relatePlans(open.itinerary, way.itinerary).joiningPoints;
  final parts = partingOf(open, way);
  final last = sharedLastOf(open, way);
  final fromShared = [
    for (final parting in partingsOf(open, way))
      (partingPlace(open, way, parting), parting.at == parts?.at),
    // The very same trains can lead to two ends.
    if (last != null)
      (
        ownEndPlace(open.itinerary, way.itinerary, last),
        ownEndOf(open, way) != null,
      ),
  ];
  return [
    ...points,
    for (final (place, partsHere) in fromShared)
      if (partsHere || _isElsewhere(open, place))
        if (!points.any((it) => it.rideIndex == place.rideIndex)) place,
  ]..sort((a, b) => a.along.compareTo(b.along));
}

/// Whether [place] is where another way gets off a train both take, and [open]
/// doesn't.
bool _isElsewhere(TripWay open, JoiningPoint place) =>
    place.onArrival &&
    !isOneStation(open.itinerary.legs[place.legIndex].to, place.station);

/// Of those, where they still can at [now], and get through from there: what
/// both Saved trips and the itinerary go by.
List<JoiningPoint> _placesStillOpen(TripWay open, TripWay way, DateTime now) =>
    [
      for (final place in _placesTo(open, way))
        if (_canBoard(open, way, place, now)) place,
    ];

/// Whether a rider on [base], [broken] there, still gets to [point] at [now].
bool _isOnTheWay(
  Itinerary base,
  JoiningPoint point,
  PlanBreak? broken,
  DateTime now,
) {
  if (point.onArrival) return _getsOff(base, point.legIndex, broken, now);
  return (broken == null || point.along <= broken.along) &&
      !_hasLeft(base.legs[point.legIndex], now);
}

/// Whether a rider on [base] still gets off its ride [leg] for another way on.
/// Once [base] is [broken] further on, not where the clock is past that, on a
/// ride from there that runs: the way out is then from where that leads.
bool _getsOff(Itinerary base, int leg, PlanBreak? broken, DateTime now) =>
    broken == null ||
    leg * 2 + 1 <= broken.along &&
        _rideAwayFrom(base, leg, broken, now) == null;

/// The ride of [base] that has left the place after its ride [leg] by [now],
/// this side of where it is [broken].
Leg? _rideAwayFrom(Itinerary base, int leg, PlanBreak broken, DateTime now) =>
    base.legs
        .take(broken.along ~/ 2 + 1)
        .skip(leg + 1)
        .where((ride) => ride.isRide && _hasLeft(ride, now))
        .firstOrNull;

/// Whether [ride] has left by [now], as one that doesn't run never does.
bool _hasLeft(Leg ride, DateTime now) =>
    !ride.cancelled && !_departure(ride).isAfter(now);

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
  if (PlanBreak.ofWay(open, now: now)?.settingOff case final missed?) {
    return !place.onArrival &&
        isOpenPastFirstRide(trip, way, thereAt: missed.thereAt, now: now);
  }
  return !place.onArrival &&
          PlanBreak.ofWay(way) == null &&
          _atTheStart(open.itinerary, way.itinerary, now) != null ||
      _canBoard(open, way, place, now);
}

/// [isStillBoardable] on the way, not from a start of [way]'s own.
bool _canBoard(TripWay open, TripWay way, JoiningPoint place, DateTime now) {
  if (place.leavesAnyTime && place.onArrival) {
    final end = (offOpen: place.legIndex, off: place.rideIndex);
    return canEndAlone(open, way, end, now: now);
  }
  final partings = [
    ?partingOf(open, way),
    if (_isElsewhere(open, place)) ...partingsOf(open, way),
  ];
  for (final parting in partings) {
    if (parting.at == place.rideIndex) {
      return canPartAt(open, way, parting, now: now);
    }
  }
  final base = open.itinerary;
  return _isOnTheWay(base, place, PlanBreak.ofWay(open, now: now), now) &&
      _isBoardedOn(base, place) &&
      _reachable(base, place, now) &&
      PlanBreak.ofWay(way, boardedAt: place.rideIndex) == null;
}

/// Whether [place] is a station of [base]: the start of another way may be a
/// stop of its own.
bool _isBoardedOn(Itinerary base, JoiningPoint place) =>
    place.onArrival ||
    isOneStation(base.legs[place.legIndex].from, place.ride.from);

/// Whether a rider on [open] can leave it for [way] at [parting], and get
/// through from there.
bool canPartAt(
  TripWay open,
  TripWay way,
  Parting parting, {
  required DateTime now,
}) =>
    _getsOff(
      open.itinerary,
      parting.offOpen,
      PlanBreak.ofWay(open, now: now),
      now,
    ) &&
    _worksFromParting(way, parting, now);

/// Whether a rider on [open] can go on by the rest of [way] from [end], the
/// last train of it. Past where that gets off, on a train that leads further,
/// they can't.
bool canEndAlone(
  TripWay open,
  TripWay way,
  ({int offOpen, int off}) end, {
  required DateTime now,
}) {
  final base = open.itinerary;
  final own = base.legs[end.offOpen];
  final ride = way.itinerary.legs[end.off];
  return _getsOff(base, end.offOpen, PlanBreak.ofWay(open, now: now), now) &&
      (getOffTogether(own, ride) || _arrival(ride).isAfter(now)) &&
      PlanBreak.ofWay(way, boardedAt: end.off) == null;
}

/// Whether [way] works for a rider getting off the train it shares with
/// theirs: the change there, which it was planned with, and all after it.
bool _worksFromParting(TripWay way, Parting parting, DateTime now) =>
    _departure(parting.ride).isAfter(now) &&
    PlanBreak.ofWay(way, boardedAt: parting.off) == null;

/// Of the ways that still work, the one that gets in first where the open
/// journey of [trip] does: the arrival its rider can still make. A way
/// ending somewhere else makes no arrival there. Null when nothing still
/// works.
WorkingWay? soonestArrival(TripWays trip, {required DateTime now}) =>
    waysThatStillWork(trip, now: now)
        .where((it) => !it.isStartBehind && it.way.endsWith(trip.open!))
        .firstOrNull;

/// The arrival still made by [working], put together from several plans, in
/// a sentence: "With Plan B to ICE 597, then Plan A, you arrive at 11:35."
/// Null for a way that is a plan: that one says so itself.
String? stillMadeMessage(WorkingWay? working) {
  if (working == null) return null;
  final words = wayInWords(working.way);
  if (words == null) return null;
  final arrives = formatTime(working.arrives, tz: working.way.itinerary.endTz);
  return 'With $words, you arrive at $arrives.';
}

/// Why [other], a plan of [trip], is not among [plansThatStillWork]: "ICE 91
/// left at 09:55", "ICE 91 is cancelled". Its own break first, as met from the
/// latest place the rider can board it, then the ride where it would have been
/// boarded: from the open journey, or failing that from the start both share.
String whyNoLongerWorks(
  TripWays trip,
  SavedTrip other, {
  required DateTime now,
}) {
  final open = trip.open!;
  final way = trip.all.firstWhere((way) => way.plan?.id == other.id);
  final (base, plan) = (open.itinerary, way.itinerary);
  final points = _placesTo(open, way);
  final baseBreak = PlanBreak.ofWay(open, now: now);
  final before = [
    for (final point in points)
      if (baseBreak == null || point.along <= baseBreak.along) point,
  ];
  final boarded =
      before
          .where(
            (point) =>
                _isOnTheWay(base, point, baseBreak, now) &&
                _reachable(base, point, now),
          )
          .lastOrNull ??
      _atTheStart(base, plan, now) ??
      before.lastOrNull;
  final broken = PlanBreak.ofWay(way, boardedAt: boarded?.rideIndex ?? 0);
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
  if (before.isNotEmpty && !point.leavesAnyTime && !leaves.isAfter(now)) {
    return '${_rideName(ride)} left at '
        '${formatTime(leaves, tz: ride.from.tz)}';
  }
  final away = !before.contains(point)
      ? null
      : !point.onArrival
      ? base.legs[point.legIndex]
      : baseBreak == null
      ? null
      : _rideAwayFrom(base, point.legIndex, baseBreak, now);
  if (away != null && _hasLeft(away, now)) {
    return '${_rideName(away)} left ${point.stationName} at '
        '${formatTime(_departure(away), tz: away.from.tz)}';
  }
  return 'You won’t get to ${point.boardingName} in time';
}

/// Where a rider yet to leave on [base] boards [other] instead: its first
/// ride, from the start both share. Null once [base] has left at [now], or
/// that ride can't be reached any more, by live times, or when [other] starts
/// somewhere else. One without a ride is always there to take.
JoiningPoint? _atTheStart(Itinerary base, Itinerary other, DateTime now) {
  if (!_startSamePlace(base, other)) return null;
  if (_firstRide(other) < 0) return startOnItsOwn(other);
  if (_hasLeftStart(base, now) || !canSetOffFor(other, now: now)) return null;
  return _startOf(other, base);
}

/// Where [other] is boarded by a rider on [base] who has got on nothing yet.
JoiningPoint _startOf(Itinerary other, Itinerary base) {
  final rideIndex = _firstRide(other);
  if (rideIndex < 0) return startOnItsOwn(other);
  return startPoint(
    openRide: math.max(0, _firstRide(base)),
    ride: other.legs[rideIndex],
    rideIndex: rideIndex,
  );
}

int _firstRide(Itinerary journey) =>
    journey.legs.indexWhere((leg) => leg.isRide);

/// Whether [base] has left its start by [now]: with its first ride. That the
/// clock is past the walk to it says nothing of the rider.
bool _hasLeftStart(Itinerary base, DateTime now) {
  final at = _firstRide(base);
  return at >= 0 && _hasLeft(base.legs[at], now);
}

/// Whether the first ride of [journey] can still be reached by whoever leaves
/// for it at [now], in the minute the clock shows. One without a ride leaves
/// when they do.
bool canSetOffFor(Itinerary journey, {required DateTime now}) {
  final at = _firstRide(journey);
  if (at < 0) return true;
  final leaves = _departure(journey.legs[at]);
  final there = minuteOf(now).add(ownWay(journey.legs.take(at)));
  return leaves.isAfter(now) && !there.isAfter(leaves);
}

/// Whether [way] can be taken whole from the start it shares with [base], a
/// rider of which has set off and won't get its first ride.
bool canStartInstead(Itinerary base, TripWay way, {required DateTime now}) {
  final missed = base.legs[_firstRide(base)];
  final first = way.rides.firstOrNull;
  return _startSamePlace(base, way.itinerary) &&
      canSetOffFor(way.itinerary, now: now) &&
      (first == null ||
          GraphRide.trainOf(first) != GraphRide.trainOf(missed)) &&
      PlanBreak.ofWay(way) == null;
}

/// Whether a rider at the first stop of [trip]'s open journey from [thereAt] on
/// gets on [way]'s first ride there, another than theirs, and through from it.
bool isBoardableAtFirstStop(
  TripWays trip,
  TripWay way, {
  required DateTime thereAt,
  required DateTime now,
}) {
  final (missed, ride) = (trip.open!.rides.firstOrNull, way.rides.firstOrNull);
  if (missed == null || ride == null) return false;
  if (GraphRide.trainOf(missed) == GraphRide.trainOf(ride)) return false;
  if (WalkTarget.between(missed.from, ride.from) is AnotherStation) {
    return false;
  }
  final leaves = ride.from.departure ?? ride.startTime;
  return leaves.isAfter(now) &&
      !leaves.isBefore(thereAt) &&
      PlanBreak.ofWay(way) == null;
}

/// Whether a rider who won't get the first ride of [trip]'s open journey, at
/// its first stop from [thereAt] on, can still take [way]: from there, or whole
/// from the start. The app can't know which of the two they are at.
bool isOpenPastFirstRide(
  TripWays trip,
  TripWay way, {
  required DateTime thereAt,
  required DateTime now,
}) =>
    isBoardableAtFirstStop(trip, way, thereAt: thereAt, now: now) ||
    canStartInstead(trip.open!.itinerary, way, now: now);

/// Why [other] can't be taken from the start it shares with [base]: its
/// first ride has left, or the time to walk to it has passed. Null when it
/// starts somewhere else, or when neither says why.
String? _whyNotFromTheStart(Itinerary base, Itinerary other, DateTime now) {
  final ride = other.legs.where((leg) => leg.isRide).firstOrNull;
  if (ride == null || !_startSamePlace(base, other)) return null;
  final leaves = _departure(ride);
  if (!leaves.isAfter(now)) {
    return '${_rideName(ride)} left at '
        '${formatTime(leaves, tz: ride.from.tz)}';
  }
  if (_hasLeftStart(base, now)) return null;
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

/// What breaks [saved], which now runs as [plan], for a rider boarding it at
/// [point], or null when the rest of it still works.
PlanBreak? _breakAfter(Itinerary plan, JoiningPoint point, SavedTrip saved) =>
    PlanBreak.of(
      plan,
      boardedAt: point.rideIndex,
      takenAnyway: saved.ridesTakenAnyway,
    );

/// Whether [plan] takes [ride] too.
bool _takes(Itinerary plan, Leg ride) => plan.legs.any(
  (leg) => leg.isRide && GraphRide.stretchOf(leg) == GraphRide.stretchOf(ride),
);

/// Whether [point]'s ride is still to leave at [now], and the rider on
/// [base] gets to it.
bool _reachable(Itinerary base, JoiningPoint point, DateTime now) =>
    point.leavesAnyTime ||
    _leaves(point).isAfter(now) && _getsThereInTime(base, point);

/// Whether the rider on [base] is at [point]'s ride before it leaves, by
/// live times: off their own ride, and any walk to it done.
bool _getsThereInTime(Itinerary base, JoiningPoint point) {
  if (!point.onArrival) return true;
  final ride = base.legs[point.legIndex];
  final there = _arrival(ride).add(point.walk);
  return !_leaves(point).isBefore(there);
}

DateTime _leaves(JoiningPoint point) => point.leavesAnyTime && point.onArrival
    ? _arrival(point.ride)
    : _departure(point.ride);

DateTime _departure(Leg ride) => ride.from.departure ?? ride.startTime;
DateTime _arrival(Leg ride) => ride.to.arrival ?? ride.endTime;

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
  if (change is SettingOff && change.hasLeftBy(now)) {
    return 'You most likely missed ${_rideName(onward!)} at $station.';
  }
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
/// change at Berlin Hbf, Track 16 to Track 4." On the way to the first ride:
/// "4 min left to get to Alexanderplatz."
String atRiskMessage(Changeover change) {
  final gap = change.gap ?? Duration.zero;
  final left = gap.isNegative ? 0 : gap.inMinutes;
  final station = shortStationName(change.placeName);
  if (change is SettingOff) return '$left min left to get to $station.';
  final from = change.arriving?.to.track;
  final to = change.departing?.from.track;
  final tracks = from != null && to != null ? ', Track $from to Track $to' : '';
  final text = '$left min left to change at $station$tracks.';
  final arriving = change.arriving;
  final late = arriving == null ? 0 : _minutesLate(arriving);
  if (late == 0) return _sentence(text);
  return '${_rideName(arriving!)} is $late min late: $text';
}

/// Where and when a plan can be boarded: "Berlin Hbf 09:55 · Track 3". Where
/// it has no ride any more, how long it takes from there: "Leipzig Hbf, 12 min
/// walk", of a whole plan "12 min walk".
String boardingText(JoiningPoint place) => place.leavesAnyTime
    ? [
        if (place.onArrival) place.boardingName,
        if (place.onItsOwn.isNotEmpty) _ownWayWords(place.onItsOwn),
      ].join(', ')
    : '${place.boardingName} ${boardingTime(place)}';

String _ownWayWords(List<Leg> legs) {
  final minutes = wayMinutes(ownWay(legs));
  final wheels = legs.where((leg) => leg.isOnWheels).firstOrNull;
  final how = switch (wheels?.transitMode) {
    null when wheels == null => 'walk',
    TransitMode.bike => 'by bike',
    TransitMode.car => 'by car',
    _ => 'on the way',
  };
  return '$minutes min $how';
}

/// The other places [option] can be boarded, for a quieter line under its
/// first: "or from Alexanderplatz 10:33". Null when there is only one.
String? alsoBoardedText(WorkingPlan option) {
  final rest = option.places.skip(1);
  if (rest.isEmpty) return null;
  final places = [
    for (final place in rest)
      place.leavesAnyTime
          ? boardingText(place)
          : '${place.boardingName} '
                '${formatTime(_leaves(place), tz: place.ride.from.tz)}',
  ];
  return 'or from ${places.join(', ')}';
}

/// When and from which track a plan can be boarded, for a line that
/// already names the station: "09:55 · Track 3".
String boardingTime(JoiningPoint place) {
  final ride = place.ride;
  final track = ride.from.track;
  final time = formatTime(_leaves(place), tz: ride.from.tz);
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
    final alone = relation.joiningPoints
        .where((it) => it.leavesAnyTime && it.legIndex == arrivingLegIndex)
        .firstOrNull;
    if (alone != null && _breakAfter(plan, alone, other) == null) {
      return WorkingPlan(other, [alone]);
    }
    if (relation.role != PlanRole.missedChange) continue;
    final point = relation.branchPoint;
    if (point == null || point.legIndex != arrivingLegIndex) continue;
    if (!point.onArrival || !_getsThereInTime(base, point)) continue;
    if (_breakAfter(plan, point, other) != null) continue;
    return WorkingPlan(other, [point]);
  }
  return null;
}
