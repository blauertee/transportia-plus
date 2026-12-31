import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals, setEquals;

import '../models/itinerary.dart';
import '../models/transitous/itinerary_id.dart';
import 'geo_utils.dart';
import 'itinerary_leg_utils.dart' show isPlaceholderEndpointName;
import 'trip_repair.dart' show isRenumberedRide;

/// The shortest a ride is drawn, whatever the zoom: room for its line name.
const double _kMinRideHeight = 20;

/// The least room between getting off and getting on again in one column:
/// room for the station name hung under the first ride.
const double _kMinChangeHeight = 16;

/// The least of a ride's bar left in view beside the name of a stop somebody
/// gets off or on at along the way: enough to see that the train goes on.
const double _kMinBarInView = 8;

/// Stretching under this many pixels goes unmarked on the axis: too little
/// to mislead anyone about a duration.
const double _kNoticeableStretch = 12;

/// Stretched gaps closer than this many pixels are marked as one span.
const double _kSpanMergeGap = 40;

/// How far two boxes may reach into each other's height and still count as
/// one above the other.
const double _kBoxSlack = 3;

/// Bounds for the fitted zoom, in pixels per minute.
const double _kMinPxPerMinute = 0.2;
const double _kMaxPxPerMinute = 12;

/// Time allowed between getting off one ride and boarding the next where
/// the app joins two journeys. A search that starts at a station counts the
/// traveller as already standing on the platform, so without it the first
/// results are changes nobody could make.
const Duration kChangeMargin = Duration(minutes: 3);

/// How far the place between two journeys may be from the stations either
/// side of it and still be the station: further, and the rider goes
/// somewhere there, which joining at the stations would skip.
const double kStopoverMeters = 200;

/// A station, as a change sees it: platforms of one station are one place.
class GraphStation {
  const GraphStation({
    required this.id,
    required this.name,
    this.lat,
    this.lon,
  });

  /// The parent station's id when the feed gives one, else the stop's.
  /// Feed-prefixed, as a via stop has to be sent.
  final String id;
  final String name;

  /// Null when nothing said where it is.
  final double? lat;
  final double? lon;

  /// [id] without its feed prefix. Two feeds can both cover a station —
  /// Südkreuz is `de-VBB_de:11000:900058101` to the S-Bahn and
  /// `de-DELFI_de:11000:900058101` to the ICE — and a change between them
  /// is still a change at one station.
  String get key {
    final feedEnd = id.indexOf('_');
    return feedEnd < 0 ? id : id.substring(feedEnd + 1);
  }

  factory GraphStation.of(Leg leg, {required bool arriving}) =>
      GraphStation.ofPlace(arriving ? leg.to : leg.from);

  factory GraphStation.ofPlace(TransitPlace place) => GraphStation(
    id: place.parentId ?? place.stopId ?? place.name,
    name: place.name,
    lat: place.lat,
    lon: place.lon,
  );

  /// The number a country gives the station, whichever feed and platform
  /// [id] is of: `de:08111:6115` of `de-DELFI_de:08111:6115:8:16`.
  static final RegExp _stationNumber = RegExp(
    r'ch:1:sloid:\d+|[a-z]{2}:\d+:\d+',
  );

  /// How far apart two feeds, or two platforms, put one station.
  static const double _kStationMeters = 300;

  /// Whether this is [other], also where one was found by the place search
  /// and one is a stop of a journey: those often come from different feeds,
  /// with a platform's id for the station's, or numbers and names that have
  /// nothing in common.
  bool isAt(GraphStation other) {
    if (key == other.key) return true;
    final number = _stationNumber.stringMatch(id);
    if (number != null && number == _stationNumber.stringMatch(other.id)) {
      return true;
    }
    final (lat, lon) = (this.lat, this.lon);
    final (otherLat, otherLon) = (other.lat, other.lon);
    if (lat == null || lon == null || otherLat == null || otherLon == null) {
      return name == other.name;
    }
    return coordinateDistanceInMeters(lat, lon, otherLat, otherLon) <=
        _kStationMeters;
  }
}

/// Something drawn across one or more neighbouring result columns, centred
/// across them: what the columns are spaced around.
abstract interface class GraphSpan {
  int get firstColumn;
  int get lastColumn;

  /// Horizontal position in result columns.
  double get slot;
}

/// One train, drawn once across the results side by side that take it,
/// from where the first of them gets on to where the last gets off.
///
/// Results that take it with others in between get a bar each: a bar
/// across them would run through the columns between, over their own rides.
class GraphRide implements GraphSpan {
  GraphRide._(this.train, this.leg) : key = keyOf(leg);

  /// [trainOf] the rides drawn as this bar.
  final String train;

  /// The first result's ride on it: what the bar is named and coloured by.
  final Leg leg;

  /// [keyOf] [leg]: what the bar is known by, for badges and names.
  final String key;

  /// Each result's own ride on it, by index into
  /// [JourneyGraph.itineraries]: where that result gets on and off.
  final Map<int, Leg> _legs = {};

  /// Indexes into [JourneyGraph.itineraries] of the results it is drawn
  /// for: neighbouring columns.
  final List<int> itineraries = [];

  /// Horizontal position in result columns. Fractional when shared: the
  /// ride sits centred under (or over) every result that takes it.
  @override
  double slot = 0;

  /// The first and last of [itineraries], the columns it is centred across.
  @override
  int get firstColumn => itineraries.reduce(math.min);
  @override
  int get lastColumn => itineraries.reduce(math.max);

  /// Result [itinerary]'s ride on it.
  Leg legOf(int itinerary) => _legs[itinerary]!;

  /// The rides drawn as this bar, one per result.
  Iterable<Leg> get legs => _legs.values;

  /// [keyOf] every ride drawn as this bar: a lock on any of them is a lock
  /// on the bar.
  Set<String> get keys => {for (final leg in legs) keyOf(leg)};

  /// Where the first of its results gets on, and the last gets off: the
  /// bar's top and bottom.
  DateTime get start =>
      legs.map((leg) => leg.startTime).reduce((a, b) => a.isBefore(b) ? a : b);
  DateTime get end =>
      legs.map((leg) => leg.endTime).reduce((a, b) => a.isAfter(b) ? a : b);

  void _add(int itinerary, Leg leg) {
    itineraries.add(itinerary);
    _legs[itinerary] = leg;
  }

  static String keyOf(Leg leg) =>
      '${leg.tripId}|${leg.from.stopId}|${leg.to.stopId}';

  /// The train [leg] is a stretch of, wherever it is boarded: its trip.
  /// A ride without a trip id is only ever itself.
  static String trainOf(Leg leg) => leg.tripId ?? keyOf(leg);
}

/// Getting off one ride and onto the next, in the results that do.
class GraphChange {
  GraphChange(this.from, this.to, this.off, this.on);

  final GraphRide from;
  final GraphRide to;

  /// The rides themselves: where [from] is got off, and [to] got on.
  final Leg off;
  final Leg on;

  /// Indexes into [JourneyGraph.itineraries] of the results that make it.
  final List<int> itineraries = [];

  GraphStation get alighting => GraphStation.of(off, arriving: true);
  GraphStation get boarding => GraphStation.of(on, arriving: false);

  /// A walk to another station, rather than a change of platform.
  ///
  /// Matched by name as well as by id: where two feeds meet, one station
  /// can carry an unrelated id in each (Ulm Hbf from Bavaria and from
  /// Baden-Württemberg).
  bool get changesStation =>
      alighting.key != boarding.key && alighting.name != boarding.name;

  /// Whether [from] is got off where its bar ends, rather than where others
  /// stay on.
  bool get isAtEnd => !off.endTime.isBefore(from.end);

  /// Whether others are on [to] already where it is got on.
  bool get isPartwayOn => on.startTime.isAfter(to.start);
}

/// Where a station is named on the graph, at [time].
///
/// Where a bar ends, or starts, the name is under it, or [above]. Where others
/// stay on the train, the way off or on is a curve at the bar's [side], and the
/// name is on that.
class GraphStationName {
  GraphStationName._(
    this.station,
    this.ride,
    this.time, {
    required this.above,
    this.side = 0,
    this.span,
    List<int>? itineraries,
  }) : itineraries = itineraries ?? ride.itineraries;

  final GraphStation station;

  /// The ride got on or off there.
  final GraphRide ride;
  final DateTime time;
  final bool above;

  /// Left (-1) or right (1) of the bar, on the way that leads off or on there;
  /// 0 on the bar's own line.
  final int side;

  /// What it is centred on; null right beside the bar, where the way that it
  /// names has no column of its own.
  final GraphSpan? span;

  /// The results that get on or off there.
  final List<int> itineraries;

  bool get isUnderBar => side == 0 && !above && time.isAtSameMomentAs(ride.end);
}

/// A piece of a ride's bar between two stops named on it, or its ends: from
/// [from], with a name hung [under] that time, to [to], with one [over] that.
typedef BarGap = ({DateTime from, DateTime to, bool under, bool over});

