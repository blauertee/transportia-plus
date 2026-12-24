import 'dart:math' as math;

import 'package:flutter/widgets.dart' show IconData;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/itinerary.dart';
import 'departure_label.dart';
import 'itinerary_text.dart';
import 'still_works.dart';

/// What makes some of several results stand out.
enum ResultMark {
  shortest(LucideIcons.timer, label: 'Shortest trip'),
  earliest(LucideIcons.flag, label: 'First to arrive'),
  fewestChanges(LucideIcons.repeat, label: 'Fewest changes');

  const ResultMark(this.icon, {required this.label});

  final IconData icon;

  /// Read out in the icon's place.
  final String label;
}

/// Which results of a search take the least time, which get in first, and
/// which have the fewest changes.
class ResultMarks {
  const ResultMarks._(this._best);

  /// Nothing marked: the plans of a trip, which are no search's results.
  static const none = ResultMarks._({});

  /// Of [results], as they stand at [now].
  ///
  /// Results that say the same, to the minute the app prints, are marked
  /// alike: two journeys on one last train arrive at one time, which the
  /// Mesh writes once for both. With all of them saying the same, there is
  /// nothing to mark.
  ///
  /// One that has left, or has a ride cancelled or a change that will be
  /// missed, can't be taken as it says, so it neither gets a mark nor
  /// keeps another from one.
  factory ResultMarks.of(List<Itinerary> results, {required DateTime now}) {
    final open = [
      for (final result in results)
        if (!_hasLeft(result, now) && PlanBreak.of(result) == null) result,
    ];
    return ResultMarks._({
      ResultMark.shortest: _least(open, _minutes),
      ResultMark.earliest: _least(open, _arrival),
      ResultMark.fewestChanges: _least(open, (result) => result.transfers),
    });
  }

  final Map<ResultMark, Set<Itinerary>> _best;

  /// The marks [result] carries.
  Set<ResultMark> of(Itinerary result) => {
    for (final MapEntry(key: mark, value: results) in _best.entries)
      if (results.contains(result)) mark,
  };

  static bool _hasLeft(Itinerary result, DateTime now) =>
      departureLabel(result, now: now)?.hasDeparted ?? false;

  static int _minutes(Itinerary result) =>
      result.duration ~/ Duration.secondsPerMinute;

  static int _arrival(Itinerary result) =>
      result.endTime.millisecondsSinceEpoch ~/ Duration.millisecondsPerMinute;

  /// Those of [results] with the least [value]; none when it is the same
  /// for all of them.
  static Set<Itinerary> _least(
    List<Itinerary> results,
    int Function(Itinerary) value,
  ) {
    if (results.isEmpty) return const {};
    final least = results.map(value).reduce(math.min);
    final best = {
      for (final result in results)
        if (value(result) == least) result,
    };
    return best.length == results.length ? const {} : best;
  }
}

/// A journey's changes in words, saying so where they are the fewest.
String changesLabel(int transfers, Set<ResultMark> marks) =>
    marks.contains(ResultMark.fewestChanges)
    ? '${changesText(transfers)}, the fewest'
    : changesText(transfers);
