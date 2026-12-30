import '../models/itinerary.dart';
import 'journey_graph.dart' show GraphRide, GraphStation;
import 'time_utils.dart' show isSameMinute;
import 'walk_target.dart' show isOneStation;
import 'walk_times.dart' show withWalksAfterRides;

// One train under several trip ids.
//
// The planner reads many timetables, and a train that is in two of them has a
// trip id in each: ICE 91 from Berlin to Vienna in the German and the Austrian
// one. Which of them a journey takes is chance. Whether two rides are on one
// train is decided here, by what is planned, and nowhere else:
//
// * both are trains with a number, and it is the same one;
// * they call at two stations or more at the same minute;
// * they don't part: never do both go on after the last of those, or come from
//   before the first, and are nowhere together there.
//
// The number is what tells look-alikes apart. The two halves of Munich's S1 run
// coupled under one name, at every stop at the same minute, and so do the RJX to
// Munich and the one to Bregenz out of Vienna: each has its own. The name says
// less, as every timetable has another ("RJX 64", "xpress 64", "90"). In doubt
// they are two. What this was tried on is in `docs/one-train.md`.

/// Whether [a] and [b] are on one train, as far as these two say. Among
/// several journeys a third may say more: see [withOneIdPerTrain].
bool isOneTrain(Leg a, Leg b) =>
    a.isRide &&
    b.isRide &&
    (a.tripId == b.tripId ||
        _isOff(a) == _isOff(b) &&
            _numberOf(a) != null &&
            _numberOf(a) == _numberOf(b) &&
            _together(a, b) == true);

/// [journeys] with every train known by one id in all of them ([Leg.knownAs]):
/// that of the first ride on it, which [GraphRide.trainOf] then goes by. The
/// planner's own ids stay, and a journey with nothing to learn stays itself.
///
/// One train is one for all of [journeys]. Two rides that say nothing of each
/// other, one to Nuremberg and one from there, are on it together where a third
/// says so of both. Where any two of those put together part, they stay as many
/// trains as they have ids.
///
/// A train that one timetable has cancelled and another has running is two: it
/// may well run, and the rider sees what each says. With [evenCancelled] it is
/// one, for what live data must not change.
List<Itinerary> withOneIdPerTrain(
  List<Itinerary> journeys, {
  bool evenCancelled = false,
}) {
  final trains = _trainsOf(journeys, evenCancelled: evenCancelled);
  if (trains.isEmpty) return journeys;
  Leg known(Leg leg) {
    final train = trains[leg.tripId];
    final other = train?.tripId == leg.tripId ? null : train;
    return other?.tripId == leg.knownAs?.tripId ? leg : leg.onTrain(other);
  }

  return [for (final journey in journeys) _withLegs(journey, known)];
}

/// [journey] with the live times one of [others] has of a train both take, where
/// it has none itself: its timetable then knows of no delay, and would say the
/// train is on time. The first of [others] to have any says how it runs. The
/// walk after it moves with its arrival.
///
/// Times alone: that a train is cancelled each timetable says for itself.
Itinerary withTimesOfCopies(Itinerary journey, Iterable<Itinerary> others) {
  final [own, ...rest] = withOneIdPerTrain([journey, ...others]);
  final live = [
    for (final other in rest)
      for (final leg in other.legs)
        if (leg.isRide && leg.realTime && !_isOff(leg)) leg,
  ];
  Leg asItRuns(Leg leg) {
    if (!leg.isRide || leg.realTime || _isOff(leg)) return leg;
    final train = GraphRide.trainOf(own.legs[journey.legs.indexOf(leg)]);
    for (final copy in live) {
      if (copy.tripId == leg.tripId || GraphRide.trainOf(copy) != train) {
        continue;
      }
      if (cutTo(copy, leg.from, leg.to) case final same?) {
        return leg.withTimesOfCopy(same);
      }
    }
    return leg;
  }

  final running = _withLegs(journey, asItRuns);
  return identical(running, journey) ? journey : withWalksAfterRides(running);
}

/// [journey] known by its own ids alone, for one that leaves the others behind.
Itinerary withOwnIds(Itinerary journey) =>
    _withLegs(journey, (leg) => leg.knownAs == null ? leg : leg.onTrain(null));