/// One end of a result: where it leaves from or gets to, and the way on
/// foot (or by bike, or car) between there and its first or last ride.
///
/// Drawn in the columns of the results it is the end of, at the time they
/// leave or arrive, so that time reads off the axis, and joined to the ride
/// by a street spline when the way there takes any time at all.
sealed class GraphEnd implements GraphSpan {
  GraphEnd._(this.ride, this.leg, this.time, this.streetLegs);

  /// The first ride of the results leaving here, or the last of those
  /// arriving.
  final GraphRide ride;

  /// Their own ride on it: where they get on or off it.
  final Leg leg;
  final DateTime time;

  /// Indexes into [JourneyGraph.itineraries] of the results that end here.
  final List<int> itineraries = [];

  /// The way between this end and [ride], as the first result through here
  /// goes it: empty when the result starts or ends on the ride itself.
  final List<Leg> streetLegs;

  /// How long the way between this end and [ride] takes, not counting any
  /// wait for the ride.
  Duration get streetTime =>
      Duration(seconds: streetLegs.fold(0, (sum, leg) => sum + leg.duration));

  /// The leg the way is made by: on a bike, car or scooter where one is used,
  /// else null, on foot.
  Leg? get riddenLeg =>
      streetLegs.where((leg) => leg.mode != 'WALK').firstOrNull;

  @override
  int get firstColumn => itineraries.reduce(math.min);
  @override
  int get lastColumn => itineraries.reduce(math.max);
  @override
  double get slot => (firstColumn + lastColumn) / 2;

  /// The time zone of the place, whose clock [time] is shown by.
  String? get tz;

  /// When the results get on [ride] here, or off it.
  DateTime get rideTime;

  /// The station they get on at, or off at.
  GraphStation get station;

  /// Whether there is a way between this end and [ride] that takes time:
  /// a walk to the first station, or from the last.
  bool get hasStreetLeg;

  /// Whether it is drawn in its own columns rather than on [ride]: its
  /// results get on a shared train partway along, or off it. Its station is
  /// named beside the bar then, not over the bar's own name.
  bool get besideRide => slot != ride.slot && (!hasStreetLeg || isPartway);

  /// Whether others are on [ride] both before and after they get on or off.
  bool get isPartway =>
      rideTime.isAfter(ride.start) && rideTime.isBefore(ride.end);
}

/// Where a result starts: above its first ride, at the time it leaves.
final class GraphDeparture extends GraphEnd {
  GraphDeparture._(super.ride, super.leg, super.time, super.streetLegs)
    : super._();

  @override
  String? get tz => (streetLegs.firstOrNull ?? leg).from.tz;

  @override
  DateTime get rideTime => leg.startTime;

  @override
  GraphStation get station => GraphStation.of(leg, arriving: false);

  @override
  bool get hasStreetLeg => time.isBefore(rideTime);
}

/// Where a result ends: under its last ride, at the time it reaches the
/// destination.
final class GraphArrival extends GraphEnd {
  GraphArrival._(super.ride, super.leg, super.time, super.streetLegs)
    : super._();

  @override
  String? get tz => (streetLegs.lastOrNull ?? leg).to.tz;

  @override
  DateTime get rideTime => leg.endTime;

  @override
  GraphStation get station => GraphStation.of(leg, arriving: true);

  @override
  bool get hasStreetLeg => time.isAfter(rideTime);
}

/// The results of one search as a single graph: every ride once, laid out
/// in result columns, joined by changes.
class JourneyGraph {
  JourneyGraph._(
    this.itineraries,
    this.rides,
    this.changes,
    this.departures,
    this.arrivals,
    this.events,
  );

  /// Ordered by departure, earliest first: that is the column order.
  final List<Itinerary> itineraries;
  final List<GraphRide> rides;
  final List<GraphChange> changes;
  final List<GraphDeparture> departures;
  final List<GraphArrival> arrivals;

  /// Every departure and arrival, in order: where the scale may bend.
  final List<DateTime> events;

  /// Where each station is named: where each change gets off, and where it
  /// gets on when that is a different station, and where the results get on
  /// first and off last. Once per station, place and time.
  late final List<GraphStationName> stationNames = _nameStations();

  /// The [stationNames] on each ride's bar.
  late final Map<GraphRide, List<GraphStationName>> _namesOn = {
    for (final ride in rides)
      ride: [
        for (final name in stationNames)
          if (name.ride == ride && name.side == 0) name,
      ],
  };

  int get columnCount => itineraries.length;
  DateTime get start => events.first;
  DateTime get end => events.last;

  /// When the first result to get there gets there.
  DateTime get firstArrival => itineraries
      .map((it) => it.endTime)
      .reduce((a, b) => a.isBefore(b) ? a : b);

  factory JourneyGraph.build(List<Itinerary> results) {
    final itineraries = _byDeparture(
      results.where((it) => it.hasTransit).toList(),
    );

    // A train carries on from the column before when that result takes
    // it too, wherever it gets on; otherwise it starts a bar of its own.
    final byTrain = <String, GraphRide>{};
    final rides = <GraphRide>[];
    final changes = <(GraphRide, GraphRide, String, String), GraphChange>{};
    final departures = <(GraphRide, DateTime, DateTime), GraphDeparture>{};
    final arrivals = <(GraphRide, DateTime, DateTime), GraphArrival>{};
    for (var i = 0; i < itineraries.length; i++) {
      final legs = itineraries[i].legs.where((leg) => leg.isRide).toList();
      GraphRide? previous;
      final onto = <GraphRide>[];
      for (final leg in legs) {
        final train = GraphRide.trainOf(leg);
        var ride = byTrain[train];
        if (ride == null || ride.lastColumn != i - 1) {
          ride = byTrain[train] = GraphRide._(train, leg);
          rides.add(ride);
        }
        ride._add(i, leg);
        onto.add(ride);
        if (previous != null) {
          final off = previous.legOf(i);
          changes
              .putIfAbsent((
                previous,
                ride,
                GraphRide.keyOf(off),
                GraphRide.keyOf(leg),
              ), () => GraphChange(previous!, ride!, off, leg))
              .itineraries
              .add(i);
        }
        previous = ride;
      }
      final (first, last) = (onto.first, onto.last);
      final (boards, alights) = (legs.first, legs.last);
      final start = itineraries[i].startTime;
      departures
          .putIfAbsent(
            (first, boards.startTime, start),
            () => GraphDeparture._(
              first,
              boards,
              start,
              itineraries[i].firstMileLegs,
            ),
          )
          .itineraries
          .add(i);
      final arrival = itineraries[i].endTime;
      arrivals
          .putIfAbsent(
            (last, alights.endTime, arrival),
            () => GraphArrival._(
              last,
              alights,
              arrival,
              itineraries[i].lastMileLegs,
            ),
          )
          .itineraries
          .add(i);
    }

    for (final ride in rides) {
      ride.slot = (ride.firstColumn + ride.lastColumn) / 2;
    }

    final events = <DateTime>{
      for (final ride in rides)
        for (final leg in ride.legs) ...[leg.startTime, leg.endTime],
      for (final departure in departures.values) departure.time,
      for (final arrival in arrivals.values) arrival.time,
    }.toList()..sort();

    return JourneyGraph._(
      itineraries,
      rides,
      changes.values.toList(),
      departures.values.toList(),
      arrivals.values.toList(),
      events,
    );
  }

  /// [results] in departure order, except that each result goes next to
  /// the one placed before it that it shares the most trains with: a
  /// shared train is drawn once across the columns side by side that take
  /// it, and once more past each column between them that does not. A
  /// result that shares nothing with the last one placed is the earliest
  /// left.
  static List<Itinerary> _byDeparture(List<Itinerary> results) {
    Set<String> rides(Itinerary it) => {
      for (final leg in it.legs)
        if (leg.isRide) GraphRide.trainOf(leg),
    };
    final left = [...results]
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final ordered = <Itinerary>[];
    while (left.isNotEmpty) {
      var next = left.first;
      if (ordered.isNotEmpty) {
        final previous = rides(ordered.last);
        var most = 0;
        // Earliest first, so a tie keeps departure order.
        for (final it in left) {
          final shared = rides(it).intersection(previous).length;
          if (shared > most) {
            most = shared;
            next = it;
          }
        }
      }
      ordered.add(next);
      left.remove(next);
    }
    return ordered;
  }

