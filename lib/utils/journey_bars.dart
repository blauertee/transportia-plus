import 'dart:math' as math;

import '../models/itinerary.dart';
import '../models/transit_mode_ranking.dart';
import 'journey_graph.dart';

/// Lays journeys out as rows of bars, a bar for each ride: how wide each is,
/// where it stands, and how much of its name it has room for. Drawn by
/// `widgets/journey/journey_bars.dart`.
///
/// A bar never shrinks its text. It says as much of its name as fits, down
/// to its transport icon alone, and the rides that matter most
/// ([kTransitModeRanking]) are given their names first.

/// Walks up to this long are left out: they come with every journey.
const Duration kUnshownWalk = Duration(minutes: 5);

/// The space between two bars.
const double kBarGap = 3;

/// The least space between two rides whose change is drawn as a strip of its
/// own ([changeKey]), for it to be seen.
const double kChangeStripGap = 10;

/// How wide a bar has to be to show its icon and [name]; its icon alone
/// when null.
typedef BarWidth = double Function(String? name);

/// Rounding between a name's measured width and a bar's.
const double _kTolerance = 0.5;

/// From how many digits on a line's number says which line it is without
/// the word before it: "59455" does for "RE 59455", "3" not for "RE 3". A
/// long-distance train goes by its number already: "91" for "ICE 91".
const int _kTellingDigits = 3;
const int _kTellingMainRideDigits = 2;

/// One leg of a journey as a bar.
class JourneyBar {
  const JourneyBar({
    required this.leg,
    required this.key,
    required this.start,
    required this.end,
    required this.names,
    required this.stretches,
  });

  final Leg leg;

  /// The same on every journey that takes this leg: see [legKeys].
  final String key;

  /// When it runs, in minutes since the epoch. [end] is always the later,
  /// and never past the start of the bar after it, whatever a delay does to
  /// the change between them.
  final double start;
  final double end;

  /// What it can say, the most first. Empty for one drawn as its icon only.
  final List<String> names;

  /// Whether it grows with the time it takes. A walk between rides doesn't:
  /// it is a square with its icon.
  final bool stretches;

  double get minutes => end - start;
  bool get isWalk => leg.transitMode == TransitMode.walk;
  int get rank => leg.transitMode?.rank ?? kUnrankedMode;

  bool get _isMainRide => leg.transitMode?.isMainRide ?? false;

  /// The same bar with nothing to say, so that it asks for no room to.
  JourneyBar get unnamed => JourneyBar(
    leg: leg,
    key: key,
    start: start,
    end: end,
    names: const [],
    stretches: stretches,
  );
}

/// Where a bar stands in its row, and the name it has room for.
class PlacedBar {
  const PlacedBar(
    this.bar, {
    required this.left,
    required this.width,
    this.name,
  });

  final JourneyBar bar;
  final double left;
  final double width;
  final String? name;

  double get right => left + width;
}

/// A ride's name as its feed gives it; null when it names it nothing.
String? rideNameOf(Leg ride) => [
  ride.displayName,
  ride.routeShortName,
  ride.tripShortName,
].nonNulls.where((name) => name.trim().isNotEmpty).firstOrNull;

/// What a bar for [ride] can say, the most first: its name without the
/// train number some feeds put in brackets behind it, then its number
/// alone where that still tells which train it is.
List<String> barNamesOf(Leg ride) {
  final raw = rideNameOf(ride);
  if (raw == null) return const [];
  var name = raw.replaceAll(RegExp(r'\s*\([^)]*\)'), '').trim();
  if (name.isEmpty) name = raw.replaceAll(RegExp('[()]'), '').trim();
  if (name.isEmpty) return const [];
  final number = _lineNumberOf(name);
  final telling = (ride.transitMode?.isMainRide ?? false)
      ? _kTellingMainRideDigits
      : _kTellingDigits;
  final tells = number != null && number.length >= telling;
  return [name, if (tells) number];
}

/// The number in a line's name, "597" of "ICE 597", which tickets and
/// departure boards go by. Null for a name of one word, or one not ending
/// in a number.
String? _lineNumberOf(String name) {
  final parts = name.split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  return RegExp(r'^\d+$').hasMatch(parts.last) ? parts.last : null;
}

/// Each of [legs]' keys, in order. A ride's is the ride's own; a walk's
/// says between which places it goes, how long it takes and beside which
/// ride, so that journeys walking the same way at the same time share it.
List<String> legKeys(List<Leg> legs) {
  String keyAt(int i) {
    final leg = legs[i];
    if (leg.isRide) return GraphRide.keyOf(leg);
    final beside = [
      if (i > 0) legs[i - 1],
      if (i + 1 < legs.length) legs[i + 1],
    ].where((leg) => leg.isRide).firstOrNull;
    return [
      leg.mode,
      leg.from.name,
      leg.to.name,
      leg.endTime.difference(leg.startTime).inMinutes,
      if (beside != null) GraphRide.keyOf(beside),
    ].join('|');
  }

  return [for (var i = 0; i < legs.length; i++) keyAt(i)];
}

