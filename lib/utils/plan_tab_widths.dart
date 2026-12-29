import 'dart:math' as math;

/// Beside a tab's text, and the least of that where it lets the next tab show.
const double _kPadding = 8;
const double _kLeastPadding = 3;

/// The least of a tab to see at the row's edge for what it is, and the least
/// cut off it: one that ends right at the edge looks like the last.
const double _kLeastShown = 20;
const double _kLeastCut = 14;

const double _kStep = 0.5;

/// How wide each tab of a trip's plans is, for [contents] that need so much, in
/// a row of [room]. Where all fit they share it: alike where that is enough for
/// each, else what is left over. Where they don't, the row scrolls, and the tab
/// at its edge is cut in two, so that it shows there is more.
List<double> planTabWidths(List<double> contents, double room) {
  if (contents.isEmpty) return const [];
  double widthOf(double content, double padding) => content + 2 * padding;
  double all(double padding) =>
      contents.fold(0, (sum, content) => sum + widthOf(content, padding));

  if (all(_kLeastPadding) > room) {
    final padding = _cuttingPadding(contents, room);
    return [for (final content in contents) widthOf(content, padding)];
  }
  final padding = all(_kPadding) <= room ? _kPadding : _kLeastPadding;
  final widths = [for (final content in contents) widthOf(content, padding)];
  final equal = room / contents.length;
  if (widths.reduce(math.max) <= equal) {
    return List.filled(contents.length, equal);
  }
  final over = (room - all(padding)) / contents.length;
  return [for (final width in widths) width + over];
}

/// The padding with which the edge of [room] cuts a tab in two.
double _cuttingPadding(List<double> contents, double room) {
  for (var padding = _kPadding; padding >= _kLeastPadding; padding -= _kStep) {
    var left = room;
    for (final content in contents) {
      final width = content + 2 * padding;
      if (width <= left) {
        left -= width;
        continue;
      }
      if (left >= _kLeastShown && width - left >= _kLeastCut) return padding;
      break;
    }
  }
  // Nothing of the next shows either way: then at least all of each tab does.
  final isTooWide = contents.reduce(math.max) + 2 * _kPadding > room;
  return isTooWide ? _kLeastPadding : _kPadding;
}
