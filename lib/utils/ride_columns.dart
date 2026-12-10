import 'dart:math' as math;

import '../models/itinerary.dart';
import 'journey_graph.dart';

/// What lining one plan's ride up under another's is worth, when laying
/// several plans out in columns. The same ride outweighs everything else
/// together: a ride several plans share must share its column.
const int _kSameRide = 16;

/// Leaving from the same station: the two rides do the same job, the one
/// a rider would compare. Worth more than arriving at the same one, so a
/// plan that splits a stretch in two (ICE 373 then IC 2235 for ICE 597)
/// lines its first ride up, not its second.
const int _kSameBoarding = 3;
const int _kSameAlighting = 2;
const int _kSameLine = 1;
const int _kSameMode = 1;

/// What a column of its own costs: worth it only for a ride that lines up
/// with nothing, or to let a later ride line up with its match.
const int _kNewColumn = 1;

/// Where each plan's rides sit when several plans are drawn one row each,
/// their rides in shared columns: the same ride in every plan that takes it
/// in one column, and rides doing the same job (leaving the same station)
/// one above the other, so the eye finds where plans part.
class RideColumns {
  const RideColumns._(this.count, this.slots);

  /// Lays out [plans], each a plan's rides in the order taken. The first
  /// plan is the one the rest are read against: its rides take a column
  /// each, and the others fit around them in turn.
  factory RideColumns.align(List<List<Leg>> plans) {
    final columns = <List<Leg>>[];
    final placed = <List<List<Leg>>>[];
    for (final rides in plans) {
      final into = _fit(rides, columns);
      placed.add(into);
    }
    final index = {for (final (i, c) in columns.indexed) c: i};
    return RideColumns._(columns.length, [
      for (final into in placed) [for (final c in into) index[c]!],
    ]);
  }

  /// How many columns the rides take.
  final int count;

  /// For each plan, its rides' columns, in the order taken: always rising.
  final List<List<int>> slots;

  /// Places [rides] into [columns], adding columns where a ride lines up
  /// with none, by the best total of what each pairing is worth: a global
  /// alignment, as two sequences are compared. Returns the column of each
  /// ride; [columns] gains the rides and any new columns.
  static List<List<Leg>> _fit(List<Leg> rides, List<List<Leg>> columns) {
    final n = rides.length;
    final m = columns.length;
    // best[i][j]: rides before i placed among the columns before j.
    final best = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = 1; i <= n; i++) {
      best[i][0] = best[i - 1][0] - _kNewColumn;
      for (var j = 1; j <= m; j++) {
        best[i][j] = math.max(
          best[i - 1][j - 1] + _worth(rides[i - 1], columns[j - 1]),
          math.max(best[i][j - 1], best[i - 1][j] - _kNewColumn),
        );
      }
    }

    // Back from the end. A column left empty is preferred on a tie, so a
    // ride with nothing to line up with goes as far left as it can.
    final into = List<List<Leg>?>.filled(n, null);
    final added = <(int, List<Leg>)>[];
    var i = n;
    var j = m;
    while (i > 0) {
      if (j > 0 && best[i][j] == best[i][j - 1]) {
        j--;
      } else if (j > 0 &&
          best[i][j] ==
              best[i - 1][j - 1] + _worth(rides[i - 1], columns[j - 1])) {
        into[i - 1] = columns[j - 1];
        i--;
        j--;
      } else {
        final column = <Leg>[];
        added.add((j, column));
        into[i - 1] = column;
        i--;
      }
    }
    // Added back to front: inserting each at its place keeps the ones
    // still to insert at theirs.
    for (final (at, column) in added) {
      columns.insert(at, column);
    }
    for (var k = 0; k < n; k++) {
      into[k]!.add(rides[k]);
    }
    return [for (final column in into) column!];
  }

  /// What placing [ride] in [column] is worth: its best pairing there.
  static int _worth(Leg ride, List<Leg> column) =>
      column.map((other) => _pair(ride, other)).fold(0, math.max);

  static int _pair(Leg a, Leg b) {
    if (GraphRide.keyOf(a) == GraphRide.keyOf(b)) return _kSameRide;
    var worth = 0;
    if (_sameStation(a, b, arriving: false)) worth += _kSameBoarding;
    if (_sameStation(a, b, arriving: true)) worth += _kSameAlighting;
    final line = a.displayName ?? a.routeShortName;
    if (line != null && line == (b.displayName ?? b.routeShortName)) {
      worth += _kSameLine;
    }
    if (a.mode == b.mode) worth += _kSameMode;
    return worth;
  }

  /// By key or by name, as [GraphChange.changesStation] tells stations
  /// apart: one stop can carry an unrelated id in each of two feeds.
  static bool _sameStation(Leg a, Leg b, {required bool arriving}) {
    final x = GraphStation.of(a, arriving: arriving);
    final y = GraphStation.of(b, arriving: arriving);
    return x.key == y.key || x.name == y.name;
  }
}

/// Columns [widths] wide, [gap] apart, fitted into [room]: as they are when
/// they fit, else scaled down alike, so every badge keeps its whole name at
/// one size. Not past [minScale], where text gets too small to read: from
/// there the widest columns give the rest, coming down to one width, so a
/// short line name (S5, 4), whole in a few characters, stays whole and a
/// long one (ICE 1601) is cut short. Only when not even the gaps fit is
/// everything, gaps too, scaled down alike.
({List<double> widths, double gap}) fitColumns(
  List<double> widths,
  double room, {
  required double gap,
  double minScale = 0,
}) {
  final gaps = gap * math.max(0, widths.length - 1);
  final natural = widths.fold(0.0, (sum, width) => sum + width);
  if (natural + gaps <= room) return (widths: widths, gap: gap);
  final space = room - gaps;
  if (space <= 0) {
    final scale = math.max(0.0, room) / (natural + gaps);
    return (
      widths: [for (final width in widths) width * scale],
      gap: gap * scale,
    );
  }
  final scale = space / natural;
  if (scale >= minScale) {
    return (widths: [for (final width in widths) width * scale], gap: gap);
  }
  // The cap every column wider than it comes down to: the narrow columns
  // keep their (scaled) width, and the rest share what is left evenly.
  final scaled = [for (final width in widths) width * minScale];
  final sorted = [...scaled]..sort();
  var left = space;
  var cap = space / scaled.length;
  for (final (i, width) in sorted.indexed) {
    cap = left / (sorted.length - i);
    if (width >= cap) break;
    left -= width;
  }
  return (widths: [for (final width in scaled) math.min(width, cap)], gap: gap);
}

/// The number in a line's name, "597" of "ICE 597": what a badge too narrow
/// for the whole name keeps, since tickets and departure boards go by it.
/// Null for a name of one word, or one not ending in a number.
String? lineNumberOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.length < 2) return null;
  final last = parts.last;
  return RegExp(r'\d').hasMatch(last) ? last : null;
}