  List<GraphStationName> _nameStations() {
    final seen = <(String, double, int)>{};
    final names = <GraphStationName>[];
    void add(
      GraphStation station,
      GraphRide ride,
      DateTime time, {
      required bool above,
      GraphSpan? beside,
      List<int>? itineraries,
    }) {
      final slot = (beside ?? ride).slot;
      if (!seen.add((station.key, slot, time.millisecondsSinceEpoch))) return;
      names.add(
        GraphStationName._(
          station,
          ride,
          time,
          above: above,
          side: beside == null ? 0 : (slot - ride.slot).sign.toInt(),
          span: beside ?? ride,
          itineraries: itineraries,
        ),
      );
    }

    // One name for all that get off together to the same side.
    final early = <(GraphRide, DateTime, String, int), List<GraphChange>>{};
    for (final change in changes) {
      if (!change.isAtEnd) {
        final at = (change.from, change.off.endTime, change.alighting.key);
        early
            .putIfAbsent((at.$1, at.$2, at.$3, sideOf(change)), () => [])
            .add(change);
      } else if (!isNamedAtBoarding(change)) {
        add(change.alighting, change.from, change.off.endTime, above: false);
      }
      if (change.changesStation) {
        final joins = change.isPartwayOn && change.from.slot != change.to.slot;
        add(
          change.boarding,
          change.to,
          change.on.startTime,
          above: true,
          beside: joins && change.isAtEnd ? change.from : null,
          itineraries: joins ? change.itineraries : null,
        );
      }
    }
    for (final MapEntry(key: (ride, time, station, side), value: together)
        in early.entries) {
      // With those that are there already.
      final ends = arrivals.where(
        (end) =>
            end.ride == ride &&
            end.besideRide &&
            end.rideTime.isAtSameMomentAs(time) &&
            end.station.key == station &&
            (end.slot - ride.slot).sign == side,
      );
      final columns = <GraphSpan>[
        for (final change in together) ?columnOf(change),
        ...ends,
      ]..sort((a, b) => (a.slot * side).compareTo(b.slot * side));
      for (final end in ends) {
        seen.add((station, end.slot, time.millisecondsSinceEpoch));
      }
      names.add(
        GraphStationName._(
          together.first.alighting,
          ride,
          time,
          above: false,
          side: side,
          span: columns.firstOrNull,
          itineraries: [
            for (final change in together) ...change.itineraries,
            for (final end in ends) ...end.itineraries,
          ],
        ),
      );
    }
    for (final end in [...departures, ...arrivals]) {
      add(
        end.station,
        end.ride,
        end.rideTime,
        above: end is GraphDeparture,
        beside: end.besideRide ? end : null,
        itineraries: end.besideRide ? end.itineraries : null,
      );
    }
    return names;
  }

  /// To which side of its bar [change] leaves a train that goes on: where the
  /// next ride is. Where that is more or less straight below, the side where
  /// the fewest get off after it, whose ways it would cross.
  int sideOf(GraphChange change) {
    final GraphChange(:from, :to) = change;
    if (_isClearOf(from, to)) return (to.slot - from.slot).sign.toInt();
    // Left before this one gets there: it stands on the right.
    if (!to.start.isAfter(change.off.endTime)) return 1;
    var later = 0.0, together = 0.0;
    for (final (ride, time, slot) in [
      for (final other in changes)
        (other.from, other.off.endTime, other.to.slot),
      for (final end in arrivals) (end.ride, end.rideTime, end.slot),
    ]) {
      if (ride != from || time.isBefore(change.off.endTime)) continue;
      final side = (slot - from.slot).sign;
      if (time.isAfter(change.off.endTime)) {
        later += side;
      } else {
        together += side;
      }
    }
    return later < 0 || later == 0 && together > 0 ? 1 : -1;
  }

  /// The ride in whose column a [change] off a train that goes on turns down
  /// and is named: the next one, unless that is straight below, or there
  /// already.
  GraphRide? columnOf(GraphChange change) {
    final GraphChange(:from, :to) = change;
    final isFree = to.start.isAfter(change.off.endTime);
    return isFree && !change.isPartwayOn && _isClearOf(from, to) ? to : null;
  }

  /// Whether the columns can be spaced so that [to] is beside [from]. They are
  /// placed from the left, and what is right of a bar has to move with its last
  /// column for that.
  static bool _isClearOf(GraphRide from, GraphRide to) =>
      to.slot < from.slot ||
      to.slot > from.slot && to.lastColumn >= from.lastColumn;

  /// Whether [change] stays at a station already named where it gets on,
  /// because some result sets off on that ride there: the name under the
  /// ride it changes from would say the same again.
  bool isNamedAtBoarding(GraphChange change) =>
      !change.changesStation &&
      departures.any(
        (departure) =>
            departure.ride == change.to &&
            !departure.besideRide &&
            departure.rideTime == change.on.startTime,
      );

  /// The pieces of [ride]'s bar between [from] and [to] that the stops named on
  /// it leave: all of it where there are none.
  List<BarGap> gapsOn(GraphRide ride, DateTime from, DateTime to) {
    final names = _namesOn[ride] ?? const <GraphStationName>[];
    bool isNamed(DateTime at, {required bool above}) => names.any(
      (name) => name.above == above && name.time.isAtSameMomentAs(at),
    );
    final cuts = {
      for (final name in names)
        if (name.time.isAfter(from) && name.time.isBefore(to)) name.time,
    }.toList()..sort();
    final bounds = [from, ...cuts, to];
    return [
      for (var i = 1; i < bounds.length; i++)
        (
          from: bounds[i - 1],
          to: bounds[i],
          under: isNamed(bounds[i - 1], above: false),
          over: isNamed(bounds[i], above: true),
        ),
    ];
  }

  /// The zoom at which [until] lands [height] below [from], or below the
  /// first departure.
  ///
  /// Found by bisection rather than solved: the stretching [GraphScale]
  /// adds does not shrink in proportion to the zoom.
  double fitPxPerMinute(
    DateTime until,
    double height, {
    DateTime? from,
    RideBadges badges = const RideBadges(),
    GraphLine? line,
  }) {
    final top = from ?? start;
    var low = _kMinPxPerMinute, high = _kMaxPxPerMinute;
    for (var i = 0; i < 24; i++) {
      final mid = (low + high) / 2;
      final scale = GraphScale(this, mid, badges: badges, line: line);
      if (scale.yOf(until) - scale.yOf(top) > height) {
        high = mid;
      } else {
        low = mid;
      }
    }
    return low;
  }
}

/// Something drawn on a ride or an end, for spacing the columns: [left]
/// and [right] of its centre line, [top] to [bottom] down the graph, in
/// pixels.
class GraphBox {
  const GraphBox(
    this.span, {
    required this.left,
    required this.right,
    required this.top,
    required this.bottom,
  });

  final GraphSpan span;
  final double left;
  final double right;
  final double top;
  final double bottom;

  /// Whether the two reach the same height, by more than a sliver: the
  /// rounded ends of bars and the padding round names can touch.
  bool overlapsInTime(GraphBox other) =>
      top < other.bottom - _kBoxSlack && other.top < bottom - _kBoxSlack;
}

/// Where each column's centre goes, from 0 for the first.
///
/// Each column sits as close to the one before as [minGaps] allows (an
/// entry per column, the first unused), and then as far further right as
/// it takes to keep [margin] between any two [boxes] that sit side by side:
/// columns are only as wide as what is beside them at the same time, not
/// as the widest thing anywhere.
///
/// One pass, left to right. A ride shared by several results is centred
/// across them, so it moves with the last of them, and is settled with it.
/// Two that end in the same column move together from then on: how far
/// apart they are is settled where the later of them starts.
List<double> packColumns(
  int count,
  List<GraphBox> boxes, {
  required List<double> minGaps,
  required double margin,
}) {
  if (count == 0) return const [];
  final byLast = <int, List<GraphBox>>{};
  final byFirst = <int, List<GraphBox>>{};
  for (final box in boxes) {
    byLast.putIfAbsent(box.span.lastColumn, () => []).add(box);
    byFirst.putIfAbsent(box.span.firstColumn, () => []).add(box);
  }
  final xs = <double>[0];
  // A box's centre as a * x + c, where x is the column being placed. For a
  // box that ends further on, the part still to come is left out: it is
  // the same for another that ends there too.
  (double, double) centre(GraphBox box, int column) {
    final first = box.span.firstColumn, last = box.span.lastColumn;
    if (last < column) return (0, (xs[first] + xs[last]) / 2);
    if (first >= column) return (1, 0);
    return (0.5, xs[first] / 2);
  }

  final settled = <GraphBox>[];
  for (var column = 1; column < count; column++) {
    var x = xs[column - 1] + minGaps[column];
    final placing = byLast[column] ?? const <GraphBox>[];
    settled.addAll(byLast[column - 1] ?? const <GraphBox>[]);
    // Each box against those it is now settled against: those placed with
    // it, and those ending where it does, further on.
    final pairs = [
      for (final box in placing) (box, [...settled, ...placing]),
      for (final box in byFirst[column] ?? const <GraphBox>[])
        if (box.span.lastColumn > column) (box, byLast[box.span.lastColumn]!),
    ];
    for (final (box, others) in pairs) {
      for (final other in others) {
        if (other.span == box.span ||
            other.span.slot == box.span.slot ||
            !box.overlapsInTime(other)) {
          continue;
        }
        final (left, right) = other.span.slot < box.span.slot
            ? (other, box)
            : (box, other);
        final (aLeft, cLeft) = centre(left, column);
        final (aRight, cRight) = centre(right, column);
        // Moving this column right only helps when it moves the right box
        // further than the left one.
        if (aRight <= aLeft) continue;
        final room = left.right + right.left + margin;
        x = math.max(x, (room - (cRight - cLeft)) / (aRight - aLeft));
      }
    }
    xs.add(x);
  }
  return xs;
}

