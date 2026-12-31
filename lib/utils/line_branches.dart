import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'journey_graph.dart' show GraphRide;
import 'journey_line.dart';
import 'line_words.dart';
import 'station_names.dart';
import 'still_works.dart';
import 'time_utils.dart';
import 'trip_ways.dart';
import 'walk_target.dart';
import 'way_branches.dart';

/// Another way as the itinerary's line shows it: off the ring it is taken at,
/// and in a row by the ride it stands in for.
class LineBranch {
  const LineBranch({
    required this.way,
    required this.plan,
    required this.from,
    required this.at,
    required this.isBefore,
    required this.isWorking,
    this.boardedAt,
  });

  final WayBranch way;

  /// The plan it is, or the one it is there for; null for one nobody saved.
  final SavedTrip? plan;

  /// The step whose ring it leaves; a ride where it gets off on the way.
  final int from;

  /// The step its row stands under, or over where it [isBefore].
  final int at;
  final bool isBefore;

  /// The station it is boarded at, where that isn't the one the line shows
  /// there: "Paris Est".
  final String? boardedAt;

  /// It leaves the start before the journey shown does.
  bool get isEarlier => isBefore && at == 0;

  /// The rider can still take it.
  final bool isWorking;

  /// What the rider would board.
  Leg get ride => way.ride;
}

/// The other ways off what [line] shows, each where it stands there: under the
/// ride it could take the place of, or above that when it leaves sooner. Once
/// another way carries on, they are the ways off that one.
///
/// A plan nobody can take any more is there once, at the last place it was to be
/// had. A way nobody saved and nobody can take is no news, and left out.
List<LineBranch> lineBranchesOf(JourneyLine line, TripWays trip) {
  if (line.isOver) return const [];
  final on = line.wayOn;
  final open = trip.open!;
  final own = branchesOf(trip, now: line.now);
  final ahead = on == null
      ? own
      : branchesOf(
          TripWays(
            [
              for (final way in trip.all)
                if (way.plan case final plan?)
                  // As it runs now, whatever was last stored of it.
                  identical(way, open)
                      ? plan.withLiveItinerary(
                          way.itinerary,
                          at: trip.openCheckedAt ?? line.now,
                        )
                      : plan,
            ],
            open: on.itinerary,
            openAs: on.way.plan,
            // How its first ride is reached is settled, not by its own way
            // there.
            takenAnyway: {
              ...on.way.takenAnyway,
              if (on.way.rides.firstOrNull case final first?) nameOfRide(first),
            },
          ),
          now: line.now,
        );
  // A rider too late for the first ride can take whatever else leaves there,
  // and nothing further on along the journey that starts with it.
  bool isWorking(WayBranch branch, {required bool isOnWayOn}) {
    final at = line.atFirstStop;
    if (at == null || isOnWayOn && branch.place.onArrival) {
      return branch.isWorking;
    }
    return isOpenPastFirstRide(trip, branch.way, thereAt: at, now: line.now);
  }

  final working = [
    for (final branch in ahead)
      if (isWorking(branch, isOnWayOn: on != null))
        ?_placed(
          line,
          branch,
          plan: branch.way.plan,
          along: on?.itinerary,
          isWorking: true,
        ),
  ];
  final shown = {
    ?open.plan?.id,
    ?on?.plan?.id,
    ?on?.way.plan?.id,
    for (final branch in working) ...[
      ?branch.plan?.id,
      for (final plan in branch.way.plans) plan.id,
    ],
  };
  final lost = [
    for (final branch in own.reversed)
      if (!isWorking(branch, isOnWayOn: false))
        for (final plan in {?branch.way.plan, ...branch.plans})
          if (shown.add(plan.id))
            ?_placed(line, branch, plan: plan, isWorking: false),
  ];
  return [...lost, ...working]
    ..sort((a, b) => a.ride.startTime.compareTo(b.ride.startTime));
}

/// The plans of [trip] a rider on what [line] shows can still take, by their
/// ids; the one on [line] itself while it works.
Set<String> openPlansOf(JourneyLine line, TripWays trip) => {
  for (final working in waysThatStillWork(trip, now: line.now))
    ?working.way.plan?.id,
};

