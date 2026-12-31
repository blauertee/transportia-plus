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

/// The least space in front of a ride whose change is marked as missed or at
/// risk, for the mark; the first of a row too, for the way to it.
const double kChangeMarkGap = 18;

/// The least length of a bar drawn as a thin line.
const double _kThinBar = 6;

/// How wide a bar has to be to show its icon and [name]; its icon alone
/// when null.
typedef BarWidth = double Function(String? name);

/// How much of its room a strip needs to spare past its icons for a long ride
/// to look longer than a short one: an eighth.
const double _kShapeShare = 1 / 8;

/// On a strip a name makes its bar no longer than this many times what the ride
/// takes.
const double _kNameStretch = 2;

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
    this.isThin = false,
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

  /// Drawn as a thin line, which has no icon to make room for.
  final bool isThin;

  double get minutes => end - start;

  /// Whether both run at one time. One starting as the other ends doesn't.
  bool overlaps(JourneyBar other) => start < other.end && other.start < end;

  bool get isWalk => leg.transitMode == TransitMode.walk;
  int get rank => leg.transitMode?.rank ?? kUnrankedMode;

  bool get _isMainRide => leg.transitMode?.isMainRide ?? false;

  /// The same bar, growing with the time it takes.
  JourneyBar get stretched => JourneyBar(
    leg: leg,
    key: key,
    start: start,
    end: end,
    names: names,
    stretches: true,
    isThin: isThin,
  );

  /// The same bar as a thin line.
  JourneyBar get thin => JourneyBar(
    leg: leg,
    key: key,
    start: start,
    end: end,
    names: const [],
    stretches: stretches,
    isThin: true,
  );

  /// The same bar with nothing to say, so that it asks for no room to.
  JourneyBar get unnamed => saying((_) => false);

  /// The same bar with those of its [names] that [isShort] enough.
  JourneyBar saying(bool Function(String name) isShort) => JourneyBar(
    leg: leg,
    key: key,
    start: start,
    end: end,
    names: [...names.where(isShort)],
    stretches: stretches,
    isThin: isThin,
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

/// One plan's bars where they stand, and the middle of the pins at its ends.
class PlacedRow {
  const PlacedRow(this.bars, {this.startPin, this.endPin});

  final List<PlacedBar> bars;
  final double? startPin;
  final double? endPin;
}

/// When each row's plan starts and ends, in minutes since the epoch, for a
/// pin there; null for no pin.
typedef PinTimes = ({double? start, double? end});

/// What the pins at the plans' ends need.
class PinRoom {
  const PinRoom({
    required this.times,
    required this.width,
    required this.gap,
    required this.overhang,
  });

  /// For each row.
  final List<PinTimes> times;

  final double width;

  /// The least between a pin and the bar beside it.
  final double gap;

  /// How far a pin may reach past the bars' room.
  final double overhang;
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
    if (leg.isRide) return GraphRide.stretchOf(leg);
    final beside = [
      if (i > 0) legs[i - 1],
      if (i + 1 < legs.length) legs[i + 1],
    ].where((leg) => leg.isRide).firstOrNull;
    return [
      leg.mode,
      leg.from.name,
      leg.to.name,
      leg.endTime.difference(leg.startTime).inMinutes,
      if (beside != null) GraphRide.stretchOf(beside),
    ].join('|');
  }

  return [for (var i = 0; i < legs.length; i++) keyAt(i)];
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
      if (isShown(leg)) (leg: leg, key: keys[i], index: i),
  ];

  final bars = <JourneyBar>[];
  for (final (i, (:leg, :key, :index)) in shown.indexed) {
    final start = math.max(
      minutesOf(leg.startTime),
      i == 0 ? double.negativeInfinity : bars.last.end,
    );
    var end = minutesOf(leg.endTime);
    if (i + 1 < shown.length) {
      final next = minutesOf(shown[i + 1].leg.startTime);
      // A train running late can get in after the next one leaves. The change
      // between them still keeps a minute, to be somewhere on the row.
      final walksOn = shown[i + 1].index > index + 1;
      end = math.min(end, end > next || walksOn ? next - 1 : next);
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

/// Which of [bars] a row need not show again, by key: looking up from the bar
/// through the rows [above], given from the top down, the first with anything
/// at its time has the same leg. Rows with nothing there are looked past.
Set<String> sharedWithAbove(
  List<JourneyBar> bars,
  List<List<JourneyBar>> above,
) {
  bool isShared(JourneyBar bar) {
    for (final row in above.reversed) {
      if (row.any((other) => other.key == bar.key)) return true;
      if (row.any((other) => other.overlaps(bar))) return false;
    }
    return false;
  }

  return {
    for (final bar in bars)
      if (isShared(bar)) bar.key,
  };
}

/// [time] as [JourneyBar.start] and [PinTimes] count it.
double minutesOf(DateTime time) =>
    time.millisecondsSinceEpoch / Duration.millisecondsPerMinute;

/// One journey over [room]: each bar as wide as it needs, and what is left
/// shared out by how long the rides take.
List<PlacedBar> layOutJourney(
  List<JourneyBar> bars,
  double room,
  BarWidth widthOf,
) => _withWalksGivingWay([
  bars,
], (rows) => [PlacedRow(_ownScale(rows.single, room, widthOf))]).single.bars;

/// Several journeys over [room] on one time axis: the same moment stands at
/// the same place in every row, so a ride they share does too. The axis
/// stretches where short rides need the room, and where the change in front
/// of a ride is [marked], by the ride's key.
///
/// The [pins] stand on it too, where their plan starts and ends: what is
/// between a pin and the bars is the way on foot. Where there is no room for
/// that they stand as near to it as they can.
List<PlacedRow> layOutPlans(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf, {
  Set<String> marked = const {},
  PinRoom? pins,
}) => _withWalksGivingWay(
  rows,
  (rows) => _timeAxis(rows, room, widthOf, marked, pins),
);

/// [layOutPlans], for telling a long ride from a short one. A name makes its bar
/// longer than its time only by [_kNameStretch], and never where that takes the
/// room for a walk or for [_kShapeShare]; and no ride of the first row is longer
/// than one that takes longer: a short one gives up the name that made it so.
List<PlacedRow> layOutToScale(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf, {
  Set<String> marked = const {},
}) {
  final byTimeAlone = {
    for (final row in _unnamed(rows, room, widthOf, marked))
      for (final bar in row.bars) bar.bar.key: bar.width,
  };
  return _withoutLongNames(
    [
      for (final bars in rows)
        [
          for (final bar in bars)
            bar.saying(
              (name) => widthOf(name) <= byTimeAlone[bar.key]! * _kNameStretch,
            ),
        ],
    ],
    room,
    widthOf,
    marked,
  );
}

List<PlacedRow> _withoutLongNames(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf,
  Set<String> marked,
) {
  final placed = _timeAxis(
    rows,
    room,
    widthOf,
    marked,
    null,
    sparedByNames: _kShapeShare,
  );
  final byTime = [
    for (final bar in placed.first.bars)
      if (bar.bar.stretches) bar,
  ]..sort((a, b) => a.bar.minutes.compareTo(b.bar.minutes));
  for (final (i, short) in byTime.indexed) {
    if (short.name == null) continue;
    final isTooLong = byTime
        .skip(i + 1)
        .any((bar) => bar.width < short.width - _kTolerance);
    if (!isTooLong) continue;
    return _withoutLongNames(
      [
        for (final bars in rows)
          [
            for (final bar in bars)
              bar.key == short.bar.key ? bar.unnamed : bar,
          ],
      ],
      room,
      widthOf,
      marked,
    );
  }
  return placed;
}

/// Whether [room] has every bar of the first of [rows] at least as wide as its
/// icon, and enough to spare to tell a long ride from a short one.
bool showsShapeIn(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf, {
  Set<String> marked = const {},
}) {
  final placed = _unnamed(rows, room * (1 - _kShapeShare), widthOf, marked);
  final least = widthOf(null) - _kTolerance;
  return placed.first.bars.every((bar) => bar.width >= least);
}

/// [rows] with no name in the way: how long each ride is by its time alone.
List<PlacedRow> _unnamed(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf,
  Set<String> marked,
) => _timeAxis(
  [
    for (final bars in rows) [for (final bar in bars) bar.unnamed],
  ],
  room,
  widthOf,
  marked,
  null,
);

/// [rows] with as many of their walks as [room] has next to the rides, by
/// [showsShapeIn]: the shortest go first.
List<List<JourneyBar>> withWalksThatFit(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf, {
  Set<String> marked = const {},
}) {
  if (showsShapeIn(rows, room, widthOf, marked: marked)) return rows;
  final walks = [
    for (final row in rows) ...row.where((bar) => bar.isWalk && !bar.stretches),
  ];
  if (walks.isEmpty) return rows;
  final shortest = walks.reduce((a, b) => b.minutes < a.minutes ? b : a);
  return withWalksThatFit(
    [
      for (final row in rows)
        [
          for (final bar in row)
            if (bar.key != shortest.key) bar,
        ],
    ],
    room,
    widthOf,
    marked: marked,
  );
}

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

List<PlacedRow> _timeAxis(
  List<List<JourneyBar>> rows,
  double room,
  BarWidth widthOf,
  Set<String> marked,
  PinRoom? pins, {
  double sparedByNames = 0,
}) {
  final bars = [for (final row in rows) ...row];
  if (bars.isEmpty) return [for (final _ in rows) const PlacedRow([])];
  final space = math.max(0.0, room) + kBarGap;
  final times = {
    for (final bar in bars) ...[bar.start, bar.end],
    for (final pin in pins?.times ?? const <PinTimes>[]) ...[
      ?pin.start,
      ?pin.end,
    ],
  }.toList()..sort();
  final at = {for (final (i, time) in times.indexed) time: i};
  final endingAt = [for (final _ in times) <JourneyBar>[]];
  for (final bar in bars) {
    endingAt[at[bar.end]!].add(bar);
  }

  // For each of [times], when the bars before a marked change to a ride
  // leaving then end.
  final markedAt = [for (final _ in times) <int>{}];
  for (final row in rows) {
    for (var i = 1; i < row.length; i++) {
      final (off, on) = (row[i - 1], row[i]);
      if (off.end == on.start || !marked.contains(on.key)) continue;
      markedAt[at[on.start]!].add(at[off.end]!);
    }
  }

  /// Where each of [times] stands: as far on from the one before as it is
  /// later, and further where a bar ending there needs it, or a mark.
  List<double> axis(Map<String, String?> names, double scale) {
    final x = List.filled(times.length, 0.0);
    for (var i = 1; i < times.length; i++) {
      x[i] = x[i - 1] + (times[i] - times[i - 1]) * scale;
      for (final bar in endingAt[i]) {
        final least = bar.isThin ? _kThinBar : widthOf(names[bar.key]);
        final needed = least + kBarGap;
        x[i] = math.max(x[i], x[at[bar.start]!] + needed);
      }
      for (final from in markedAt[i]) {
        // Every bar has [kBarGap] after it already.
        x[i] = math.max(x[i], x[from] + kChangeMarkGap - kBarGap);
      }
    }
    return x;
  }

  /// Every row on the axis [x], [squeeze]d and then [shift]ed.
  List<PlacedRow> placeOn(
    List<double> x, {
    double squeeze = 1,
    double shift = 0,
  }) {
    double xOf(double time) => shift + x[at[time]!] * squeeze;

    PlacedBar place(JourneyBar bar) {
      final left = xOf(bar.start);
      final width = math.max(0.0, xOf(bar.end) - kBarGap - left);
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

    final placed = [
      for (final row in rows) [for (final bar in row) place(bar)],
    ];
    if (pins == null) return [for (final row in placed) PlacedRow(row)];
    return _withPins(placed, pins, xOf, marked);
  }

  /// From where to where the bars reach on [x], with the mark in front of the
  /// first, and the pins but for what may stand out.
  (double, double) reachOf(List<double> x) {
    if (pins == null) {
      final starts = [
        for (final row in rows)
          if (row.isNotEmpty)
            x[at[row.first.start]!] - _markBefore(row, marked),
      ];
      return (starts.fold(0, math.min), x.last);
    }
    final half = pins.width / 2 - pins.overhang;
    var (from, to) = (double.infinity, double.negativeInfinity);
    for (final row in placeOn(x)) {
      if (row.bars.isEmpty) continue;
      final bars = [for (final placed in row.bars) placed.bar];
      from = math.min(from, row.bars.first.left - _markBefore(bars, marked));
      to = math.max(to, row.bars.last.right + kBarGap);
      if (row.startPin case final pin?) from = math.min(from, pin - half);
      if (row.endPin case final pin?) to = math.max(to, pin + half + kBarGap);
    }
    return (from, to);
  }

  double lengthOf(List<double> x) {
    final (from, to) = reachOf(x);
    return to - from;
  }

  final roomForNames = space * (1 - sparedByNames);
  final names = _named(
    bars,
    (names) => lengthOf(axis(names, 0)) <= roomForNames,
  );
  final x = axis(names, _largestScale(space, (s) => lengthOf(axis(names, s))));
  final (from, to) = reachOf(x);
  final squeeze = _squeeze(to - from, space);
  return placeOn(x, squeeze: squeeze, shift: -from * squeeze);
}

/// The room for a mark in front of the whole [row].
double _markBefore(List<JourneyBar> row, Set<String> marked) =>
    marked.contains(row.first.key) ? kChangeMarkGap : 0;

/// [rows] with their pins: each at its time, by [xOf], or as near to it as
/// the bar beside it lets it. Pins of one moment stand under each other, and
/// one of an earlier moment never after one of a later.
List<PlacedRow> _withPins(
  List<List<PlacedBar>> rows,
  PinRoom pins,
  double Function(double time) xOf,
  Set<String> marked,
) {
  final reach = pins.gap + pins.width / 2;
  final starts = <double, double>{};
  final ends = <double, double>{};
  for (final (i, row) in rows.indexed) {
    if (row.isEmpty) continue;
    if (pins.times[i].start case final time?) {
      starts[time] = math.min(
        starts[time] ?? xOf(time),
        row.first.left -
            _markBefore([for (final placed in row) placed.bar], marked) -
            reach,
      );
    }
    if (pins.times[i].end case final time?) {
      ends[time] = math.max(
        ends[time] ?? xOf(time) - kBarGap,
        row.last.right + reach,
      );
    }
  }
  var next = double.infinity;
  for (final time in starts.keys.toList()..sort((a, b) => b.compareTo(a))) {
    next = starts[time] = math.min(next, starts[time]!);
  }
  var last = double.negativeInfinity;
  for (final time in ends.keys.toList()..sort()) {
    last = ends[time] = math.max(last, ends[time]!);
  }
  return [
    for (final (i, row) in rows.indexed)
      PlacedRow(
        row,
        startPin: row.isEmpty ? null : starts[pins.times[i].start],
        endPin: row.isEmpty ? null : ends[pins.times[i].end],
      ),
  ];
}

/// Lays [rows] out, leaving walks out from the shortest up while that gets
/// a ride the journey is known by its name: the ranking's two ends.
List<PlacedRow> _withWalksGivingWay(
  List<List<JourneyBar>> rows,
  List<PlacedRow> Function(List<List<JourneyBar>> rows) layOut,
) {
  bool wantsName(JourneyBar bar) => bar._isMainRide && bar.names.isNotEmpty;
  bool givesWay(JourneyBar bar) => bar.isWalk && !bar.stretches;
  int namedIn(List<PlacedRow> placed) => [
    for (final row in placed)
      ...row.bars.where((p) => p.name != null && wantsName(p.bar)),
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
