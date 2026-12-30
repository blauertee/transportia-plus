import '../models/itinerary.dart';
import 'changeover.dart';
import 'geo_utils.dart';
import 'journey_graph.dart';
import 'one_train.dart' show getOffTogether;
import 'station_names.dart';
import 'trip_plan_summary.dart' show kSameStartMeters;
import 'walk_target.dart';

/// How far apart two plans' departures may be and still count as leaving
/// at the same time: "Later" and "Earlier" mean more than this.
const Duration kSameDepartureTolerance = Duration(minutes: 5);

/// A place where a rider on one plan could switch to another: the other
/// plan's ride [ride], boarded at [stationName] or a [walk] from it, which
/// leaves after the first plan gets there.
class JoiningPoint {
  const JoiningPoint({
    required this.station,
    required this.legIndex,
    required this.onArrival,
    required this.ride,
    required this.rideIndex,
    this.walk = Duration.zero,
    this.leavesAnyTime = false,
    this.onItsOwn = const [],
  });

  /// Where the first plan passes, as its own feed has it.
  final TransitPlace station;
  String get stationName => shortStationName(station.name);

  /// Where [ride] leaves from: [stationName], unless the other plan walks
  /// to another station for it.
  String get boardingName => leavesAnyTime || isOneStation(station, ride.from)
      ? stationName
      : shortStationName(ride.from.name);

  /// The other plan's walk from its ride before to [ride], where both plans
  /// get off that ride here. Zero where no walk is known.
  final Duration walk;

  /// There is no ride to catch here: the other plan goes on to its end on foot
  /// or by the rider's own bike, or ends right here. [ride] is then the one
  /// both plans get off, or for a plan without any ride, its way itself.
  final bool leavesAnyTime;

  /// With [leavesAnyTime], the way to the end; none where it ends right here.
  final List<Leg> onItsOwn;

  /// Index into the first plan's legs of its ride at this place: the one
  /// arriving there when [onArrival], else the one boarded there.
  final int legIndex;

  /// Whether the rider is there by arriving on [legIndex] (a change, or the
  /// end), rather than before boarding it (the start).
  final bool onArrival;

  /// Orders points along the first plan: by ride, and a ride's boarding
  /// station before its alighting one.
  int get along => legIndex * 2 + (onArrival ? 1 : 0);

  /// The other plan's ride boarded there, and its index in its legs. The
  /// rider takes it and the rest of the other plan from there.
  final Leg ride;
  final int rideIndex;
}

/// The start a plan shares with another, whose first ride is [openRide] among
/// its legs: where the plan's own first [ride], its leg [rideIndex], is
/// boarded instead.
JoiningPoint startPoint({
  required int openRide,
  required Leg ride,
  required int rideIndex,
}) => JoiningPoint(
  station: ride.from,
  legIndex: openRide,
  onArrival: false,
  ride: ride,
  rideIndex: rideIndex,
);

/// The start a plan shares with [way], which has no ride at all.
JoiningPoint startOnItsOwn(Itinerary way) => JoiningPoint(
  station: way.legs.first.from,
  legIndex: 0,
  onArrival: false,
  ride: way.legs.first,
  rideIndex: 0,
  onItsOwn: way.legs,
  leavesAnyTime: true,
);

/// How long [legs] take on foot, by bike or by car, without the waiting.
Duration ownWay(Iterable<Leg> legs) => legs.fold(
  Duration.zero,
  (sum, leg) => sum + Duration(seconds: leg.duration),
);

/// What a plan is for, worked out from the timetable alone.
enum PlanRole {
  /// Rides with the base plan to a change, then leaves it later.
  missedChange,

  /// Rides with the base plan to a change, then leaves it earlier.
  earlierFromChange,

  /// Boards one of the base plan's rides, coming another way.
  wayToRide,

  /// Shares no ride; leaves later.
  later,

  /// Shares no ride; leaves earlier.
  earlier,

  /// Shares no ride; leaves at about the same time.
  other,

  /// Starts somewhere else.
  elsewhere,
}

