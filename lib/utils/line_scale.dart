import 'dart:math' as math;

/// The least a walk or a change is long on the line, and how that grows with the
/// root of the minutes it takes.
///
/// With the root and not with the time itself, or a night at a station would be
/// pages and a short change a dot: 2 minutes are 41 pixels, 75 are 120 and 8
/// hours 266. The least leaves a finger room on each of the two names beside it.
const double _kLeast = 25;
const double _kPerRootMinute = 11;

/// How much of the difference between two stretches is left where the shorter
/// one had to grow for what stands beside it.
const double _kKeptDifference = 0.35;

/// How long the line is for a walk or a change of [minutes], in pixels, where
/// nothing beside it needs more; nothing for no time at all. A ride is not on
/// this scale: each is one step, and its times say how long it takes.
double stretchLength(double minutes) =>
    minutes <= 0 ? 0 : _kLeast + _kPerRootMinute * math.sqrt(minutes);

/// The lengths of a line's walks and changes, which take [minutes] and need at
/// least [needs] for what stands beside them.
///
/// One that takes longer is never shorter, and two that take the same are the
/// same: where a short one has to grow for its text, the longer ones grow with
/// it. What takes no time is as long as it needs, and compares with nothing.
List<double> stretchLengths(List<double> minutes, List<double> needs) {
  final order = [
    for (final (i, time) in minutes.indexed)
      if (time > 0) i,
  ]..sort((a, b) => minutes[a].compareTo(minutes[b]));
  final lengths = [...needs];
  var length = 0.0;
  double? before;
  for (var i = 0; i < order.length;) {
    final time = minutes[order[i]];
    final same = order.skip(i).takeWhile((at) => minutes[at] == time).toList();
    if (before != null) {
      final grows = stretchLength(time) - stretchLength(before);
      length += grows * _kKeptDifference;
    }
    final need = same.map((at) => needs[at]).fold(0.0, math.max);
    length = [length, need, stretchLength(time)].reduce(math.max);
    for (final at in same) {
      lengths[at] = length;
    }
    before = time;
    i += same.length;
  }
  return lengths;
}
