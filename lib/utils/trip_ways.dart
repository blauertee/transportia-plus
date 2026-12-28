import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'geo_utils.dart';
import 'journey_bars.dart' show barNamesOf;
import 'journey_graph.dart'
    show GraphRide, GraphStation, changeFits, journeyOfLegs;
import 'trip_plan_summary.dart' show kSameStartMeters;

/// The ways of a trip: every journey its plans can be put together to.
///
/// A plan is stored as a whole journey, and is one way through the trip.
/// Where two plans ride the same train, every way to it goes with every way
/// on from it. That is worked out here from the plans and never stored: a
/// way nobody saved is only shown, until the rider saves it as a plan of its
/// own (see `JourneyGraphService.wayToKeep`).
///
/// Unlike the Mesh's joins (`continueAfter`, `joinAt`, `catchRide`), which
/// put a journey together with the results of a new search and need the
/// planner to work out the walk between, both halves here were planned with
/// the train they share. So every walk is known, and nothing is asked.

/// How many ways of one trip are worked out. With several shared trains the
/// ways multiply (three to a train, three on from it to another and two from
/// there are 18), and hourly trains saved over and over could make thousands.
/// Plans come first and are never left out, then the ways changing plan the
/// fewest times, so what is left out are the most patched together.
const int kMaxTripWays = 100;

/// A stretch of a way that comes from one plan.
class WayPart {
  const WayPart(this.plan, this.rides);

  /// The plan it comes from; null for a journey on screen that is none.
  final SavedTrip? plan;

  /// Its rides, in order. The train two parts share is the earlier one's
  /// last: the way changes plan where that gets off. Empty for a last part
  /// that only walks on from there.
  final List<Leg> rides;
}

/// One journey through a trip.
class TripWay {
  const TripWay._({
    required this.itinerary,
    required this.plan,
    required this.parts,
    required this.start,
    required this.end,
  });

  /// The whole journey. One nobody saved has no planner's id yet.
  final Itinerary itinerary;

  /// The plan this is, or null when nobody has saved it.
  final SavedTrip? plan;

  /// Which plans it is put together from, in order; one for a plan.
  final List<WayPart> parts;

  /// Where it starts and ends, as the rider searched for it.
  final ({double lat, double lon}) start;
  final ({double lat, double lon}) end;

  bool get isSaved => plan != null;

  List<Leg> get rides => _ridesOf(itinerary);

  bool startsWith(TripWay other) => _isSamePlace(start, other.start);
  bool endsWith(TripWay other) => _isSamePlace(end, other.end);
}

/// Every way of one trip, worked out from its plans.
class TripWays {
  TripWays._(this.all, this.open);

  /// The ways of [plans]. With [open], the journey on screen, its times are
  /// the ones every way sharing a ride with it goes by, and it is found
  /// again as [TripWays.open]; [openAs] is the plan it is, if any.
  ///
  /// Of the same ride in several plans, each may have been checked at
  /// another time: the open journey's says how it runs, then the plan's
  /// that was checked last.
  factory TripWays(
    Iterable<SavedTrip> plans, {
    Itinerary? open,
    SavedTrip? openAs,
  }) {
    final saved = [
      ?openAs,
      for (final plan in plans)
        if (plan.id != openAs?.id) plan,
    ];
    final checked = _latestCheckedFirst(saved, openAs);
    Itinerary asItRuns(SavedTrip plan) => plan.id == openAs?.id && open != null
        ? open
        : withRidesAsIn(plan.itinerary, [
            ?open,
            for (final other in checked) other.itinerary,
          ]);
    final sources = [
      for (final plan in saved) _Source.ofPlan(plan, asItRuns(plan)),
    ];
    final ways = _Joiner(sources).ways();
    if (open == null) return TripWays._(ways, null);

    // Among the ways, unless it is no journey of this trip's plans at all.
    final own = _Source.ofJourney(open);
    final at = openAs != null
        ? ways.indexWhere((way) => way.plan?.id == openAs.id)
        : ways.indexWhere((way) => _isSameWay(way, own));
    if (at < 0) {
      final withOpen = _Joiner([own, ...sources]).ways();
      return TripWays._(withOpen, withOpen.first);
    }
    final found = ways[at];
    final shown = TripWay._(
      itinerary: open,
      plan: found.plan,
      parts: found.parts,
      start: found.start,
      end: found.end,
    );
    return TripWays._([...ways]..[at] = shown, shown);
  }

  /// The plans first, in the order given, then the ways nobody saved.
  final List<TripWay> all;

  /// The journey on screen, when one was given.
  final TripWay? open;
}

