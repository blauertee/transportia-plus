import 'dart:math' as math;

/// Which of a trip's [count] plans have room for their times in a switcher
/// [width] wide, in plan order; the rest show only their letter.
///
/// Plans give up their times from the last one back, until every one that
/// keeps them gets [fullWidth]. The [selected] one never does: it is the
/// plan being read.
List<bool> plansWithTimes({
  required int count,
  required int selected,
  required double width,
  required double fullWidth,
  required double letterWidth,
}) {
  final full = List.filled(count, true);
  var needed = count * fullWidth;
  for (var i = count - 1; i >= 0 && needed > width; i--) {
    if (i == selected) continue;
    full[i] = false;
    needed -= fullWidth - letterWidth;
  }
  return full;
}

/// How wide the open plan stands in a switcher [width] wide whose plans
/// don't all fit, even with only the open one's times shown, so that it
/// scrolls; null while they do fit.
///
/// It takes what is left beside the letters, cut so that the edge halves
/// the last one in view: a letter cut off says there are more to swipe to,
/// one ending at the edge looks like the last. That is at least
/// [fullWidth], unless that leaves no room for half a letter.
double? scrollingOpenWidth({
  required int count,
  required double width,
  required double fullWidth,
  required double letterWidth,
}) {
  final room = width - fullWidth;
  if ((count - 1) * letterWidth <= room) return null;
  final whole = math.max(0, (room / letterWidth - 0.5).floor());
  return width - (whole + 0.5) * letterWidth;
}