/// The key of changing from the ride [off] to the ride [on].
String changeKey(String off, String on) => '$off > $on';

/// Everything [legs] do, by key: their legs, and the changes made on foot,
/// however short the walk.
Set<String> journeyKeys(List<Leg> legs) {
  final keys = legKeys(legs);
  final rides = [
    for (final (i, leg) in legs.indexed)
      if (leg.isRide) i,
  ];
  return {
    ...keys,
    for (var i = 1; i < rides.length; i++)
      if (rides[i] - rides[i - 1] > 1)
        changeKey(keys[rides[i - 1]], keys[rides[i]]),
  };
}

/// [itinerary]'s bars: its rides, and between them the walks longer than
/// [kUnshownWalk]. A journey without a ride is its street legs alone, which
/// then stretch as rides do.
List<JourneyBar> journeyBarsOf(Itinerary itinerary) {
  final legs = itinerary.legs;
  final keys = legKeys(legs);
  final hasRide = itinerary.hasTransit;
  bool isShown(Leg leg) =>
      !hasRide ||
      leg.transitMode != TransitMode.walk ||
      leg.endTime.difference(leg.startTime) > kUnshownWalk;
  final shown = [
    for (final (i, leg) in legs.indexed)
      if (isShown(leg)) (leg: leg, key: keys[i]),
  ];

  final bars = <JourneyBar>[];
  for (final (i, (:leg, :key)) in shown.indexed) {
    final start = math.max(
      _minutes(leg.startTime),
      i == 0 ? double.negativeInfinity : bars.last.end,
    );
    var end = _minutes(leg.endTime);
    // A train running late can get in after the next one leaves.
    if (i + 1 < shown.length) {
      end = math.min(end, _minutes(shown[i + 1].leg.startTime));
    }
    bars.add(
      JourneyBar(
        leg: leg,
        key: key,
        start: start,
        end: math.max(end, start + 1),
        names: leg.isRide ? barNamesOf(leg) : const [],
        stretches: leg.isRide || !hasRide,
      ),
    );
  }
  return bars;
}

double _minutes(DateTime time) =>
    time.millisecondsSinceEpoch / Duration.millisecondsPerMinute;

/// One journey over [room]: each bar as wide as it needs, and what is left
/// shared out by how long the rides take.
List<PlacedBar> layOutJourney(
  List<JourneyBar> bars,
  double room,
  BarWidth widthOf,
) => _withWalksGivingWay([
  bars,
], (rows) => [_ownScale(rows.single, room, widthOf)]).single;

/// Several journeys over [room] on one time axis: the same moment stands at
/// the same place in every row, so a ride they share does too. The axis
/// stretches where short rides need the room, and the [changes] drawn as
/// strips, by [changeKey].
List<List<PlacedBar>> layOutPlans(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf, {
  Set<String> changes = const {},
}) => _withWalksGivingWay(
  rows,
  (rows) => _timeAxis(rows, room, widthOf, changes),
);

/// Each bar's name, by key, as far as [fits] allows: first the shortest one
/// for as many rides as possible, then the whole one, the rides that matter
/// most first and of those the longest.
Map<String, String?> _named(
  Iterable<JourneyBar> bars,
  bool Function(Map<String, String?> names) fits,
) {
  final named = <String, JourneyBar>{};
  for (final bar in bars) {
    if (bar.names.isNotEmpty) named.putIfAbsent(bar.key, () => bar);
  }
  final ranked = named.values.toList()
    ..sort((a, b) {
      final byRank = a.rank.compareTo(b.rank);
      return byRank != 0 ? byRank : b.minutes.compareTo(a.minutes);
    });
  final names = <String, String?>{};
  for (final whole in [false, true]) {
    for (final bar in ranked) {
      final before = names[bar.key];
      if (whole && before == null) continue;
      names[bar.key] = whole ? bar.names.first : bar.names.last;
      if (!fits(names)) names[bar.key] = before;
    }
  }
  return names;
}

/// The largest scale, in pixels per minute, at which [lengthAt] stays
/// within [space]; 0 when it never does.
double _largestScale(double space, double Function(double scale) lengthAt) {
  // Every bar takes a minute or more, so no more than this ever fits.
  var low = 0.0;
  var high = space;
  while (high - low > 0.0001) {
    final middle = (low + high) / 2;
    if (lengthAt(middle) > space) {
      high = middle;
    } else {
      low = middle;
    }
  }
  return low;
}

/// How much everything comes down by when even the icons alone don't fit.
double _squeeze(double length, double space) =>
    length > space ? space / length : 1;

/// The most of [bar]'s name that fits [width].
String? _nameIn(JourneyBar bar, double width, BarWidth widthOf) =>
    bar.names.where((name) => widthOf(name) <= width + _kTolerance).firstOrNull;