/// [journey] with every ride one of [others] takes too, from and to the same
/// stops, as the first of them has it: one train runs one way, whichever
/// plan was checked last. The walk after it moves with its arrival.
Itinerary withRidesAsIn(Itinerary journey, Iterable<Itinerary> others) {
  final known = <String, Leg>{};
  for (final other in others) {
    for (final ride in _ridesOf(other)) {
      known.putIfAbsent(GraphRide.keyOf(ride), () => ride);
    }
  }
  final legs = <Leg>[];
  Duration late = Duration.zero;
  var changed = false;
  for (final leg in journey.legs) {
    if (!leg.isRide) {
      final isFirst = legs.lastOrNull?.isRide ?? false;
      legs.add(_moved(leg, by: late, isFirst: isFirst));
      continue;
    }
    final other = known[GraphRide.keyOf(leg)];
    final running = other == null || _runAlike(leg, other) ? leg : other;
    late = running.endTime.difference(leg.endTime);
    legs.add(running);
    changed = changed || !identical(running, leg);
  }
  return changed ? journey.withLegs(legs) : journey;
}

bool _runAlike(Leg a, Leg b) =>
    a.cancelled == b.cancelled &&
    a.startTime.isAtSameMomentAs(b.startTime) &&
    a.endTime.isAtSameMomentAs(b.endTime);

