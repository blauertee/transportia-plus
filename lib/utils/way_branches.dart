import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'changeover.dart';
import 'itinerary_leg_utils.dart';
import 'journey_graph.dart' show GraphRide, GraphStation;
import 'station_names.dart';
import 'still_works.dart';
import 'trip_plan_relations.dart';
import 'trip_ways.dart';

/// The other ways off an open journey, each at the place where the rider
/// would take it: what the itinerary draws as short branches.
///
/// There is a choice at the start, and wherever another way gets off a train
/// the open journey takes too. A plan sharing no train is a trip of its own
/// and no branch, except at a change that is tight or missed: standing
/// there, its ride is a way on.

/// Another way, where it leaves the open journey.
class WayBranch {
  const WayBranch._({
    required this.place,
    required this.way,
    required this.plans,
    required this.backOn,
    required this.later,
    required this.isWorking,
    required this.needsMissedChange,
  });

  /// Where on the open journey it is taken, and what is boarded there:
  /// `ride`, at `boardingName`, `walk` from where the rider gets off. At the
  /// start `onArrival` is false.
  final JoiningPoint place;

  /// The whole journey with that stretch swapped, to open on a tap. For
  /// [needsMissedChange] the plan itself, which comes to the place another
  /// way.
  final TripWay way;

  /// The plans riding what is boarded here, in the trip's order. [way] may
  /// still be one nobody saved.
  final List<SavedTrip> plans;

  /// The later ride of the open journey it gets back on, as the open journey
  /// has it. Null when it goes its own way to the end.
  final Leg? backOn;

  /// When it gets in.
  DateTime get arrival => way.itinerary.endTime;

  /// How much later than the open journey that is; negative when sooner.
  /// Null when it ends somewhere else.
  final Duration? later;

  /// Whether it can still be taken, by live times.
  final bool isWorking;

  /// It is here only because the change is tight or missed: it shares no
  /// train up to here, so the walk to its ride is not known.
  final bool needsMissedChange;

  Leg get ride => place.ride;
}

/// Every branch off the open journey of [trip], by where it is taken and
/// there by when it leaves, the soonest first.
///
/// Ways that board the same train at a place are one branch, however they go
/// on from it. Of those, it is the one still working, then the one that gets
/// in first; one that gets back on the open journey stays on it.
List<WayBranch> branchesOf(TripWays trip, {required DateTime now}) {
  final open = trip.open;
  if (open == null) throw ArgumentError('No open journey to branch off.');
  final found = <String, List<_Candidate>>{};
  for (final way in trip.all) {
    final candidate = _leaving(trip, way, now);
    if (candidate == null) continue;
    found.putIfAbsent(candidate.key, () => []).add(candidate);
  }
  final branches = [
    for (final candidates in found.values)
      _branch(trip, _best(open, candidates), needsMissedChange: false),
  ];
  for (final candidate in _atTightChanges(trip, now)) {
    if (found.containsKey(candidate.key)) continue;
    found[candidate.key] = [candidate];
    branches.add(_branch(trip, candidate, needsMissedChange: true));
  }
  return branches..sort((a, b) {
    final by = a.place.along.compareTo(b.place.along);
    return by != 0 ? by : a.ride.startTime.compareTo(b.ride.startTime);
  });
}

/// A way off the open journey at [place], before those boarding the same
/// train there become one branch.
class _Candidate {
  const _Candidate(
    this.way,
    this.place, {
    required this.backOn,
    required this.isWorking,
  });

  final TripWay way;
  final JoiningPoint place;
  final Leg? backOn;
  final bool isWorking;

  String get key =>
      '${place.along}|${GraphRide.trainOf(place.ride)}|'
      '${GraphStation.of(place.ride, arriving: false).key}';
}

