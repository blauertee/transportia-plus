import 'package:flutter/foundation.dart' show mergeSort;

import '../models/itinerary.dart';
import 'time_utils.dart';

/// Whether [result] gets in after the time asked to arrive [by], in the
/// minutes the app prints: 09:00 and some seconds is in time for 09:00.
bool isTooLate(Itinerary result, {required DateTime by}) =>
    result.endTime.isAfter(by) && !isSameMinute(result.endTime, by);

/// The results of a search by arrival, first to arrive first, and where
/// among them those too late for it start: at the end when there are none.
///
/// The planner answers such a search in this order, and cuts its pages by it:
/// an earlier or a later page goes on at an end of the list. What the app
/// puts together itself (faster routes, backups) is brought into it here.
/// Those that arrive together stay as they came.
({List<Itinerary> results, int firstTooLate}) byArrival(
  List<Itinerary> results, {
  required DateTime by,
}) {
  final sorted = [...results];
  mergeSort(sorted, compare: (a, b) => a.endTime.compareTo(b.endTime));
  final at = sorted.indexWhere((result) => isTooLate(result, by: by));
  return (results: sorted, firstTooLate: at < 0 ? sorted.length : at);
}

/// The one of [results] to start from when the rider has to be there [by] a
/// time: of those in time, the one that leaves last, and of several leaving
/// together the first to arrive. With none in time, the first to arrive. Null
/// when there are none.
Itinerary? bestFit(List<Itinerary> results, {required DateTime by}) {
  if (results.isEmpty) return null;
  final fits = results.where((result) => !isTooLate(result, by: by));
  if (fits.isEmpty) return results.reduce(_firstToArrive);
  return fits.reduce(
    (a, b) => switch (a.startTime.compareTo(b.startTime)) {
      0 => _firstToArrive(a, b),
      < 0 => b,
      _ => a,
    },
  );
}

/// What the Mesh opens on when the rider has to be there [by] a time, with
/// [best] picked out of [results]: down to the time asked for, so that it is
/// in place before anything late is loaded, and from where the next best in
/// time leaves, so that there is one to compare with.
///
/// Neither when it is further from [best] than that takes itself: it would
/// only make everything small.
({DateTime from, DateTime until}) openingSpan(
  Itinerary best,
  List<Itinerary> results, {
  required DateTime by,
}) {
  final reach = best.endTime.difference(best.startTime);
  final spare = by.difference(best.endTime);
  var from = best.startTime;
  for (final result in results) {
    final leaves = result.startTime;
    if (isTooLate(result, by: by) || !leaves.isBefore(best.startTime)) continue;
    if (best.startTime.difference(leaves) > reach) continue;
    if (from == best.startTime || leaves.isAfter(from)) from = leaves;
  }
  return (
    from: from,
    until: spare.isNegative || spare > reach ? best.endTime : by,
  );
}

Itinerary _firstToArrive(Itinerary a, Itinerary b) =>
    b.endTime.isBefore(a.endTime) ? b : a;