/// What the scale makes room for beside the names. Rides with a badge on the
/// bottom corner of their bar: a bar tall enough to hold the badge clear of
/// its name, and the badge's [overhang] below the bar before the station name
/// there. And the mark on a change that is missed or tight, below that name.
class RideBadges {
  const RideBadges({
    this.keys = const {},
    this.rideHeight = 0,
    this.overhang = 0,
    this.heights = const {},
    this.marked = const {},
    this.markRoom = 0,
    this.nameRoom = _kMinChangeHeight,
  });

  final Set<String> keys;
  final double rideHeight;
  final double overhang;

  /// The changes with a mark on them, and the room that takes.
  final Set<GraphChange> marked;
  final double markRoom;

  /// What a station's name takes, at the rider's text size.
  final double nameRoom;

  /// The least a ride's bar can be to hold its name, by [GraphRide.key],
  /// for any taller than the shortest bar. A badge adds to it.
  final Map<String, double> heights;

  @override
  bool operator ==(Object other) =>
      other is RideBadges &&
      other.rideHeight == rideHeight &&
      other.overhang == overhang &&
      other.nameRoom == nameRoom &&
      identical(other.heights, heights) &&
      setEquals(other.keys, keys) &&
      setEquals(other.marked, marked);

  @override
  int get hashCode =>
      Object.hash(rideHeight, overhang, keys.length, marked.length);
}

/// A line across the graph at a time, which the scale makes room above for
/// what is written under the arrivals before it.
class GraphLine {
  const GraphLine(this.time, {required this.roomBelow});

  final DateTime time;

  /// The room an arrival needs between itself and the line.
  final double Function(GraphArrival arrival) roomBelow;
}

/// Time to height at one zoom: linear, except where text would not fit.
///
/// At [pxPerMinute] a four-minute hop can be a few pixels tall, too short for
/// its line name or for the station name under it. Rather than give up on a
/// linear axis, the scale stretches just those stretches of time, between
/// two consecutive events, by just enough; the rest stays to scale. A
/// stretched stretch is flagged so the axis can show it is not to scale.
class GraphScale {
  factory GraphScale(
    JourneyGraph graph,
    double pxPerMinute, {
    RideBadges badges = const RideBadges(),
    GraphLine? line,
  }) {
    final lineAt = line == null ? null : _eventAt(graph, line.time);
    final events = {...graph.events, ?lineAt}.toList()..sort();
    final index = {for (var i = 0; i < events.length; i++) events[i]: i};
    // Each constraint: from one event to a later one, at least so much room.
    final needs = <int, List<(int, double)>>{};
    void need(DateTime from, DateTime to, double room) {
      // A change that cannot be made boards before the ride into it gets
      // in; there is no gap to make room in.
      if (index[from]! >= index[to]!) return;
      needs.putIfAbsent(index[to]!, () => []).add((index[from]!, room));
    }

    final nameRoom = badges.nameRoom;
    for (final ride in graph.rides) {
      _needOnBar(graph, ride, badges, need);
      // Under the last stop, the next bar in its place: that of a result that
      // got off earlier is joined to it by no change.
      for (final next in graph.rides) {
        final isInPlace = next != ride && next.slot == ride.slot;
        if (!isInPlace || next.start.isBefore(ride.end)) continue;
        need(ride.end, next.start, nameRoom);
      }
    }
    for (final change in graph.changes) {
      // Only where the station name would run into the next ride: in the
      // same column, or close enough to overlap it. A mark needs its place
      // wherever that is.
      final isMarked = badges.marked.contains(change);
      final isAcross = (change.from.slot - change.to.slot).abs() >= 1;
      final isOnCurve = !change.isAtEnd || change.isPartwayOn;
      if (isAcross && !isMarked && !isOnCurve) continue;
      final room =
          (change.changesStation ? 2 * nameRoom : nameRoom) +
          (isMarked ? badges.markRoom : 0) +
          (change.isAtEnd && badges.keys.contains(change.from.key)
              ? badges.overhang
              : 0);
      need(change.off.endTime, change.on.startTime, room);
    }

    // A street leg leaves room between its end and the ride for the
    // station name there, the node at its end, and how long it takes.
    final streetRoom = nameRoom + 2 * _kMinChangeHeight;
    for (final departure in graph.departures) {
      if (!departure.hasStreetLeg) continue;
      need(departure.time, departure.rideTime, streetRoom);
    }
    for (final arrival in graph.arrivals) {
      if (!arrival.hasStreetLeg) continue;
      need(arrival.rideTime, arrival.time, streetRoom);
    }

    if (line != null && lineAt != null) {
      for (final arrival in graph.arrivals) {
        if (!arrival.time.isBefore(lineAt)) continue;
        need(arrival.time, lineAt, line.roomBelow(arrival));
      }
    }

    final ys = <double>[];
    final stretched = <double>[];
    for (var i = 0; i < events.length; i++) {
      if (i == 0) {
        ys.add(0);
        stretched.add(0);
        continue;
      }
      final minutes = events[i].difference(events[i - 1]).inSeconds / 60;
      final linear = ys.last + minutes * pxPerMinute;
      var y = linear;
      for (final (from, room) in needs[i] ?? const <(int, double)>[]) {
        y = math.max(y, ys[from] + room);
      }
      ys.add(y);
      stretched.add(y - linear);
    }
    return GraphScale._(pxPerMinute, events, ys, stretched);
  }

  /// The room [ride]'s bar needs, by [need]: for its name wherever a result is
  /// on it, clear of the stops others get off or on at, and to be seen beside
  /// each of those.
  ///
  /// Whichever result is selected, so that picking another moves nothing.
  static void _needOnBar(
    JourneyGraph graph,
    GraphRide ride,
    RideBadges badges,
    void Function(DateTime from, DateTime to, double room) need,
  ) {
    final height = badges.heights[ride.key] ?? _kMinRideHeight;
    final isBadged = badges.keys.contains(ride.key);
    double besideNames(BarGap gap) =>
        ((gap.under ? 1 : 0) + (gap.over ? 1 : 0)) * badges.nameRoom +
        (isBadged && gap.to == ride.end
            ? badges.rideHeight - _kMinRideHeight
            : 0);

    for (final gap in graph.gapsOn(ride, ride.start, ride.end)) {
      if (!gap.under && !gap.over) continue;
      need(gap.from, gap.to, besideNames(gap) + _kMinBarInView);
    }

    // The names beside it are clear of each other, and a piece of the bar shows
    // between any two ways off or on.
    final beside = [
      for (final name in graph.stationNames)
        if (name.ride == ride && name.side != 0) name,
    ]..sort((a, b) => a.time.compareTo(b.time));
    for (final (i, name) in beside.indexed) {
      need(ride.start, name.time, _kMinBarInView);
      need(name.time, ride.end, _kMinBarInView);
      for (final next in beside.skip(i + 1)) {
        final isSameSide = next.side == name.side;
        need(
          name.time,
          next.time,
          isSameSide ? badges.nameRoom : _kMinBarInView,
        );
      }
    }

    // The shortest first: what has room for the name then does for all the
    // longer stretches it is part of. Where none has, the one that takes the
    // least stretching gets it.
    final stretches = [
      (ride.start, ride.end),
      for (final leg in ride.legs) (leg.startTime, leg.endTime),
    ]..sort((a, b) => a.$2.difference(a.$1).compareTo(b.$2.difference(b.$1)));
    final named = <BarGap>{};
    for (final (from, to) in stretches) {
      final gaps = graph.gapsOn(ride, from, to);
      if (gaps.any(named.contains)) continue;
      final longest = gaps.reduce(
        (a, b) => b.to.difference(b.from) > a.to.difference(a.from) ? b : a,
      );
      named.add(longest);
      need(longest.from, longest.to, besideNames(longest) + height);
    }
  }

  GraphScale._(this.pxPerMinute, this._events, this._ys, this._stretched);

  /// The event of [graph] at [time], or [time] itself where there is none.
  /// Null outside the results, where there is nothing to make room between.
  static DateTime? _eventAt(JourneyGraph graph, DateTime time) {
    if (time.isBefore(graph.start) || time.isAfter(graph.end)) return null;
    return graph.events.where((at) => at.isAtSameMomentAs(time)).firstOrNull ??
        time;
  }

  final double pxPerMinute;
  final List<DateTime> _events;
  final List<double> _ys;

  /// How many pixels the gap ending at each event was stretched past linear.
  final List<double> _stretched;

  double get height => _ys.isEmpty ? 0 : _ys.last;

  /// Vertical position of [time], from 0 at the first departure.
  double yOf(DateTime time) {
    if (_events.isEmpty || !time.isAfter(_events.first)) return 0;
    if (!time.isBefore(_events.last)) {
      return _ys.last +
          time.difference(_events.last).inSeconds / 60 * pxPerMinute;
    }
    final hi = _events.indexWhere((event) => !event.isBefore(time));
    if (_events[hi] == time) return _ys[hi];
    final lo = hi - 1;
    final span = _events[hi].difference(_events[lo]).inSeconds;
    final into = time.difference(_events[lo]).inSeconds;
    return _ys[lo] + (_ys[hi] - _ys[lo]) * into / span;
  }

