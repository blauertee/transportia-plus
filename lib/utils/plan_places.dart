import '../models/saved_trip.dart';
import 'geo_utils.dart';
import 'trip_plan_summary.dart';

/// Which place a plan starts at and which it ends at, as its row marks them:
/// starts numbered, destinations lettered. Null for a side with no mark.
typedef PlaceMarks = ({String? start, String? end});

const PlaceMarks kNoPlaceMarks = (start: null, end: null);

/// The marks of [plans], Plan A first: its start is 1 and its destination a,
/// and further places follow in the order they come.
///
/// A side has marks once two plans differ on it, and then on every plan, so
/// that a plan without one can't be taken for going where the one above does.
List<PlaceMarks> placeMarksOf(List<SavedTrip> plans) {
  final starts = _numbered([
    for (final plan in plans) (plan.fromLat, plan.fromLon),
  ]);
  final ends = _numbered([for (final plan in plans) (plan.toLat, plan.toLon)]);
  return [
    for (final i in Iterable<int>.generate(plans.length))
      (
        start: starts == null ? null : '${starts[i] + 1}',
        end: ends == null ? null : _letterOf(ends[i]),
      ),
  ];
}

typedef _Place = (double lat, double lon);

/// For each of [places] which one it is, from 0 in the order they come; null
/// when they are all the same.
List<int>? _numbered(List<_Place> places) {
  final known = <_Place>[];
  final numbers = [
    for (final place in places)
      switch (known.indexWhere((other) => _isSame(other, place))) {
        -1 => (known..add(place)).length - 1,
        final number => number,
      },
  ];
  return known.length > 1 ? numbers : null;
}

bool _isSame(_Place a, _Place b) =>
    coordinateDistanceInMeters(a.$1, a.$2, b.$1, b.$2) <= kSameStartMeters;

/// Small, since the capitals name the plans. Past z, numbers go on.
String _letterOf(int index) {
  final code = 'a'.codeUnitAt(0) + index;
  return code <= 'z'.codeUnitAt(0) ? String.fromCharCode(code) : '${index + 1}';
}