/// [way] off [along], the journey shown where that is null. Null where the line
/// doesn't tell the place it leaves at.
LineBranch? _placed(
  JourneyLine line,
  WayBranch way, {
  required SavedTrip? plan,
  required bool isWorking,
  Itinerary? along,
}) {
  final ride = way.ride;
  final place = way.place;
  int? from = 0;
  if (place.onArrival) {
    final shared = (along ?? line.itinerary).legs[place.legIndex];
    if (!isOneStation(shared.to, place.station)) {
      // Off the shared train before the journey shown gets off.
      final step = line.rideLike(shared);
      return step == null
          ? null
          : LineBranch(
              way: way,
              plan: plan,
              from: step,
              at: step,
              isBefore: false,
              isWorking: isWorking,
              boardedAt: place.boardingName,
            );
    }
    from = line.placeAfter(shared);
    // Past the break nothing was to be had either.
    if (from == null && !isWorking) from = line.lostFrom! - 1;
    if (from == null) return null;
  }
  final next = line.rideAfter(from);
  final boardedAt = _elsewhere(line, from, next, way);
  LineBranch by(int at, {required bool isBefore}) => LineBranch(
    way: way,
    plan: plan,
    from: from!,
    at: at,
    isBefore: isBefore,
    isWorking: isWorking,
    boardedAt: boardedAt,
  );
  if (from == 0 && ride.startTime.isBefore(line.steps.first.starts)) {
    return by(0, isBefore: true);
  }
  if (next == null) return by(line.lostRide ?? from, isBefore: false);
  if (!ride.startTime.isBefore(line.steps[next].starts)) {
    return by(next, isBefore: false);
  }
  // Between a ride and the place it leaves from nothing fits, and the row that
  // says when the way on leaves is one with it.
  var at = next;
  while (const {
    LineStepKind.board,
    LineStepKind.goOn,
  }.contains(line.steps[at - 1].kind)) {
    at--;
  }
  return by(at, isBefore: true);
}

/// The station [way] is boarded at, where the rider has to be told: not where
/// the journey shown goes on from the same one, by the rule the line names its
/// places by. Another part of it, as "Tram/Bus", is the same station.
String? _elsewhere(JourneyLine line, int from, int? next, WayBranch way) {
  bool boardsAt(TransitPlace? place) =>
      place != null &&
      WalkTarget.between(place, way.ride.from) is! AnotherStation;
  final shown = next ?? line.lostRide;
  if (shown != null && boardsAt(line.steps[shown].ride!.from)) return null;
  // Here, where the journey shown goes on from somewhere else.
  final isHere = boardsAt(line.steps[from].stop);
  return isHere && !line.leadsElsewhere(from) ? null : way.place.boardingName;
}

/// How much later or earlier a way gets there: "30m later"; null at the same
/// minute, or where it goes somewhere else.
String? laterWords(WayBranch way) => laterInWords(way.later);

String? laterInWords(Duration? later) {
  if (later == null || later.inMinutes == 0) return null;
  final by = formatDelay(later.abs()).replaceFirst('+', '');
  return '$by ${later.isNegative ? 'earlier' : 'later'}';
}

/// Why nobody can take [way] any more, in a word or two beside its ride.
String lostWayWords(WayBranch way, {required DateTime now}) {
  final ride = way.ride;
  final broken = PlanBreak.ofWay(way.way, boardedAt: way.place.rideIndex);
  if (broken?.cancelled case final cancelled?) {
    return GraphRide.keyOf(cancelled) == GraphRide.keyOf(ride)
        ? 'cancelled'
        : '${rideLabel(cancelled)} cancelled';
  }
  if (broken?.change case final change?) {
    return 'no change at ${shortStationName(change.placeName)}';
  }
  final leaves = ride.from.departure ?? ride.startTime;
  return leaves.isAfter(now)
      ? 'too late for it'
      : 'left ${formatTime(leaves, tz: ride.from.tz)}';
}

/// How [way] gets back on the train it does, in a sentence: "RE1 gets to Berlin
/// Hbf at 08:20, in time for the same ICE 597 at 08:30." Where that leaves from
/// another station, it says which.
String backOnWords(WayBranch way) {
  final train = way.backOn!;
  final rides = way.way.rides;
  final at = rides.indexWhere(
    (ride) => GraphRide.trainOf(ride) == GraphRide.trainOf(train),
  );
  final (before, boards) = (rides[at - 1], rides[at]);
  final from = WalkTarget.between(before.to, boards.from);
  final where = from is AnotherStation ? ' from ${from.name}' : '';
  return '${rideLabel(before)} gets to ${shortStationName(before.toName)} at '
      '${formatTime(before.endTime, tz: before.to.tz)}, in time for the same '
      '${rideLabel(train)} at '
      '${formatTime(boards.startTime, tz: boards.from.tz)}$where.';
}