/// How [other] relates to [base]: its role, the words for it, and where a
/// rider on [base] could board it.
class PlanRelation {
  const PlanRelation._({
    required this.role,
    required this.joiningPoints,
    required this.mainRideIndex,
    this.partingRideIndex,
    this.station,
    this.via,
    this.viaIsLine = false,
    this.rideName,
    this.startName,
  });

  final PlanRole role;

  /// Every place a rider on the base plan could board the other, earliest
  /// along the base plan first.
  final List<JoiningPoint> joiningPoints;

  /// The change both plans reach together, for the change roles.
  final String? station;

  /// What tells a plan sharing no ride apart: a station it changes at that
  /// the base plan doesn't pass, or a line it takes.
  final String? via;

  /// Whether [via] names a line rather than a station.
  final bool viaIsLine;

  /// [via] when it names a station. Beside the plan's ride badges a line
  /// would be said twice.
  String? get viaStation => viaIsLine ? null : via;

  /// The base plan's ride the other boards, for [PlanRole.wayToRide].
  final String? rideName;

  /// Where the other plan starts, for [PlanRole.elsewhere].
  final String? startName;

  /// Where the other plan's main ride (its longest) is boarded, or null
  /// when it has none.
  final int? mainRideIndex;

  /// For the change roles, the other plan's first ride after the ones both
  /// share, by its index in its legs: where the two part.
  final int? partingRideIndex;

  /// The latest place a rider on the base plan can switch to the other plan
  /// and still catch its main ride: where the two really part, and where
  /// the detail shows it. A later point (the other plan's later tram at
  /// the last stop) is still a way on, but not what the plan is for; on the
  /// day every point counts.
  ///
  /// A plan whose main ride is one both share parts where it gets off
  /// the shared rides.
  JoiningPoint? get branchPoint {
    final main = mainRideIndex;
    if (main == null) return null;
    final rides = joiningPoints.where((p) => !p.leavesAnyTime);
    return rides.where((p) => p.rideIndex <= main).lastOrNull ??
        rides.where((p) => p.rideIndex == partingRideIndex).firstOrNull;
  }

  /// The role in words, for beside the plan's ride badges, which already name
  /// a line it goes via. When the plan leaves is left to the times shown
  /// beside it.
  String get wordingBesideRides {
    final via = viaStation;
    final viaPart = via == null ? '' : ', via $via';
    return switch (role) {
      PlanRole.missedChange => 'If you miss the change at $station',
      PlanRole.earlierFromChange => 'Earlier from $station',
      PlanRole.wayToRide => 'Another way to $rideName',
      PlanRole.later => 'Later$viaPart',
      PlanRole.earlier => 'Earlier$viaPart',
      PlanRole.other => via == null ? 'Another way' : 'Via $via',
      PlanRole.elsewhere => 'From $startName',
    };
  }
}