/// [way] where it leaves [open]; null when it doesn't, starts somewhere
/// else, or comes back on to it only to leave it again: that is this branch
/// and another, further on.
_Candidate? _leaving(TripWays trip, TripWay way, DateTime now) {
  final open = trip.open!;
  if (identical(way, open) || !way.startsWith(open)) return null;
  final legs = way.itinerary.legs;
  final openLegs = open.itinerary.legs;
  final parting = partingOf(open, way);
  final JoiningPoint place;
  if (parting != null) {
    final off = legs[parting.off];
    final station = GraphStation.of(off, arriving: true);
    final boarding = GraphStation.of(parting.ride, arriving: false);
    place = JoiningPoint(
      stationKey: station.key,
      stationName: shortStationName(station.name),
      legIndex: parting.offOpen,
      onArrival: true,
      ride: parting.ride,
      rideIndex: parting.at,
      boardingName: boarding.key == station.key
          ? null
          : shortStationName(boarding.name),
      walk: walkBetween(legs, parting.off, parting.at),
    );
  } else {
    final first = way.rides.firstOrNull;
    final openFirst = open.rides.firstOrNull;
    if (first == null || openFirst == null) return null;
    if (GraphRide.trainOf(first) == GraphRide.trainOf(openFirst)) return null;
    place = startPoint(
      openRide: openLegs.indexOf(openFirst),
      ride: first,
      rideIndex: legs.indexOf(first),
    );
  }
  final back = _backOn(open, way.rides, place);
  if (back != null && !back.staysOn) return null;
  // From the start and never on a train of the open journey: another trip.
  if (parting == null && back == null) return null;
  return _Candidate(
    way,
    place,
    backOn: back?.ride,
    isWorking: isStillBoardable(trip, way, place, now: now),
  );
}

/// The first ride of [open] past [place] that [rides] take too after
/// boarding there, and whether they are the same from there on.
({Leg ride, bool staysOn})? _backOn(
  TripWay open,
  List<Leg> rides,
  JoiningPoint place,
) {
  final after = rides.skip(rides.indexOf(place.ride)).toList();
  final here = open.rides;
  final ahead = here
      .skipWhile(
        (ride) =>
            open.itinerary.legs.indexOf(ride) < place.legIndex ||
            place.onArrival &&
                open.itinerary.legs.indexOf(ride) == place.legIndex,
      )
      .toList();
  for (final (i, ride) in after.indexed) {
    final at = ahead.indexWhere(
      (own) => GraphRide.trainOf(own) == GraphRide.trainOf(ride),
    );
    if (at < 0) continue;
    final rest = after.skip(i).map(GraphRide.trainOf);
    final own = ahead.skip(at).map(GraphRide.trainOf);
    return (ride: ahead[at], staysOn: rest.join(' ') == own.join(' '));
  }
  return null;
}

_Candidate _best(TripWay open, List<_Candidate> candidates) {
  int compare(_Candidate a, _Candidate b) {
    if (a.isWorking != b.isWorking) return a.isWorking ? -1 : 1;
    final (sameEnd, other) = (a.way.endsWith(open), b.way.endsWith(open));
    if (sameEnd != other) return sameEnd ? -1 : 1;
    final by = a.way.itinerary.endTime.compareTo(b.way.itinerary.endTime);
    if (by != 0) return by;
    if ((a.backOn == null) != (b.backOn == null)) {
      return a.backOn != null ? -1 : 1;
    }
    return 0;
  }

  // The first of equals: a saved one, as the trip has those first.
  return candidates.reduce((a, b) => compare(b, a) < 0 ? b : a);
}

WayBranch _branch(
  TripWays trip,
  _Candidate candidate, {
  required bool needsMissedChange,
}) {
  final open = trip.open!;
  final way = candidate.way;
  return WayBranch._(
    place: candidate.place,
    way: way,
    plans: [
      for (final other in trip.all)
        if (other.plan case final plan?)
          if (other.rides.any(
            (ride) => isBoardedAs(ride, candidate.place.ride),
          ))
            plan,
    ],
    backOn: candidate.backOn,
    later: way.endsWith(open)
        ? way.itinerary.endTime.difference(open.itinerary.endTime)
        : null,
    isWorking: candidate.isWorking,
    needsMissedChange: needsMissedChange,
  );
}

/// The plans that can be boarded at a tight or missed change of the open
/// journey, by the station alone.
Iterable<_Candidate> _atTightChanges(TripWays trip, DateTime now) sync* {
  final open = trip.open!;
  final base = open.itinerary;
  final tight = {
    for (final change in changeoversOf(buildDisplayLegs(base.legs)))
      if (change.isAtRisk || change.isMissed)
        if (change.arriving case final ride?) base.legs.indexOf(ride),
  };
  if (tight.isEmpty) return;
  for (final way in trip.all) {
    if (!way.isSaved || identical(way, open)) continue;
    for (final place in relatePlans(base, way.itinerary).joiningPoints) {
      if (!place.onArrival || !tight.contains(place.legIndex)) continue;
      yield _Candidate(
        way,
        place,
        backOn: _backOn(open, way.rides, place)?.ride,
        isWorking: isStillBoardable(trip, way, place, now: now),
      );
    }
  }
}