/// [plans] by when each was last checked, the latest first, one never
/// checked last; [first] before all.
List<SavedTrip> _latestCheckedFirst(List<SavedTrip> plans, SavedTrip? first) {
  final never = DateTime.fromMillisecondsSinceEpoch(0);
  final order = [...plans.indexed]
    ..sort((a, b) {
      final by = (b.$2.liveUpdatedAt ?? never).compareTo(
        a.$2.liveUpdatedAt ?? never,
      );
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  return [
    ?first,
    for (final (_, plan) in order)
      if (plan.id != first?.id) plan,
  ];
}

/// The street leg [walk], [by] later: it starts when the ride before gets
/// in. The first one after a ride also says when that was.
Leg _moved(Leg walk, {required Duration by, required bool isFirst}) {
  final json = walk.sourceJson;
  if (by == Duration.zero || json == null) return walk;
  String later(DateTime at) => at.add(by).toUtc().toIso8601String();
  final arrival = walk.from.arrival;
  return Leg.fromJson({
    ...json,
    'startTime': later(walk.startTime),
    'endTime': later(walk.endTime),
    if (isFirst && arrival != null)
      'from': {
        ...Map<String, dynamic>.from(json['from'] as Map),
        'arrival': later(arrival),
      },
  });
}

List<Leg> _ridesOf(Itinerary journey) => [
  for (final leg in journey.legs)
    if (leg.isRide) leg,
];

bool _isSamePlace(({double lat, double lon}) a, ({double lat, double lon}) b) =>
    coordinateDistanceInMeters(a.lat, a.lon, b.lat, b.lon) <= kSameStartMeters;

bool _isSameWay(TripWay way, _Source journey) =>
    _isSamePlace(way.start, journey.start) &&
    _isSamePlace(way.end, journey.end) &&
    _trainsOf(way.rides) == _trainsOf(journey.rides);

String _trainsOf(Iterable<Leg> rides) {
  final trains = <String>[];
  for (final ride in rides) {
    final train = GraphRide.trainOf(ride);
    // One train in two legs is one ride.
    if (trains.lastOrNull != train) trains.add(train);
  }
  return trains.join(' ');
}

/// Two platforms of one station are one stop to a train.
bool _isSameStop(TransitPlace a, TransitPlace b) {
  final id = a.stopId;
  if (id != null && id.isNotEmpty && id == b.stopId) return true;
  return GraphStation.ofPlace(a).key == GraphStation.ofPlace(b).key;
}

/// A journey ways are put together from.
class _Source {
  _Source(this.plan, this.itinerary, this.start, this.end)
    : rides = _ridesOf(itinerary),
      _at = [
        for (final (i, leg) in itinerary.legs.indexed)
          if (leg.isRide) i,
      ];

  _Source.ofPlan(SavedTrip plan, Itinerary itinerary)
    : this(
        plan,
        itinerary,
        (lat: plan.fromLat, lon: plan.fromLon),
        (lat: plan.toLat, lon: plan.toLon),
      );

  _Source.ofJourney(Itinerary itinerary)
    : this(
        null,
        itinerary,
        (lat: itinerary.legs.first.fromLat, lon: itinerary.legs.first.fromLon),
        (lat: itinerary.legs.last.toLat, lon: itinerary.legs.last.toLon),
      );

  final SavedTrip? plan;
  final Itinerary itinerary;
  final ({double lat, double lon}) start;
  final ({double lat, double lon}) end;
  final List<Leg> rides;

  /// Where each of [rides] is among the legs.
  final List<int> _at;

  bool isLast(int ride) => ride == rides.length - 1;

  /// The way on foot, or by bike, to the first ride.
  List<Leg> get before =>
      itinerary.legs.sublist(0, _at.firstOrNull ?? itinerary.legs.length);

  /// The legs between the ride and the next, or to the end after the last,
  /// where [arriving] is how the rider gets in on it.
  List<Leg> after(int ride, {required Leg arriving}) {
    final late = arriving.endTime.difference(rides[ride].endTime);
    final legs = itinerary.legs.sublist(
      _at[ride] + 1,
      isLast(ride) ? itinerary.legs.length : _at[ride + 1],
    );
    return [
      for (final (i, leg) in legs.indexed)
        _moved(leg, by: late, isFirst: i == 0),
    ];
  }

  TripWay get asWay => TripWay._(
    itinerary: itinerary,
    plan: plan,
    parts: [WayPart(plan, rides)],
    start: start,
    end: end,
  );
}

/// A way under construction: [legs] so far, which end where the ride
/// [boards] of [on] is boarded.
class _Begun {
  const _Begun(this.from, this.legs, this.parts, this.on, this.boards);

  final _Source from;
  final List<Leg> legs;
  final List<WayPart> parts;
  final _Source on;
  final int boards;

  /// Two ways begun alike go on alike.
  String get key =>
      '${from.start}|${_trainsOf(_ridesIn(legs))}|'
      '${GraphRide.trainOf(on.rides[boards])}|'
      '${GraphStation.of(on.rides[boards], arriving: false).key}';
}

Iterable<Leg> _ridesIn(Iterable<Leg> legs) => legs.where((leg) => leg.isRide);

/// Puts [sources] together at the trains they share.
class _Joiner {
  _Joiner(this.sources);

  final List<_Source> sources;
  final List<TripWay> _ways = [];
  final Set<String> _known = {};
  final Set<String> _begun = {};

  /// Every source as it is, then what they make: those changing source once,
  /// then twice, and so on, until there are [kMaxTripWays].
  List<TripWay> ways() {
    for (final source in sources) {
      _ways.add(source.asWay);
      _known.add(_keyOf(source, source, source.rides));
    }
    var begun = [
      for (final source in sources)
        if (source.rides.isNotEmpty)
          _Begun(source, source.before, const [], source, 0),
    ];
    while (begun.isNotEmpty && _ways.length < kMaxTripWays) {
      final next = <_Begun>[];
      for (final way in begun) {
        next.addAll(_goOn(way));
        if (_ways.length >= kMaxTripWays) break;
      }
      begun = next;
    }
    return _ways;
  }

  /// Stays on [way]'s source to its end, and gives every way changing to
  /// another at a train of it on the way.
  List<_Begun> _goOn(_Begun way) {
    final changing = <_Begun>[];
    final source = way.on;
    final legs = [...way.legs];
    final rides = <Leg>[];
    for (var i = way.boards; i < source.rides.length; i++) {
      final ride = source.rides[i];
      for (final other in sources) {
        if (identical(other, source)) continue;
        for (var j = 0; j < other.rides.length; j++) {
          if (GraphRide.trainOf(other.rides[j]) != GraphRide.trainOf(ride)) {
            continue;
          }
          final taken = _rideOn(ride, to: other.rides[j].to);
          if (taken == null || _staysTogether(source, i, other, j)) continue;
          final next = _change(way, legs, rides, taken, other, j);
          if (next != null && _begun.add(next.key)) changing.add(next);
        }
      }
      legs
        ..add(ride)
        ..addAll(source.after(i, arriving: ride));
      rides.add(ride);
    }
    // As it began, the source itself is there already.
    if (way.parts.isNotEmpty) {
      _keep(way.from, source, legs, [
        ...way.parts,
        WayPart(source.plan, rides),
      ]);
    }
    return changing;
  }

  /// Whether both go on from the train by the same one: changing between
  /// them there would only name the other plan too early.
  bool _staysTogether(_Source source, int i, _Source other, int j) {
    if (source.isLast(i) || other.isLast(j)) return false;
    final (own, next) = (source.rides[i + 1], other.rides[j + 1]);
    return GraphRide.trainOf(own) == GraphRide.trainOf(next) &&
        _isSameStop(source.rides[i].to, other.rides[j].to) &&
        _isSameStop(own.from, next.from);
  }

  /// [way], having gone on by [legs] and [rides], onto [other] where that
  /// gets off its ride [at], which [taken] is up to there. Null when it ends
  /// there, kept as a way, or can't go on.
  _Begun? _change(
    _Begun way,
    List<Leg> legs,
    List<Leg> rides,
    Leg taken,
    _Source other,
    int at,
  ) {
    final after = other.after(at, arriving: taken);
    final parts = [
      ...way.parts,
      WayPart(way.on.plan, [...rides, taken]),
    ];
    final onward = [...legs, taken, ...after];
    if (other.isLast(at)) {
      _keep(way.from, other, onward, [...parts, WayPart(other.plan, const [])]);
      return null;
    }
    final next = other.rides[at + 1];
    // On a train again it has been on, a way would go round in circles.
    final train = GraphRide.trainOf(next);
    if (_ridesIn(onward).any((ride) => GraphRide.trainOf(ride) == train)) {
      return null;
    }
    if (!changeFits(taken, after, next)) return null;
    return _Begun(way.from, onward, parts, other, at + 1);
  }

  void _keep(_Source from, _Source to, List<Leg> legs, List<WayPart> parts) {
    if (!_known.add(_keyOf(from, to, _ridesIn(legs)))) return;
    _ways.add(
      TripWay._(
        itinerary: journeyOfLegs(legs, planned: from.itinerary),
        plan: null,
        parts: parts,
        start: from.start,
        end: to.end,
      ),
    );
  }

  /// A saved connection is known by its two places and its trains in order
  /// (`SavedTrip.buildId`): ways alike in both are one, wherever they change.
  String _keyOf(_Source from, _Source to, Iterable<Leg> rides) {
    int place(bool Function(_Source) isThere) => sources.indexWhere(isThere);
    final start = place((other) => _isSamePlace(other.start, from.start));
    final end = place((other) => _isSamePlace(other.end, to.end));
    return '$start>$end ${_trainsOf(rides)}';
  }

  /// [ride] as boarded, but got off [to], where another plan leaves its
  /// train: cut from whichever plan's ride on it has both stops. Null when
  /// none has, as when that plan gets off before this one gets on.
  Leg? _rideOn(Leg ride, {required TransitPlace to}) {
    if (_isSameStop(ride.to, to)) return ride;
    final train = GraphRide.trainOf(ride);
    for (final leg in [ride, for (final source in sources) ...source.rides]) {
      if (GraphRide.trainOf(leg) != train) continue;
      final cut = leg.sliceBetween(ride.from, to);
      if (cut.sourceJson == null) continue;
      if (_isSameStop(cut.from, ride.from) && _isSameStop(cut.to, to)) {
        return cut;
      }
    }
    return null;
  }
}

/// Whether [a] and [b] board the same train at the same stop, wherever each
/// gets off.
bool isBoardedAs(Leg a, Leg b) =>
    GraphRide.trainOf(a) == GraphRide.trainOf(b) && _isSameStop(a.from, b.from);

/// Where a way leaves the open journey for another train: [offOpen] and
/// [off] are the last ride both take, among the legs of the open journey and
/// of the way, [ride] is the one the way boards next, its leg [at].
typedef Parting = ({int offOpen, int off, Leg ride, int at});

/// Where [way] leaves [open]: after the rides both start with, at the stop
/// [way] gets off the last of them. Null when they share no first ride, or
/// [way] boards nothing after.
Parting? partingOf(TripWay open, TripWay way) {
  final here = open.rides;
  final there = way.rides;
  var shared = 0;
  while (shared < here.length &&
      shared < there.length &&
      GraphRide.trainOf(here[shared]) == GraphRide.trainOf(there[shared])) {
    shared++;
  }
  if (shared == 0 || shared == there.length) return null;
  final legs = way.itinerary.legs;
  return (
    offOpen: open.itinerary.legs.indexOf(here[shared - 1]),
    off: legs.indexOf(there[shared - 1]),
    ride: there[shared],
    at: legs.indexOf(there[shared]),
  );
}

/// Which plans [way] takes, and to which train each is taken before the
/// next goes on from it: "Plan B to ICE 597, then Plan A". Null for a way
/// that is a plan, or that takes a journey without a letter.
String? wayInWords(TripWay way) {
  if (way.isSaved) return null;
  final words = <String>[];
  for (final (i, part) in way.parts.indexed) {
    final letter = part.plan?.letter;
    if (letter == null) return null;
    final shared = i == way.parts.length - 1 ? null : part.rides.lastOrNull;
    words.add(
      shared == null
          ? 'Plan $letter'
          : 'Plan $letter to ${barNamesOf(shared).firstOrNull ?? 'the ride'}',
    );
  }
  return words.join(', then ');
}
