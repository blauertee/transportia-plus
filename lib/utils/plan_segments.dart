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
