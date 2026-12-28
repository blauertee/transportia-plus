import '../models/itinerary.dart';
import 'journey_bars.dart' show PlacedBar;
import 'journey_graph.dart' show GraphRide;
import 'journey_line.dart';
import 'line_branches.dart';

/// Another way under the strip's bars: what it rides beside the journey shown,
/// from where it leaves that to where it is back on it, or there.
class StripLane {
  StripLane._(this.branch, this.rides, this.leaves, this.ends);

  final LineBranch branch;

  /// Its own rides, up to where it gets back on.
  final List<Leg> rides;

  /// When it leaves the journey shown, and when it is back or there.
  final DateTime leaves;
  final DateTime ends;

  /// Which row it runs in, from the top.
  int get row => _row;
  int _row = 0;
}

/// [branches] of [line] as lanes, those at the same time under each other: the
/// ones over soonest on top, where fewer lines cross.
List<StripLane> stripLanesOf(JourneyLine line, List<LineBranch> branches) {
  final lanes = [
    for (final branch in branches)
      if (_ridesOf(branch) case final rides when rides.isNotEmpty)
        StripLane._(
          branch,
          rides,
          branch.from == 0
              ? rides.first.startTime
              : line.steps[branch.from].starts,
          branch.way.backOn?.startTime ?? branch.way.arrival,
        ),
  ]..sort((a, b) => a.ends.compareTo(b.ends));
  final rowEnds = <DateTime>[];
  for (final lane in lanes) {
    final free = rowEnds.indexWhere((end) => !end.isAfter(lane.leaves));
    if (free < 0) {
      lane._row = rowEnds.length;
      rowEnds.add(lane.ends);
    } else {
      lane._row = free;
      rowEnds[free] = lane.ends;
    }
  }
  return lanes;
}

List<Leg> _ridesOf(LineBranch branch) {
  final legs = branch.way.way.itinerary.legs;
  final back = branch.way.backOn;
  final train = back == null ? null : GraphRide.trainOf(back);
  return [
    for (final leg in legs.skip(branch.way.place.rideIndex))
      if (leg.isRide) leg,
  ].takeWhile((leg) => GraphRide.trainOf(leg) != train).toList();
}

/// Where the clock is on [bars] of [line]'s own journey: as far along the bar of
/// the ride or the walk it is in, or between two.
double clockOnStrip(JourneyLine line, List<PlacedBar> bars) {
  final now = line.now;
  for (final step in line.ownSteps) {
    if (now.isBefore(step.starts) || !now.isBefore(step.ends)) continue;
    final leg = step.ride ?? step.walk;
    final own = bars.where((bar) => identical(bar.bar.leg, leg)).firstOrNull;
    // A walk is over before the ride after it leaves.
    final until = own == null
        ? step.starts
        : step.isPlace && leg!.endTime.isBefore(step.ends)
        ? leg.endTime
        : step.ends;
    if (own != null && now.isBefore(until)) {
      final passed = line.progress.fractionBetween(step.starts, until);
      return own.left + own.width * passed;
    }
    final next = bars.indexWhere(
      (bar) => !bar.bar.leg.startTime.isBefore(step.ends),
    );
    if (next == 0) return bars.first.left;
    final before = next < 0 ? bars.last : bars[next - 1];
    final from = (own ?? before).right;
    final to = next < 0 ? bars.last.right : bars[next].left;
    return from + (to - from) * line.progress.fractionBetween(until, step.ends);
  }
  return bars.last.right;
}