/// The stretch of [ride] between the stations [from] and [to], whatever its
/// timetable calls them; null when it doesn't call at both, in that order.
Leg? cutTo(Leg ride, TransitPlace from, TransitPlace to) {
  final calls = _callsOf(ride);
  // By its own stop where it has that: the next one of a tram may be as near as
  // another platform.
  bool isThere(TransitPlace call, TransitPlace place) =>
      calls.any((it) => _isSameStop(it, place))
      ? _isSameStop(call, place)
      : _isAt(call, place);
  final on = calls.indexWhere((call) => isThere(call, from));
  final off = calls.lastIndexWhere((call) => isThere(call, to));
  if (on < 0 || off <= on) return null;
  final cut = ride.sliceBetween(calls[on], calls[off]);
  return identical(cut.from, calls[on]) && identical(cut.to, calls[off])
      ? cut
      : null;
}

/// The stop [place] of [ride] as its train is known to call there: two rides on
/// one train that get on at one station have the same.
String knownStopOf(Leg ride, TransitPlace place) {
  final known = ride.knownAs?.stops
      .where((stop) => _isAt(stop, place))
      .firstOrNull;
  return (known ?? place).stopId ?? place.name;
}

/// Whether [a] and [b], two rides on one train, get on it at the same station.
/// Its timetables may call that by names that say nothing of each other: "Berlin
/// Südkreuz" and "S Südkreuz Bhf (Berlin)".
bool getOnTogether(Leg a, Leg b) =>
    isOneStation(a.from, b.from) ||
    knownStopOf(a, a.from) == knownStopOf(b, b.from);

/// Whether they get off it at the same: see [getOnTogether].
bool getOffTogether(Leg a, Leg b) =>
    isOneStation(a.to, b.to) || knownStopOf(a, a.to) == knownStopOf(b, b.to);

/// The trains of [journeys] that more than one trip id stands for, by each of
/// those.
Map<String, KnownTrain> _trainsOf(
  List<Itinerary> journeys, {
  required bool evenCancelled,
}) {
  final rides = <String, List<Leg>>{};
  for (final journey in journeys) {
    for (final leg in journey.legs) {
      if (leg.isRide) rides.putIfAbsent(leg.tripId!, () => []).add(leg);
    }
  }
  final alike = <String, List<String>>{};
  for (final MapEntry(key: id, value: legs) in rides.entries) {
    final number = _numberOf(legs.first);
    if (number == null) continue;
    final isOff = !evenCancelled && legs.any(_isOff);
    alike.putIfAbsent('$number $isOff', () => []).add(id);
  }
  return {
    for (final ids in alike.values)
      if (ids.length > 1 || rides[ids.single]!.any((it) => it.knownAs != null))
        for (final group in _grouped(ids, rides))
          if (_knownTrain([for (final id in group) ...rides[id]!])
              case final train)
            for (final id in group) id: train,
  };
}

/// [ids] by the train they stand for, in order.
List<List<String>> _grouped(List<String> ids, Map<String, List<Leg>> rides) {
  Iterable<bool?> compared(String a, String b) sync* {
    for (final one in rides[a]!) {
      for (final other in rides[b]!) {
        yield _isKnownAsOne(one, other) ? true : _together(one, other);
      }
    }
  }

  final groups = <List<String>>[];
  for (final id in ids) {
    final own = [
      for (final group in groups)
        if (group.any((other) => compared(other, id).contains(true))) group,
    ];
    groups.removeWhere(own.contains);
    groups.add([for (final group in own) ...group, id]);
  }
  bool parts(List<String> group) => group.indexed.any(
    (it) => group
        .skip(it.$1 + 1)
        .any((other) => compared(it.$2, other).contains(false)),
  );
  return [
    for (final group in groups)
      if (parts(group)) ...[
        for (final id in group) [id],
      ] else
        // The first to ride it first, however they came together.
        ids.where(group.contains).toList(),
  ];
}

/// Whether both were told to be on one train before.
bool _isKnownAsOne(Leg a, Leg b) =>
    (a.knownAs != null || b.knownAs != null) &&
    GraphRide.trainOf(a) == GraphRide.trainOf(b);