  /// The time drawn at [y]: the inverse of [yOf], for keeping the moment
  /// under the fingers still while zooming.
  DateTime timeAt(double y) {
    if (_events.isEmpty || y <= 0) return _events.first;
    if (y >= _ys.last) {
      final minutes = (y - _ys.last) / pxPerMinute;
      return _events.last.add(Duration(seconds: (minutes * 60).round()));
    }
    final hi = _ys.indexWhere((at) => at >= y);
    final lo = hi - 1;
    final fraction = (y - _ys[lo]) / (_ys[hi] - _ys[lo]);
    final span = _events[hi].difference(_events[lo]).inSeconds;
    return _events[lo].add(Duration(seconds: (span * fraction).round()));
  }

  /// The stretches drawn noticeably taller than their time, as (top,
  /// bottom) pairs: runs of stretched gaps merged, and runs that gained
  /// only a few pixels left out, so the axis is not marked all over.
  Iterable<(double, double)> get stretchedSpans sync* {
    (double, double)? run;
    for (var i = 1; i < _ys.length; i++) {
      if (_stretched[i] < _kNoticeableStretch) continue;
      final (top, bottom) = (_ys[i - 1], _ys[i]);
      if (run != null && top - run.$2 < _kSpanMergeGap) {
        run = (run.$1, bottom);
        continue;
      }
      if (run != null) yield run;
      run = (top, bottom);
    }
    if (run != null) yield run;
  }
}

/// What the user pinned on the graph: stations to pass through, and how far
/// the journey is fixed.
///
/// Stations become via stops of the next search, beside those the rider
/// searched with (the planner takes up to two; see `viaStopsLeft`). A locked
/// ride fixes the journey up to where it gets off: the next search starts
/// from there, at its arrival, and its results are joined to the fixed part.
/// The planner cannot pin a ride in the middle of a search,
/// which is why a lock reaches back to the start, and why only one ride is
/// locked at a time; see [RideLock].
class JourneyLocks {
  const JourneyLocks({
    this.stationKeys = const {},
    this.rideKeys = const {},
    this.keepsAfter = false,
  });

  /// [GraphStation.key]s.
  final Set<String> stationKeys;

  /// [GraphRide.key]s.
  final Set<String> rideKeys;

  /// Whether a locked ride keeps what comes after it, as catching a ride
  /// does, rather than what comes before it, as a backup from it does.
  final bool keepsAfter;

  bool get isEmpty => stationKeys.isEmpty && rideKeys.isEmpty;

  JourneyLocks toggleStation(String key) => JourneyLocks(
    stationKeys: stationKeys.contains(key)
        ? ({...stationKeys}..remove(key))
        : {...stationKeys, key},
    rideKeys: rideKeys,
    keepsAfter: keepsAfter,
  );
}

/// A journey fixed up to and including the ride [upTo] on [itinerary]:
/// what the graph searches onward from.
class RideLock {
  const RideLock(this.itinerary, this.upTo);

  final Itinerary itinerary;
  final Leg upTo;

  String get key => GraphRide.keyOf(upTo);

  /// Every ride up to and including [upTo].
  List<Leg> get rides {
    final end = _endOf(itinerary, upTo);
    if (end < 0) return const [];
    return [
      for (final leg in itinerary.legs.sublist(0, end + 1))
        if (leg.isRide) leg,
    ];
  }

  /// Every ride after [upTo], as [itinerary] goes on.
  Iterable<Leg> get ridesOn => ridesFrom.skip(1);

  /// Every ride from [upTo] on: what stays when it is a ride to catch.
  List<Leg> get ridesFrom {
    final start = _endOf(itinerary, upTo);
    if (start < 0) return const [];
    return [
      for (final leg in itinerary.legs.sublist(start))
        if (leg.isRide) leg,
    ];
  }
}

int _endOf(Itinerary itinerary, Leg upTo) {
  final key = GraphRide.keyOf(upTo);
  return itinerary.legs.indexWhere(
    (leg) => leg.isRide && GraphRide.keyOf(leg) == key,
  );
}

/// [locked] up to and including [upTo], followed by each of [continuations]:
/// the results of a search from where [upTo] gets off, at its arrival.
///
/// The joined itineraries were never planned as a whole: they carry no
/// server id to share or refresh them by, no fare, which covered only one
/// of the halves, and often no walk between the locked ride and the next,
/// since a search from a station starts on the platform. They are not to
/// be shown as they are: [JourneyGraphService.planWhole] asks the planner
/// for each as one journey.
List<Itinerary> continueAfter(
  Itinerary locked,
  Leg upTo,
  List<Itinerary> continuations,
) {
  final end = _endOf(locked, upTo);
  if (end < 0) return const [];
  return [
    for (final continuation in continuations) _join(locked, end, continuation),
  ];
}

Itinerary _join(Itinerary locked, int end, Itinerary continuation) {
  final legs = [...locked.legs.sublist(0, end + 1), ...continuation.legs];
  final rides = legs.where((leg) => !leg.isStreet).length;
  final transfers = rides > 0 ? rides - 1 : 0;
  final duration = legs.last.endTime.difference(legs.first.startTime);
  return Itinerary(
    duration: duration.inSeconds,
    startTime: legs.first.startTime,
    endTime: legs.last.endTime,
    transfers: transfers,
    legs: legs,
    sourceJson: _joinedSnapshot(locked, end, continuation, transfers),
  );
}

/// The planner's own JSON for the joined legs, or null when either half
/// has none to give.
Map<String, dynamic>? _joinedSnapshot(
  Itinerary locked,
  int end,
  Itinerary continuation,
  int transfers,
) {
  final head = locked.sourceJson?['legs'];
  final tail = continuation.sourceJson?['legs'];
  if (head is! List || tail is! List || tail.isEmpty) return null;
  // Legs and snapshot have to line up for the cut to land in the same
  // place in both.
  if (head.length != locked.legs.length) return null;
  final legs = [...head.sublist(0, end + 1), ...tail];
  final start = (legs.first as Map)['startTime'] as String;
  final finish = (legs.last as Map)['endTime'] as String;
  return {
    'duration': DateTime.parse(
      finish,
    ).difference(DateTime.parse(start)).inSeconds,
    'startTime': start,
    'endTime': finish,
    'transfers': transfers,
    'legs': legs,
  };
}

/// [head] up to and including its ride [upTo], then [tail] from its leg
/// [from] on: two journeys joined at a change, as the graph joins a locked
/// ride to a search on from where it gets off. Null when either ride is
/// not on its journey.
///
/// The legs of [head] after [upTo] and of [tail] before [from] are left
/// out; the planner, asked for the whole by [plannerItineraryId], puts in
/// the walk between.
Itinerary? joinAt(Itinerary head, Leg upTo, Itinerary tail, Leg from) {
  final end = _endOf(head, upTo);
  final start = _endOf(tail, from);
  if (end < 0 || start < 0) return null;
  return _join(head, end, _tailOf(tail, start - 1));
}

/// [first] then [then], as one journey: a saved trip and a journey on from
/// where it ends. With the ride of [first] the planner joins them after,
/// for [JourneyGraphService.planWhole]; null when it is not to be asked.
///
/// Joined where [first]'s last ride gets off and [then]'s first boards,
/// by [joinAt], so the planner can plan and refresh the whole as one
/// journey, working out the walk between the two rides itself: it refuses
/// two street legs in a row, as a walk to where [first] ends and one on
/// from there would be, and reads two rides back to back as staying
/// seated. Where that place is one of its own (see [_passesThrough]),
/// joining at the rides would skip it, so every leg of both is kept
/// instead, and the whole is left to the rides' own refreshes. As it is
/// where either rides nothing.
///
/// The planner names a place it was given as coordinates "END" in [first]
/// and "START" in [then]; kept between, it is called [placeName] instead.
({Itinerary journey, Leg? upTo}) appendJourney(
  Itinerary first,
  Itinerary then, {
  String? placeName,
}) {
  final off = first.legs.where((leg) => leg.isRide).lastOrNull;
  final on = then.legs.where((leg) => leg.isRide).firstOrNull;
  final place = first.legs.last.to;
  if (off != null && on != null && _passesThrough(place, [off.to, on.from])) {
    if (joinAt(first, off, then, on) case final joined?) {
      return (journey: joined, upTo: off);
    }
  }
  final whole = _join(first, first.legs.length - 1, then);
  return (
    journey: placeName == null
        ? whole
        : _namePlace(whole, first.legs.length - 1, placeName),
    upTo: null,
  );
}

/// [journey] with the place between its legs [at] and [at] + 1 called
/// [name] where the planner gave it a placeholder.
Itinerary _namePlace(Itinerary journey, int at, String name) {
  final json = journey.sourceJson;
  final legs = json?['legs'];
  if (json == null || legs is! List || legs.length != journey.legs.length) {
    return journey;
  }
  Map<String, dynamic> renamed(Object? leg, String end) {
    final copy = Map<String, dynamic>.of(leg as Map<String, dynamic>);
    final place = Map<String, dynamic>.of(copy[end] as Map<String, dynamic>);
    if (isPlaceholderEndpointName(place['name'] as String?)) {
      place['name'] = name;
    }
    return copy..[end] = place;
  }

  return Itinerary.fromJson({
    ...json,
    'legs': [
      for (final (i, leg) in legs.indexed)
        i == at
            ? renamed(leg, 'to')
            : i == at + 1
            ? renamed(leg, 'from')
            : leg,
    ],
  }, isDirect: journey.isDirect);
}

