import '../models/itinerary.dart';
import 'changeover.dart';
import 'itinerary_leg_utils.dart';
import 'journey_graph.dart';
import 'station_names.dart';

/// How far apart two plans' departures may be and still count as leaving
/// at the same time: "Later" and "Earlier" mean more than this.
const Duration kSameDepartureTolerance = Duration(minutes: 5);

/// A place where a rider on one plan could switch to another: the other
/// plan's ride [ride], boarded at [stationName] or a [walk] from it, which
/// leaves after the first plan gets there.
class JoiningPoint {
  const JoiningPoint({
    required this.stationKey,
    required this.stationName,
    required this.legIndex,
    required this.onArrival,
    required this.ride,
    required this.rideIndex,
    String? boardingName,
    this.walk = Duration.zero,
  }) : boardingName = boardingName ?? stationName;

  /// [GraphStation.key] of the station the first plan passes.
  final String stationKey;
  final String stationName;

  /// Where [ride] leaves from: [stationName], unless the other plan walks
  /// to another station for it.
  final String boardingName;

  /// The other plan's walk from its ride before to [ride], where both plans
  /// get off that ride here. Zero where no walk is known.
  final Duration walk;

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
}) {
  final station = GraphStation.of(ride, arriving: false);
  return JoiningPoint(
    stationKey: station.key,
    stationName: shortStationName(station.name),
    legIndex: openRide,
    onArrival: false,
    ride: ride,
    rideIndex: rideIndex,
  );
}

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
    return joiningPoints.where((p) => p.rideIndex <= main).lastOrNull ??
        joiningPoints.where((p) => p.rideIndex == partingRideIndex).firstOrNull;
  }

  /// The role in full, as the card and the detail say it. When the plan
  /// leaves is left to the times shown beside it everywhere.
  String get wording => _wordingVia(via);

  /// [wording] for beside the plan's ride badges, which already name a
  /// line it goes via.
  String get wordingBesideRides => _wordingVia(viaStation);

  String _wordingVia(String? via) {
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
  final joiningPoints = _joiningPoints(baseRides, otherRides, other.legs);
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
      GraphRide.keyOf(baseRides[shared].leg) ==
          GraphRide.keyOf(otherRides[shared].leg)) {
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

  final baseKeys = {for (final r in baseRides) GraphRide.keyOf(r.leg)};
  final boarded = otherRides
      .where((r) => baseKeys.contains(GraphRide.keyOf(r.leg)))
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
List<({String key, String name, DateTime at, int index, bool arrival})>
_presence(List<_Ride> rides) => [
  for (final ride in rides) ...[
    (
      key: GraphStation.of(ride.leg, arriving: false).key,
      name: ride.leg.from.name,
      at: _planned(ride.leg),
      index: ride.index,
      arrival: false,
    ),
    (
      key: GraphStation.of(ride.leg, arriving: true).key,
      name: ride.leg.to.name,
      at: _plannedEnd(ride.leg),
      index: ride.index,
      arrival: true,
    ),
  ],
];

/// Every place a rider on the base plan could board one of the other
/// plan's rides, and go on with the other plan from there. A ride both
/// plans share is no place to switch: the rider is already on it.
///
/// Places are matched by station, and where the other plan gets off a
/// ride both share and goes on with one of its own, by that ride: the
/// rider on the base plan gets off there too. Stop ids alone can't tell:
/// a change between two stops whose feed names no parent station has
/// none in common, and two plans can walk from the same ride to different
/// stops of one station. Such a point carries the other plan's walk to its
/// next ride, from [otherLegs].
List<JoiningPoint> _joiningPoints(
  List<_Ride> baseRides,
  List<_Ride> otherRides,
  List<Leg> otherLegs,
) {
  final baseKeys = {for (final r in baseRides) GraphRide.keyOf(r.leg)};
  final points = <String, JoiningPoint>{};
  final baseByKey = {for (final r in baseRides) GraphRide.keyOf(r.leg): r};
  for (final (i, ride) in otherRides.indexed.skip(1)) {
    if (baseKeys.contains(GraphRide.keyOf(ride.leg))) continue;
    final before = otherRides[i - 1];
    final off = baseByKey[GraphRide.keyOf(before.leg)];
    if (off == null) continue;
    final station = GraphStation.of(off.leg, arriving: true);
    final boarding = GraphStation.of(ride.leg, arriving: false);
    points.putIfAbsent(
      station.key,
      () => JoiningPoint(
        stationKey: station.key,
        stationName: shortStationName(station.name),
        legIndex: off.index,
        onArrival: true,
        ride: ride.leg,
        rideIndex: ride.index,
        boardingName: boarding.key == station.key
            ? null
            : shortStationName(boarding.name),
        walk: walkBetween(otherLegs, before.index, ride.index),
      ),
    );
  }
  for (final place in _presence(baseRides)) {
    for (final ride in otherRides) {
      if (baseKeys.contains(GraphRide.keyOf(ride.leg))) continue;
      final boarding = GraphStation.of(ride.leg, arriving: false).key;
      if (boarding != place.key) continue;
      // A ride leaving before the rider gets there can't be boarded.
      if (_planned(ride.leg).isBefore(place.at)) continue;
      // The first such ride is the one to take: the rest of the plan
      // follows from it. One point per station.
      points.putIfAbsent(
        place.key,
        () => JoiningPoint(
          stationKey: place.key,
          stationName: shortStationName(place.name),
          legIndex: place.index,
          onArrival: place.arrival,
          ride: ride.leg,
          rideIndex: ride.index,
        ),
      );
      break;
    }
  }
  return points.values.toList()..sort((a, b) => a.along.compareTo(b.along));
}

/// The walk itself between the rides at [from] and [to] in [legs], judged as
/// a change's is. Zero when the rides follow straight on.
Duration walkBetween(List<Leg> legs, int from, int to) => legs
    .sublist(from + 1, to)
    .map((leg) => Changeover(transfer: leg).walk)
    .fold(Duration.zero, (sum, walk) => sum + walk);

/// Where [other] comes back on to [base]'s way: the first station along
/// [other], after its start, that [base] passes too, at [base]'s place
/// there. Neither [base]'s start nor its destination counts: plans that
/// meet only there never left each other on the way. The point's ride is
/// the one [other] goes on with from there, or the one it gets there on
/// when it walks the rest.
///
/// Where the routes meet, not when: a later plan reaches the station after
/// [base] has left it.
JoiningPoint? rejoinPoint(Itinerary base, Itinerary other) {
  final baseRides = _rides(base);
  final otherRides = _rides(other);
  final presence = _presence(baseRides);
  if (presence.length < 3) return null;
  final along = presence.sublist(1, presence.length - 1);
  for (final (i, ride) in otherRides.indexed) {
    final stations = [
      if (i > 0) GraphStation.of(ride.leg, arriving: false).key,
      GraphStation.of(ride.leg, arriving: true).key,
    ];
    for (final key in stations) {
      final place = along.where((p) => p.key == key).firstOrNull;
      if (place == null) continue;
      final onward = otherRides
          .skip(i)
          .where(
            (r) => GraphStation.of(r.leg, arriving: false).key == place.key,
          )
          .firstOrNull;
      final at = onward ?? ride;
      return JoiningPoint(
        stationKey: place.key,
        stationName: shortStationName(place.name),
        legIndex: place.index,
        onArrival: place.arrival,
        ride: at.leg,
        rideIndex: at.index,
      );
    }
  }
  return null;
}

/// A station [other] changes at that [base] never passes, else a line
/// [base] doesn't take; null when nothing tells them apart.
({String name, bool isLine})? _via(List<_Ride> base, List<_Ride> other) {
  final baseStations = {
    for (final r in base) ...[
      GraphStation.of(r.leg, arriving: false).key,
      GraphStation.of(r.leg, arriving: true).key,
    ],
  };
  for (var i = 0; i < other.length - 1; i++) {
    final station = GraphStation.of(other[i].leg, arriving: true);
    if (!baseStations.contains(station.key)) {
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

/// Where a branch card for [point] goes among the [display]ed legs of the
/// base plan: after the returned index, or before the first leg for -1.
///
/// A plan boarded on arriving somewhere sits under that change (the walk
/// row after the ride), or under the ride when another ride follows
/// straight on. One boarded where the base plan boards a ride sits above
/// that ride. Without a point, a plan sits at the start.
int branchSlot(List<DisplayLegInfo> display, JoiningPoint? point) {
  if (point == null)
    return display.isNotEmpty && !display.first.leg.isRide ? 0 : -1;
  final at = point.legIndex;
  if (at < 0 || at >= display.length) return -1;
  if (!point.onArrival) return at - 1;
  final next = at + 1;
  return next < display.length && display[next].isTransfer ? next : at;
}