/// The train of [rides], by the id the first of them has it under.
KnownTrain _knownTrain(List<Leg> rides) {
  final id = GraphRide.trainOf(rides.first);
  final stops = <TransitPlace>[];
  for (final place in [
    ...?rides.first.knownAs?.stops,
    for (final ride in rides)
      if (ride.tripId == id) ..._callsOf(ride),
    for (final ride in rides) ..._callsOf(ride),
  ]) {
    if (!stops.any((stop) => _isAt(stop, place))) stops.add(place);
  }
  return KnownTrain(id, stops);
}

/// Whether [a] and [b] run as one: false where they part, and null where they
/// say too little of each other.
bool? _together(Leg a, Leg b) {
  final (calls, others) = (_callsOf(a), _callsOf(b));
  final shared = [
    for (final (i, call) in calls.indexed)
      for (final (j, other) in others.indexed)
        if (_isSameCall(call, other)) (i, j),
  ];
  if (shared.isEmpty) return null;
  final (first, last) = (shared.first, shared.last);
  if (_areElsewhere(calls.take(first.$1), others.take(first.$2)) ||
      _areElsewhere(calls.skip(last.$1 + 1), others.skip(last.$2 + 1))) {
    return false;
  }
  return first.$1 < last.$1 && first.$2 < last.$2 ? true : null;
}

/// The most two timetables are apart on when one train calls at a station.
const Duration _kTimetablesApart = Duration(minutes: 5);

/// Whether two rides are nowhere together at [a] and [b], where they come from
/// or go on to.
bool _areElsewhere(Iterable<TransitPlace> a, Iterable<TransitPlace> b) {
  bool isNear(DateTime? one, DateTime? other) =>
      one != null &&
      other != null &&
      one.difference(other).abs() <= _kTimetablesApart;
  bool isCommon(TransitPlace one, TransitPlace other) =>
      (isNear(one.scheduledArrival, other.scheduledArrival) ||
          isNear(one.scheduledDeparture, other.scheduledDeparture)) &&
      _isAt(one, other);
  return a.isNotEmpty &&
      b.isNotEmpty &&
      !a.any((one) => b.any((other) => isCommon(one, other)));
}

/// Whether a train calls at [a] as it does at [b], by the timetable: at one
/// station, getting in or leaving at the same minute.
bool _isSameCall(TransitPlace a, TransitPlace b) {
  bool isSame(DateTime? one, DateTime? other) =>
      one != null && other != null && isSameMinute(one, other);
  return (isSame(a.scheduledArrival, b.scheduledArrival) ||
          isSame(a.scheduledDeparture, b.scheduledDeparture)) &&
      _isAt(a, b);
}

bool _isSameStop(TransitPlace a, TransitPlace b) =>
    a.isStop && a.stopId == b.stopId;

bool _isAt(TransitPlace a, TransitPlace b) =>
    GraphStation.ofPlace(a).isAt(GraphStation.ofPlace(b));

List<TransitPlace> _callsOf(Leg ride) => [
  ride.from,
  ...ride.intermediateStops,
  ride.to,
];

/// Whether [ride] can't be taken as planned: cancelled, or where it is boarded or
/// left, as by a train that turns round before.
bool _isOff(Leg ride) =>
    ride.cancelled || ride.from.cancelled || ride.to.cancelled;

/// The number [ride]'s train runs by, as timetables write it: "ICE 91", "91",
/// "000091", "406 Chopin". One train of a day has it, over a whole country.
/// Null for a bus, a tram or a metro, whose numbers mean something else in every
/// timetable, and where there is none or more than one ("9975/1013").
String? _numberOf(Leg ride) {
  final name = ride.tripShortName;
  if (name == null || !(ride.transitMode?.isTrain ?? false)) return null;
  final numbers = _number.allMatches(name).toList();
  return numbers.length == 1 ? numbers.single.group(1) : null;
}

/// On its own, so not the one in "RE18", a line, nor in "NATO24", a mission.
final RegExp _number = RegExp(r'(?<!\w)0*(\d+)(?!\w)');

/// [journey] with [change] made to its legs; itself when that changes none.
Itinerary _withLegs(Itinerary journey, Leg Function(Leg) change) {
  final legs = journey.legs.map(change).toList();
  final isChanged = legs.indexed.any(
    (leg) => !identical(leg.$2, journey.legs[leg.$1]),
  );
  return isChanged ? journey.withLegs(legs) : journey;
}