/// Whether a journey only passes through [place] on its way between
/// [stations], so joining at them skips nothing the rider goes there for.
///
/// A stop does: a journey searched to or from a station by its id ends or
/// starts there, and going on from it is a change, whose walk the planner
/// works out between the rides, even to a stop nearby that serves better.
/// A point on the street (an address, a pin) does only within
/// [kStopoverMeters] of every station: further, it is a place of its own.
bool _passesThrough(TransitPlace place, List<TransitPlace> stations) {
  if (place.isStop) return true;
  return stations.every(
    (station) =>
        coordinateDistanceInMeters(
          place.lat,
          place.lon,
          station.lat,
          station.lon,
        ) <=
        kStopoverMeters,
  );
}

/// Whether [then] goes on from the station [first] gets off its last ride
/// at: where the two can be one journey MOTIS takes. Ending at a place of
/// its own (see [_passesThrough]), [first] could only go on with a walk
/// there and one back, which MOTIS refuses until Transitous runs a release
/// with motis-project/motis#1671 (the awaiting-transitous-update label,
/// #122).
bool meetsAtStation(Itinerary first, Itinerary then) {
  final off = first.legs.where((leg) => leg.isRide).lastOrNull;
  final on = then.legs.where((leg) => leg.isRide).firstOrNull;
  if (off == null || on == null || first.legs.isEmpty) return false;
  return _passesThrough(first.legs.last.to, [off.to, on.from]);
}

/// Whether [journey] ends at the station its last ride gets in at, or at
/// a stop, and so can go on from there (see [meetsAtStation]).
bool endsAtStation(Itinerary journey) {
  final off = journey.legs.where((leg) => leg.isRide).lastOrNull;
  if (off == null) return false;
  return _passesThrough(journey.legs.last.to, [off.to]);
}

/// Whether [journey] starts at the station its first ride leaves from, or
/// at a stop, and so can be got to from elsewhere (see [meetsAtStation]).
bool startsAtStation(Itinerary journey) {
  final on = journey.legs.where((leg) => leg.isRide).firstOrNull;
  if (on == null) return false;
  return _passesThrough(journey.legs.first.from, [on.from]);
}

/// Where [whole] takes every ride of [held] and goes further: on after them
/// ([onward]), as a search with [held]'s last ride locked finds, or to them
/// from before, as ways to catch its first ride do. Null when [whole] does
/// not.
///
/// The rides of [held] come first in [whole] (or last), in order. Going on,
/// the last of them may run further in [whole]: a journey staying on it
/// past where [held] got off.
HeldRides? heldIn(Itinerary whole, Itinerary held, {required bool onward}) {
  final own = [
    for (final (i, leg) in whole.legs.indexed)
      if (leg.isRide) (i, leg),
  ];
  final rides = [
    for (final leg in held.legs)
      if (leg.isRide) leg,
  ];
  if (rides.isEmpty || own.length < rides.length) return null;
  final offset = onward ? 0 : own.length - rides.length;
  for (final (i, ride) in rides.indexed) {
    final (_, leg) = own[offset + i];
    final staysOn = onward && i == rides.length - 1 && _sameBoarding(leg, ride);
    if (GraphRide.keyOf(leg) != GraphRide.keyOf(ride) && !staysOn) return null;
  }
  final (first, _) = own[offset];
  final (last, lastRide) = own[offset + rides.length - 1];
  final staysOn = GraphRide.keyOf(lastRide) != GraphRide.keyOf(rides.last);
  if (own.length == rides.length && !staysOn) return null;
  return HeldRides._(whole, onward ? last : first, onward, staysOn: staysOn);
}

/// The same vehicle, boarded at the same stop.
bool _sameBoarding(Leg a, Leg b) {
  final trip = a.tripId;
  return trip != null &&
      trip.isNotEmpty &&
      trip == b.tripId &&
      a.from.stopId == b.from.stopId;
}

/// A journey that takes a held one's rides, as [heldIn] finds them.
class HeldRides {
  const HeldRides._(
    this._whole,
    this._at,
    this._onward, {
    required this.staysOn,
  });

  final Itinerary _whole;

  /// The leg of [_whole] the held rides end at (onward) or start at.
  final int _at;
  final bool _onward;

  /// The held journey's last ride runs on past where it got off, so there
  /// is no change there to cut at.
  final bool staysOn;

  /// What the journey adds to the held one: its legs after the held rides,
  /// or before them. Null where it stays on the last of them.
  Itinerary? get added {
    if (staysOn) return null;
    return _onward ? _tailOf(_whole, _at) : _upTo(_whole, _at - 1);
  }
}

/// Whether [journey] stops somewhere between two rides, as [appendJourney]
/// keeps a place of its own: two street legs in a row between them, which
/// the planner will not refresh as one journey. A change is one walk.
bool hasStopover(Itinerary journey) {
  final legs = journey.rideLegs;
  for (var i = 1; i < legs.length; i++) {
    if (legs[i - 1].isStreet && legs[i].isStreet) return true;
  }
  return false;
}

/// Spare time at the train beyond the change margin that makes a way to it
/// the default one: enough that a few minutes' delay doesn't lose it.
const Duration kCatchComfort = Duration(minutes: 5);

/// What "Ways to catch" shows for [ride], a ride of [journey]: every way to
/// it in [waysTo] (searches arriving at its boarding stop), each joined with
/// the ride and the rest of [journey] after it. Only the way to the ride
/// varies: ways on from it are what a backup from where it gets off is
/// for. The ride is in every result, so the graph draws it once across
/// them all.
///
/// [journey]'s own way to it is always among them, so a saved plan stays
/// in its own graph; a found way taking the same rides gives way to it. It
/// stays once it has left at [now] too, since the rider may be on it, while
/// a found way that has left by then is no way to the ride any more.
///
/// The default way to it is the latest one leaving at least [margin] plus
/// [kCatchComfort] at the boarding stop, else the latest. It comes first,
/// so the Mesh opens on it, and a trip started earlier takes it. The list of
/// results puts them in order of departure itself.
List<Itinerary> catchRide({
  required Itinerary journey,
  required Leg ride,
  required List<Itinerary> waysTo,
  required DateTime now,
  Duration margin = Duration.zero,
}) {
  final at = _endOf(journey, ride);
  if (at < 0) return const [];
  final rideJson = _legJson(journey, at);
  final leaves = ride.startTime;

  final own = _upTo(journey, at);
  final ownRides = _ridesBefore(own);
  final found = [
    for (final way in waysTo)
      if (way.startTime.isAfter(now) && !way.endTime.isAfter(leaves))
        if (_withRide(way, ride, rideJson) case final prefix?)
          if (!listEquals(_ridesBefore(prefix), ownRides)) prefix,
  ];
  // By when they get there, the journey's own after a found way getting
  // there at the same time, so a tie makes it the default.
  final ranked = [...found.indexed, (found.length, own)]
    ..sort((a, b) {
      final by = _arrivalBefore(
        a.$2,
        ride,
      ).compareTo(_arrivalBefore(b.$2, ride));
      return by != 0 ? by : a.$1.compareTo(b.$1);
    });
  final prefixes = [for (final (_, prefix) in ranked) prefix];
  final comfortable = prefixes.where(
    (p) => !_arrivalBefore(p, ride).add(margin + kCatchComfort).isAfter(leaves),
  );
  final main = comfortable.isEmpty ? prefixes.last : comfortable.last;

  final hasRest = at + 1 < journey.legs.length;
  Itinerary withRest(Itinerary prefix) => hasRest
      ? _join(prefix, prefix.legs.length - 1, _tailOf(journey, at))
      : prefix;
  return [
    withRest(main),
    for (final prefix in prefixes)
      if (!identical(prefix, main)) withRest(prefix),
  ];
}

/// The rides [prefix] takes before its last one, the ride being caught.
List<String> _ridesBefore(Itinerary prefix) => [
  for (final leg in prefix.legs.sublist(0, prefix.legs.length - 1))
    if (leg.isRide) GraphRide.keyOf(leg),
];

/// Whether [ride] is the last ride of [itinerary]: from where it gets off
/// only a walk is left, so there is nothing to back up.
bool isLastRide(Itinerary itinerary, Leg ride) {
  final at = _endOf(itinerary, ride);
  return at >= 0 && !itinerary.legs.skip(at + 1).any((leg) => leg.isRide);
}

/// When the way to [ride] in [prefix] gets to its boarding stop: the end of
/// the leg before it.
DateTime _arrivalBefore(Itinerary prefix, Leg ride) {
  final legs = prefix.legs;
  return legs.length < 2 ? ride.startTime : legs[legs.length - 2].endTime;
}