/// Relates [other] to [base], from their timetables: a delay never relabels
/// a plan. [startsElsewhere] says the other plan begins at another place
/// than the base plan (the caller knows the saved endpoints).
PlanRelation relatePlans(
  Itinerary base,
  Itinerary other, {
  bool startsElsewhere = false,
}) {
  final baseRides = _rides(base);
  final otherRides = _rides(other);
  final joiningPoints = [
    ..._joiningPoints(baseRides, otherRides, other.legs),
    ?_onItsOwn(base, other),
  ]..sort((a, b) => a.along.compareTo(b.along));
  final mainRide = otherRides.isEmpty
      ? null
      : otherRides
            .reduce(
              (x, y) =>
                  y.leg.endTime.difference(y.leg.startTime) >
                      x.leg.endTime.difference(x.leg.startTime)
                  ? y
                  : x,
            )
            .index;

  var shared = 0;
  while (shared < baseRides.length &&
      shared < otherRides.length &&
      GraphRide.stretchOf(baseRides[shared].leg) ==
          GraphRide.stretchOf(otherRides[shared].leg)) {
    shared++;
  }

  if (shared > 0 && shared < baseRides.length && shared < otherRides.length) {
    final change = shortStationName(baseRides[shared - 1].leg.to.name);
    final leavesLater = _planned(
      otherRides[shared].leg,
    ).isAfter(_planned(baseRides[shared].leg));
    return PlanRelation._(
      role: leavesLater ? PlanRole.missedChange : PlanRole.earlierFromChange,
      joiningPoints: joiningPoints,
      mainRideIndex: mainRide,
      partingRideIndex: otherRides[shared].index,
      station: change,
    );
  }

  final baseKeys = {for (final r in baseRides) GraphRide.stretchOf(r.leg)};
  final boarded = otherRides
      .where((r) => baseKeys.contains(GraphRide.stretchOf(r.leg)))
      .firstOrNull;
  if (boarded != null && shared == 0) {
    return PlanRelation._(
      role: PlanRole.wayToRide,
      joiningPoints: joiningPoints,
      mainRideIndex: mainRide,
      rideName: _rideName(boarded.leg),
    );
  }

  if (startsElsewhere) {
    return PlanRelation._(
      role: PlanRole.elsewhere,
      joiningPoints: joiningPoints,
      mainRideIndex: mainRide,
      startName: shortStationName(
        otherRides.firstOrNull?.leg.from.name ?? other.legs.first.from.name,
      ),
    );
  }

  final gap = other.plannedStartTime.difference(base.plannedStartTime);
  final role = gap > kSameDepartureTolerance
      ? PlanRole.later
      : gap < -kSameDepartureTolerance
      ? PlanRole.earlier
      : PlanRole.other;
  final via = _via(baseRides, otherRides);
  return PlanRelation._(
    role: role,
    joiningPoints: joiningPoints,
    mainRideIndex: mainRide,
    via: via?.name,
    viaIsLine: via?.isLine ?? false,
  );
}

/// A ride and its index in its itinerary's legs.
typedef _Ride = ({Leg leg, int index});

List<_Ride> _rides(Itinerary itinerary) => [
  for (var i = 0; i < itinerary.legs.length; i++)
    if (itinerary.legs[i].isRide) (leg: itinerary.legs[i], index: i),
];

DateTime _planned(Leg leg) => leg.scheduledStartTime ?? leg.startTime;
DateTime _plannedEnd(Leg leg) => leg.scheduledEndTime ?? leg.endTime;

String _rideName(Leg leg) =>
    leg.displayName ?? leg.routeShortName ?? leg.tripShortName ?? 'the ride';

/// Where a rider on [base] is, and from when: at each ride's boarding
/// station before it leaves, and at each ride's alighting station once it
/// gets in.
List<({TransitPlace station, DateTime at, int index, bool arrival})> _presence(
  List<_Ride> rides,
) => [
  for (final ride in rides) ...[
    (
      station: ride.leg.from,
      at: _planned(ride.leg),
      index: ride.index,
      arrival: false,
    ),
    (
      station: ride.leg.to,
      at: _plannedEnd(ride.leg),
      index: ride.index,
      arrival: true,
    ),
  ],
];

/// Every place a rider on the base plan could board one of the other
/// plan's rides, and go on with the other plan from there. A train both
/// plans take is no place to switch: the rider is already on it.
///
/// Places are matched by station, and where the other plan gets off a
/// ride both share and goes on with one of its own, by that ride: the
/// rider on the base plan gets off there too. The stations alone can't tell:
/// two plans can walk from the same ride to different stops. Such a point
/// carries the other plan's walk to its next ride, from [otherLegs].
List<JoiningPoint> _joiningPoints(
  List<_Ride> baseRides,
  List<_Ride> otherRides,
  List<Leg> otherLegs,
) {
  final baseTrains = {for (final r in baseRides) GraphRide.trainOf(r.leg)};
  final points = <JoiningPoint>[];
  bool isKnown(TransitPlace station) =>
      points.any((point) => isOneStation(point.station, station));
  final baseByKey = {for (final r in baseRides) GraphRide.stretchOf(r.leg): r};
  for (final (i, ride) in otherRides.indexed.skip(1)) {
    if (baseTrains.contains(GraphRide.trainOf(ride.leg))) continue;
    final before = otherRides[i - 1];
    final off = baseByKey[GraphRide.stretchOf(before.leg)];
    if (off == null) continue;
    if (isKnown(off.leg.to)) continue;
    points.add(
      JoiningPoint(
        station: off.leg.to,
        legIndex: off.index,
        onArrival: true,
        ride: ride.leg,
        rideIndex: ride.index,
        walk: walkBetween(otherLegs, before.index, ride.index),
      ),
    );
  }
  for (final place in _presence(baseRides)) {
    // One point per station.
    if (isKnown(place.station)) continue;
    for (final ride in otherRides) {
      if (baseTrains.contains(GraphRide.trainOf(ride.leg))) continue;
      if (!isOneStation(place.station, ride.leg.from)) continue;
      // A ride leaving before the rider gets there can't be boarded.
      if (_planned(ride.leg).isBefore(place.at)) continue;
      // The first such ride is the one to take: the rest of the plan
      // follows from it.
      points.add(
        JoiningPoint(
          station: place.station,
          legIndex: place.index,
          onArrival: place.arrival,
          ride: ride.leg,
          rideIndex: ride.index,
        ),
      );
      break;
    }
  }
  return points;
}