/// The bars with a gap after each: [space] is the row's width and the gap
/// its last bar doesn't need.
List<PlacedBar> _ownScale(
  List<JourneyBar> bars,
  double room,
  BarWidth widthOf,
) {
  if (bars.isEmpty) return const [];
  final space = math.max(0.0, room) + kBarGap;
  double needed(JourneyBar bar, Map<String, String?> names) =>
      widthOf(names[bar.key]) + kBarGap;
  final names = _named(
    bars,
    (names) => bars.fold(0.0, (sum, bar) => sum + needed(bar, names)) <= space,
  );
  double cellAt(JourneyBar bar, double scale) => bar.stretches
      ? math.max(needed(bar, names), bar.minutes * scale)
      : needed(bar, names);
  double lengthAt(double scale) =>
      bars.fold(0.0, (sum, bar) => sum + cellAt(bar, scale));

  final scale = _largestScale(space, lengthAt);
  final squeeze = _squeeze(lengthAt(scale), space);
  final placed = <PlacedBar>[];
  var left = 0.0;
  for (final bar in bars) {
    final cell = cellAt(bar, scale) * squeeze;
    final width = math.max(0.0, cell - kBarGap);
    placed.add(
      PlacedBar(
        bar,
        left: left,
        width: width,
        name: _nameIn(bar, width, widthOf),
      ),
    );
    left += cell;
  }
  return placed;
}

List<List<PlacedBar>> _timeAxis(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf,
  Set<String> changes,
) {
  final bars = [for (final row in rows) ...row];
  if (bars.isEmpty) return [for (final _ in rows) const []];
  final space = math.max(0.0, room) + kBarGap;
  final times = {
    for (final bar in bars) ...[bar.start, bar.end],
  }.toList()..sort();
  final at = {for (final (i, time) in times.indexed) time: i};
  final endingAt = [for (final _ in times) <JourneyBar>[]];
  for (final bar in bars) {
    endingAt[at[bar.end]!].add(bar);
  }

  // For each of [times], when the rides changed from to one leaving then
  // got in.
  final changingAt = [for (final _ in times) <int>{}];
  for (final row in rows) {
    for (var i = 1; i < row.length; i++) {
      final (off, on) = (row[i - 1], row[i]);
      if (off.end == on.start) continue;
      if (!changes.contains(changeKey(off.key, on.key))) continue;
      changingAt[at[on.start]!].add(at[off.end]!);
    }
  }

  /// Where each of [times] stands: as far on from the one before as it is
  /// later, and further where a bar ending there needs it, or a change.
  List<double> axis(Map<String, String?> names, double scale) {
    final x = List.filled(times.length, 0.0);
    for (var i = 1; i < times.length; i++) {
      x[i] = x[i - 1] + (times[i] - times[i - 1]) * scale;
      for (final bar in endingAt[i]) {
        final needed = widthOf(names[bar.key]) + kBarGap;
        x[i] = math.max(x[i], x[at[bar.start]!] + needed);
      }
      for (final from in changingAt[i]) {
        // Every bar has [kBarGap] after it already.
        x[i] = math.max(x[i], x[from] + kChangeStripGap - kBarGap);
      }
    }
    return x;
  }

  final names = _named(bars, (names) => axis(names, 0).last <= space);
  final x = axis(names, _largestScale(space, (s) => axis(names, s).last));
  final squeeze = _squeeze(x.last, space);

  PlacedBar place(JourneyBar bar) {
    final left = x[at[bar.start]!] * squeeze;
    final width = math.max(0.0, x[at[bar.end]!] * squeeze - kBarGap - left);
    final icon = widthOf(null);
    if (bar.stretches || width <= icon) {
      return PlacedBar(
        bar,
        left: left,
        width: width,
        name: _nameIn(bar, width, widthOf),
      );
    }
    // A walk stays a square, in the middle of its time.
    return PlacedBar(bar, left: left + (width - icon) / 2, width: icon);
  }

  return [
    for (final row in rows) [for (final bar in row) place(bar)],
  ];
}

/// Lays [rows] out, leaving walks out from the shortest up while that gets
/// a ride the journey is known by its name: the ranking's two ends.
List<List<PlacedBar>> _withWalksGivingWay(
  List<List<JourneyBar>> rows,
  List<List<PlacedBar>> Function(List<List<JourneyBar>> rows) layOut,
) {
  bool wantsName(JourneyBar bar) => bar._isMainRide && bar.names.isNotEmpty;
  bool givesWay(JourneyBar bar) => bar.isWalk && !bar.stretches;
  int namedIn(List<List<PlacedBar>> placed) => [
    for (final row in placed)
      ...row.where((p) => p.name != null && wantsName(p.bar)),
  ].length;

  final wanted = [for (final row in rows) ...row.where(wantsName)].length;
  final walks = [for (final row in rows) ...row.where(givesWay)]
    ..sort((a, b) => a.minutes.compareTo(b.minutes));
  var best = layOut(rows);
  final gone = <String>{};
  for (final walk in walks) {
    if (namedIn(best) == wanted) break;
    if (!gone.add(walk.key)) continue;
    final next = layOut([
      for (final row in rows)
        [
          for (final bar in row)
            if (!gone.contains(bar.key)) bar,
        ],
    ]);
    if (namedIn(next) > namedIn(best)) best = next;
  }
  return best;
}