/// The planner's JSON for [journey]'s leg [index], when its snapshot lines
/// up with its legs.
Map<String, dynamic>? _legJson(Itinerary journey, int index) {
  final legs = journey.sourceJson?['legs'];
  if (legs is! List || legs.length != journey.legs.length) return null;
  final leg = legs[index];
  return leg is Map<String, dynamic> ? leg : null;
}

/// [way] (to [ride]'s boarding stop) followed by [ride]; null when its
/// snapshot can't be joined, since a result that can't be saved would be
/// a dead end.
Itinerary? _withRide(Itinerary way, Leg ride, Map<String, dynamic>? rideJson) {
  final head = way.sourceJson?['legs'];
  if (rideJson == null || head is! List || head.length != way.legs.length) {
    return null;
  }
  return _concat([...way.legs, ride], [...head, rideJson]);
}

/// [journey] up to and including its leg [end].
Itinerary _upTo(Itinerary journey, int end) {
  final legs = journey.legs.sublist(0, end + 1);
  final json = journey.sourceJson?['legs'];
  return _concat(
    legs,
    json is List && json.length == journey.legs.length
        ? json.sublist(0, end + 1)
        : null,
  );
}

/// [journey] after its leg [end].
Itinerary _tailOf(Itinerary journey, int end) {
  final legs = journey.legs.sublist(end + 1);
  final json = journey.sourceJson?['legs'];
  return _concat(
    legs,
    json is List && json.length == journey.legs.length
        ? json.sublist(end + 1)
        : null,
  );
}

Itinerary _concat(List<Leg> legs, List<Object?>? jsonLegs) {
  final rides = legs.where((leg) => !leg.isStreet).length;
  final transfers = rides > 0 ? rides - 1 : 0;
  final start = legs.first.startTime;
  final end = legs.last.endTime;
  return Itinerary(
    duration: end.difference(start).inSeconds,
    startTime: start,
    endTime: end,
    transfers: transfers,
    legs: legs,
    sourceJson: jsonLegs == null
        ? null
        : {
            'duration': end.difference(start).inSeconds,
            'startTime': (jsonLegs.first as Map)['startTime'],
            'endTime': (jsonLegs.last as Map)['endTime'],
            'transfers': transfers,
            'legs': jsonLegs,
          },
  );
}

/// [journey]'s legs as the planner takes them, to ask it for the whole
/// journey (and so an id to share and refresh it by, and every change walk
/// worked out) when it was put together in the app: stitched, caught or
/// joined.
///
/// The planner refuses two street legs in a row, so each stopover (see
/// [hasStopover]) becomes one walk between the stations: the rides and
/// their times stay, only the place between is left out. Two rides back to
/// back read to it as staying seated, so every change without a walk
/// ([Leg.isBareChange]) gets one put in, wherever in the journey it is: a
/// journey joined on to one joined before may have several. The walk's
/// place and times only say that there is one; the planner works out the
/// real walk itself.
///
/// The way to the first ride or from the last may be several legs too (a
/// walk to a shared bike, the bike, a walk on). The planner's own ids write
/// it as one leg in the mode it is made in ([_stretchMode]), so it is asked
/// for the same way. Null when [journey] rides nothing.
ItineraryId? plannerItineraryId(Itinerary journey) {
  final legs = journey.legs;
  if (!legs.any((leg) => leg.isRide)) return null;
  LegId walk(Leg from, Leg to) {
    final off = LegId.fromLeg(from);
    final on = LegId.fromLeg(to);
    return LegId(
      displayName: '',
      tripId: '',
      fromId: off.toId,
      fromLat: off.toLat,
      fromLon: off.toLon,
      fromLevel: off.toLevel,
      toId: on.fromId,
      toLat: on.fromLat,
      toLon: on.fromLon,
      toLevel: on.fromLevel,
      scheduledStart: off.scheduledEnd,
      scheduledEnd: on.scheduledStart,
      mode: 'WALK',
      scheduled: true,
    );
  }

  LegId stretch(List<Leg> street, {required bool first}) {
    final from = LegId.fromLeg(street.first);
    final to = LegId.fromLeg(street.last);
    return LegId(
      displayName: '',
      tripId: '',
      fromId: from.fromId,
      fromLat: from.fromLat,
      fromLon: from.fromLon,
      fromLevel: from.fromLevel,
      toId: to.toId,
      toLat: to.toLat,
      toLon: to.toLon,
      toLevel: to.toLevel,
      scheduledStart: from.scheduledStart,
      scheduledEnd: to.scheduledEnd,
      mode: _stretchMode(street, first: first),
      scheduled: true,
    );
  }

  final ids = <LegId>[];
  var i = 0;
  while (i < legs.length) {
    final leg = legs[i];
    final before = i > 0 ? legs[i - 1] : null;
    if (!leg.isStreet) {
      if (before != null && Leg.isBareChange(before, leg)) {
        ids.add(walk(before, leg));
      }
      ids.add(LegId.fromLeg(leg));
      i++;
      continue;
    }
    var run = i;
    while (run < legs.length && legs[run].isStreet) {
      run++;
    }
    final after = run < legs.length ? legs[run] : null;
    if (run - i == 1) {
      ids.add(LegId.fromLeg(leg));
    } else if (before != null && after != null) {
      ids.add(walk(before, after));
    } else {
      ids.add(stretch(legs.sublist(i, run), first: before == null));
    }
    i = run;
  }
  return ItineraryId(legs: ids);
}

/// The mode the planner makes [street] in: several legs to the [first] ride
/// of a journey, or from the last.
///
/// Its answer says `CAR` and `WALK` both where the car is parked and where
/// it drops the rider off. A car on the way there is parked, which any
/// station a car gets to allows; from the last ride on there is no car of
/// the rider's to fetch, so they are picked up.
String _stretchMode(List<Leg> street, {required bool first}) {
  if (street.any((leg) => leg.rental != null)) return 'RENTAL';
  final mode = street
      .map((leg) => leg.mode)
      .firstWhere((mode) => mode != 'WALK', orElse: () => 'WALK');
  if (mode != 'CAR') return mode;
  return first ? 'CAR_PARKING' : 'CAR_DROPOFF';
}

/// Whether [planned] is [joined] as the planner sees it: the same trips,
/// boarded and left at the same stops, in the same order. The planner may
/// route the walks differently; that is what it was asked for. A ride the
/// timetable has renumbered since ([isRenumberedRide]) is still the same
/// ride.
///
/// Trips, not legs: a journey joined on to the train it already rides
/// (one search to Leipzig on an ICE, the next on from there on the same
/// one) has the trip in two legs, which the planner answers as one.
bool isSameJoinedJourney(Itinerary joined, Itinerary planned) {
  final before = _tripsOf(joined);
  final after = _tripsOf(planned);
  if (before.isEmpty || before.length != after.length) return false;
  for (var i = 0; i < before.length; i++) {
    final boardA = joined.legs[before[i].first];
    final boardB = planned.legs[after[i].first];
    final sameStops =
        boardA.from.stopId == boardB.from.stopId &&
        joined.legs[before[i].last].to.stopId ==
            planned.legs[after[i].last].to.stopId;
    final sameTrip =
        boardA.tripId == boardB.tripId || isRenumberedRide(boardA, boardB);
    if (!sameStops || !sameTrip) return false;
  }
  return true;
}

/// Whether [journey] takes the train [ride] is on, for any stretch of it.
bool takesTrainOf(Itinerary journey, Leg ride) => journey.legs.any(
  (leg) =>
      leg.isRide &&
      (GraphRide.trainOf(leg) == GraphRide.trainOf(ride) ||
          isRenumberedRide(leg, ride)),
);

/// [journey]'s trips, as the indices of the leg each is boarded on and the
/// leg it is left from: legs following each other in one vehicle with no
/// change between ([Leg.isBareChange]) are one trip.
List<({int first, int last})> _tripsOf(Itinerary journey) {
  final trips = <({int first, int last})>[];
  for (final (i, leg) in journey.legs.indexed) {
    if (!leg.isRide) continue;
    final previous = trips.lastOrNull;
    final staysOn =
        previous != null &&
        previous.last == i - 1 &&
        !Leg.isBareChange(journey.legs[i - 1], leg);
    if (staysOn) {
      trips.last = (first: previous.first, last: i);
    } else {
      trips.add((first: i, last: i));
    }
  }
  return trips;
}

/// Why a journey put together in the app is not to be shown or kept.
enum NotPlanned {
  /// The planner gave no answer: out of reach, or overloaded.
  unreachable,

  /// The planner answered that it takes no such journey.
  refused,

  /// The answer has no id to share and refresh the journey by.
  noId,

  /// The answer takes other rides ([isSameJoinedJourney]).
  otherRides,

  /// A change leaves no time for its walk ([everyChangeFits]).
  changeDoesNotFit;

  /// Whether asking again may help. Any other answer comes back the same.
  bool get canRetry => this == unreachable;
}

/// A journey as the planner planned it whole, or why there is none: one of
/// the two is null, but for a way of a trip kept without the
/// planner (`JourneyGraphService.wayToKeep`), which has both.
typedef WholeJourney = ({Itinerary? journey, NotPlanned? problem});