/// Where a rider on [base] gets off for the rest of [other] that has no ride
/// any more: after the last one, where [base] takes that too. Null where the
/// rest of [base] is the same.
JoiningPoint? _onItsOwn(Itinerary base, Itinerary other) {
  final baseRides = _rides(base);
  final otherRides = _rides(other);
  final last = otherRides.lastOrNull;
  if (last == null) return null;
  final off = baseRides
      .where((r) => GraphRide.stretchOf(r.leg) == GraphRide.stretchOf(last.leg))
      .firstOrNull;
  if (off == null) return null;
  if (off.index == baseRides.last.index && _endTogether(base, other)) {
    return null;
  }
  return ownEndPlace(base, other, (offOpen: off.index, off: last.index));
}

/// Where a rider gets off [ride] for another way on, by the name [own], on the
/// same train, has for it where that gets off there too.
TransitPlace stationOff(Leg ride, Leg own) =>
    getOffTogether(ride, own) ? own.to : ride.to;

/// Where [way] goes on without any ride, off its leg `off`, the last ride it
/// has, which [open] has as its leg `offOpen`.
JoiningPoint ownEndPlace(
  Itinerary open,
  Itinerary way,
  ({int offOpen, int off}) end,
) => JoiningPoint(
  station: stationOff(way.legs[end.off], open.legs[end.offOpen]),
  legIndex: end.offOpen,
  onArrival: true,
  ride: way.legs[end.off],
  rideIndex: end.off,
  onItsOwn: way.legs.sublist(end.off + 1),
  leavesAnyTime: true,
);

bool _endTogether(Itinerary a, Itinerary b) {
  final (one, other) = (a.legs.last, b.legs.last);
  return coordinateDistanceInMeters(
        one.toLat,
        one.toLon,
        other.toLat,
        other.toLon,
      ) <=
      kSameStartMeters;
}

/// The walk itself between the rides at [from] and [to] in [legs], judged as
/// a change's is. Zero when the rides follow straight on.
Duration walkBetween(List<Leg> legs, int from, int to) => legs
    .sublist(from + 1, to)
    .map((leg) => Changeover(transfer: leg).walk)
    .fold(Duration.zero, (sum, walk) => sum + walk);

/// A station [other] changes at that [base] never passes, else a line
/// [base] doesn't take; null when nothing tells them apart.
({String name, bool isLine})? _via(List<_Ride> base, List<_Ride> other) {
  final baseStations = [
    for (final r in base) ...[r.leg.from, r.leg.to],
  ];
  for (var i = 0; i < other.length - 1; i++) {
    final station = other[i].leg.to;
    if (!baseStations.any((passed) => isOneStation(passed, station))) {
      return (name: shortStationName(station.name), isLine: false);
    }
  }
  final baseLines = {for (final r in base) _rideName(r.leg)};
  for (final ride in other) {
    final name = _rideName(ride.leg);
    if (!baseLines.contains(name)) return (name: name, isLine: true);
  }
  return null;
}