/// What stands for [journey], put together in the app, once the planner
/// has planned it whole as [planned] (asked by [plannerItineraryId]).
/// Nothing when [planned] has no id, takes other rides, or leaves a change
/// its walk does not fit in: the planner checks none of that. Asked for a
/// train that left before the last one gets in, it walks the rider across
/// anyway, after the train has gone.
///
/// Otherwise [planned] itself, with its id and every change walk worked
/// out and drawn, and with [journey]'s own way there and from the last ride
/// where it was asked for as one leg ([_withOwnEnds]). A journey that stops
/// somewhere between two rides ([hasStopover]) is asked for with one walk
/// past that place, so it keeps its own legs and takes only the walks it
/// had none of ([withChangeWalksFrom]).
WholeJourney takePlanned(Itinerary journey, Itinerary planned) {
  WholeJourney not(NotPlanned problem) => (journey: null, problem: problem);
  final id = planned.id;
  if (id == null || id.isEmpty) return not(NotPlanned.noId);
  if (!isSameJoinedJourney(journey, planned)) return not(NotPlanned.otherRides);
  final taken = hasStopover(journey)
      ? withChangeWalksFrom(journey, planned)!
      : _withOwnEnds(journey, planned);
  // As the rider gets it: the one walk asked for past a stopover is not.
  if (!everyChangeFits(taken)) return not(NotPlanned.changeDoesNotFit);
  return (journey: taken, problem: null);
}

/// [planned] with [journey]'s own way to the first ride, and from the last,
/// where the planner was asked for several legs as one: it looks for a
/// shared vehicle there anew, and may answer with another than the rider
/// picked. Its id says no more than the mode, so it stands for the journey
/// either way. A stretch it did not find again keeps [journey]'s too.
Itinerary _withOwnEnds(Itinerary journey, Itinerary planned) {
  bool keepsOwn(List<Leg> own, List<Leg> theirs) =>
      own.length > 1 || theirs.any((leg) => leg.cancelled);
  final keepsFirst = keepsOwn(journey.firstMileLegs, planned.firstMileLegs);
  final keepsLast = keepsOwn(journey.lastMileLegs, planned.lastMileLegs);
  if (!keepsFirst && !keepsLast) return planned;
  final legs = [
    ...(keepsFirst ? journey : planned).firstMileLegs,
    ...planned.rideLegs,
    ...(keepsLast ? journey : planned).lastMileLegs,
  ];
  final snapshot = planned.sourceJson;
  final json = _jsonOf(legs);
  if (snapshot == null || json == null) return planned.withLegs(legs);
  // Not [Itinerary.withLegs], which would keep the start of the planner's
  // own stretch as when this journey was planned to leave.
  return Itinerary.fromJson({...snapshot, ..._concat(legs, json).sourceJson!});
}

/// Whether each change of [journey] can be made: the next ride leaves no
/// earlier than the walk to it, as the planner worked it out, gets there.
///
/// By planned times or by live ones. The searches these journeys come from
/// go by live times, so a late train may be caught that would have been
/// missed on time. The other way round, a change a delay costs is for the
/// live warnings to say (see `Changeover.state`), not a reason to drop a
/// journey that works as planned. A change the planner found no walk for
/// comes back cancelled, and does not fit.
bool everyChangeFits(Itinerary journey) {
  Leg? lastRide;
  final walks = <Leg>[];
  for (final leg in journey.legs) {
    if (leg.isStreet) {
      walks.add(leg);
      continue;
    }
    if (lastRide != null && !changeFits(lastRide, walks, leg)) return false;
    lastRide = leg;
    walks.clear();
  }
  return true;
}

/// Whether the ride [on] can be boarded after [off] and the [walks] between,
/// as [everyChangeFits] asks of each change.
bool changeFits(Leg off, List<Leg> walks, Leg on) {
  if (off.tripId == on.tripId) return true;
  if (walks.any((walk) => walk.cancelled)) return false;
  final walking = Duration(
    seconds: walks.fold(0, (total, walk) => total + walk.duration),
  );
  bool fits(DateTime arrives, DateTime leaves) =>
      !arrives.add(walking).isAfter(leaves);
  return fits(off.endTime, on.startTime) ||
      fits(
        off.scheduledEndTime ?? off.endTime,
        on.scheduledStartTime ?? on.startTime,
      );
}

/// [journey] with [planned]'s walk at each change it has none at
/// ([Leg.isBareChange]); every other leg is [journey]'s own. Null when the
/// two don't take the same rides ([isSameJoinedJourney]).
///
/// For a journey the planner can't take whole, or one already stored: the
/// planner works out the walk, and nothing else of [journey] changes.
Itinerary? withChangeWalksFrom(Itinerary journey, Itinerary planned) {
  if (!isSameJoinedJourney(journey, planned)) return null;
  final mine = _tripsOf(journey);
  final theirs = _tripsOf(planned);
  final legs = <Leg>[];
  for (final (i, leg) in journey.legs.indexed) {
    // A change with no walk always boards another trip.
    final trip = mine.indexWhere((t) => t.first == i);
    if (trip > 0 && Leg.isBareChange(journey.legs[i - 1], leg)) {
      legs.addAll(
        planned.legs.sublist(theirs[trip - 1].last + 1, theirs[trip].first),
      );
    }
    legs.add(leg);
  }
  return journey.withLegs(legs);
}

/// The stop after where [upTo] gets off, on [trip]: the whole service
/// [upTo] is a part of, as `/trip` gives it. Null at the end of the line,
/// or when [upTo] is not on [trip].
TransitPlace? stopAfter(Leg trip, Leg upTo) {
  if (trip.tripId != upTo.tripId) return null;
  final stops = [trip.from, ...trip.intermediateStops, trip.to];
  final from = stops.indexWhere((stop) => _sameStop(stop, upTo.from));
  if (from < 0) return null;
  final off = stops.indexWhere((stop) => _sameStop(stop, upTo.to), from + 1);
  if (off < 0 || off == stops.length - 1) return null;
  return stops[off + 1];
}

bool _sameStop(TransitPlace a, TransitPlace b) =>
    a.stopId != null && a.stopId!.isNotEmpty && a.stopId == b.stopId;

/// [lock]'s journey staying on its ride past where it gets off, to [next],
/// and going on with [continuation], a search from [next] at the time the
/// ride gets there; with the ride as it is now taken.
///
/// Staying on is what the search from where the ride gets off cannot find:
/// it starts after [margin], when the ride has left. A [continuation] that
/// carries on in the same ride takes it further still. One that changes at
/// [next] has to leave [margin] for it, as at any change, or it is null.
(Itinerary, Leg)? stayOn(
  RideLock lock,
  Leg trip,
  TransitPlace next,
  Itinerary continuation, {
  required Duration margin,
}) {
  final end = _endOf(lock.itinerary, lock.upTo);
  if (end < 0) return null;
  final rides = continuation.legs.indexWhere((leg) => leg.isRide);
  if (rides < 0) return null;
  final first = continuation.legs[rides];
  final List<Leg> onward;
  final Leg ride;
  if (first.tripId == lock.upTo.tripId) {
    ride = trip.sliceBetween(lock.upTo.from, first.to);
    onward = continuation.legs.sublist(rides + 1);
  } else {
    final arrives = next.timeAtTerminus;
    if (arrives == null || first.startTime.isBefore(arrives.add(margin))) {
      return null;
    }
    ride = trip.sliceBetween(lock.upTo.from, next);
    onward = continuation.legs;
  }
  // A slice that did not take is the whole service, from its first stop.
  if (!_sameStop(ride.from, lock.upTo.from)) return null;
  final legs = [...lock.itinerary.legs.sublist(0, end), ride, ...onward];
  return (_concat(legs, _jsonOf(legs)), ride);
}

/// Whether the rides of [onward], taken after staying on past [station], come
/// back to it: the rider could have got off there and waited for the ride
/// that does. So could they for a train that only calls there on its way,
/// if it lets anyone on.
///
/// Stops [onward] starts with that are as good as at [station], as a tram's
/// next one can be, are not back yet.
bool comesBackTo(TransitPlace station, List<Leg> onward) {
  final left = GraphStation.ofPlace(station);
  return [
    for (final leg in onward)
      if (leg.isRide) ...[
        leg.from,
        for (final stop in leg.intermediateStops)
          if (!stop.cancelled &&
              stop.pickupType != PickupDropoffType.notAllowed)
            stop,
        leg.to,
      ],
  ].map(GraphStation.ofPlace).skipWhile(left.isAt).any(left.isAt);
}

/// [legs] as one journey put together in the app: with no planner's id and
/// no fare, which said the journeys they come from. It is planned to leave
/// when [planned], the journey it starts as, is, whatever a delay has done to
/// its first leg since, so that it is saved as the connection it is.
Itinerary journeyOfLegs(List<Leg> legs, {required Itinerary planned}) =>
    _concat(legs, _jsonOf(legs)).plannedToLeave(planned.plannedStartTime);

/// Each of [legs]' own planner JSON, or null when one was built in code.
List<Object?>? _jsonOf(List<Leg> legs) {
  final json = [for (final leg in legs) leg.sourceJson];
  return json.contains(null) ? null : json;
}
