import '../models/itinerary.dart';
import '../models/planner_place.dart';
import 'geo_utils.dart';
import 'itinerary_leg_utils.dart' show isPlaceholderEndpointName;
import 'journey_graph.dart' show GraphStation;
import 'station_names.dart';

/// How close two journeys' starts may be and still be one place to search
/// from: a few minutes' walk apart at most, which the planner walks
/// anyway, so asking which one would be asking nothing.
const double kSameStartMeters = 200;

/// One place journeys side by side start from, and which of them do.
class JourneyStart {
  const JourneyStart(this.place, this.journeys);

  /// Where the first of [journeys] starts: its first leg's start, a stop
  /// or a point on the street.
  final TransitPlace place;

  /// Indexes of the journeys starting here, in order.
  final List<int> journeys;

  /// [place] as the planner takes it, to search from.
  PlannerPlace get plannerPlace => PlannerPlace.ofTransit(place);

  /// Whether this is [other], as [journeyStarts] tells places apart.
  bool isAt(TransitPlace other) => _sameStart(place, other);

  /// Whether this is where a search from [other] starts.
  bool isAtPlace(PlannerPlace other) => isAt(
    TransitPlace(
      name: '',
      lat: other.lat,
      lon: other.lon,
      stopId: switch (other) {
        PlannerStop(:final stopId) => stopId,
        PlannerPoint() => null,
      },
    ),
  );
}

/// The places [journeys] start from, each once: [first]'s start first,
/// then the others in the order of the journeys starting there.
///
/// Starts within [kSameStartMeters] of each other, or at one station, are
/// one place. Journeys with no legs start nowhere and are left out.
List<JourneyStart> journeyStarts(List<Itinerary> journeys, {int first = 0}) {
  final places = <TransitPlace>[];
  final starting = <List<int>>[];
  for (final (i, journey) in journeys.indexed) {
    final place = journey.legs.firstOrNull?.from;
    if (place == null) continue;
    final at = places.indexWhere((other) => _sameStart(other, place));
    if (at >= 0) {
      starting[at].add(i);
      continue;
    }
    places.add(place);
    starting.add([i]);
  }
  final starts = [
    for (final (i, place) in places.indexed) JourneyStart(place, starting[i]),
  ];
  final firsts = starts.indexWhere((start) => start.journeys.contains(first));
  if (firsts > 0) starts.insert(0, starts.removeAt(firsts));
  return starts;
}

bool _sameStart(TransitPlace a, TransitPlace b) {
  if (a.isStop && b.isStop && _stationKey(a) == _stationKey(b)) return true;
  return coordinateDistanceInMeters(a.lat, a.lon, b.lat, b.lon) <=
      kSameStartMeters;
}

/// The station [place] is a stop of, whichever feed names it; see
/// [GraphStation.key].
String _stationKey(TransitPlace place) =>
    GraphStation(id: place.parentId ?? place.stopId!, name: place.name).key;

/// What to call [start] when asking which to search from: the name the
/// first of its journeys to have one was saved from ([savedName], by
/// journey), else its stop's, else "Near" the station the first of
/// [journeys] starting there first boards at, since the planner calls a
/// point on the street "START".
String startName(
  JourneyStart start,
  List<Itinerary> journeys, {
  String? Function(int journey)? savedName,
}) {
  final first = journeys[start.journeys.first].legs;
  final boards = first.where((leg) => leg.isRide).firstOrNull?.from.name;
  for (final i in start.journeys) {
    final name = savedName?.call(i)?.trim();
    if (isPlaceholderEndpointName(name)) continue;
    // Saved under a station's own name, as when nothing better was
    // searched for, it is shortened as the graph shortens stations; a
    // name the rider gave, an address say, is kept as it is.
    final isStation = name == start.place.name.trim() || name == boards?.trim();
    return isStation ? shortStationName(name!) : name!;
  }
  final own = start.place.name;
  if (!isPlaceholderEndpointName(own)) return shortStationName(own.trim());
  if (isPlaceholderEndpointName(boards)) return 'Start';
  return '$_kNear${shortStationName(boards!.trim())}';
}

const String _kNear = 'Near ';

/// "from" a place called [name], as [startName] names it: "from Berlin
/// Hbf", "from near Alexanderplatz".
String fromPlace(String name) => name.startsWith(_kNear)
    ? 'from near ${name.substring(_kNear.length)}'
    : 'from $name';

/// Which journeys start at [start], to tell it from the others: each
/// lettered plan by its letter ([letters], by journey), the rest as the
/// [selected] journey or other journeys.
String startNote(
  JourneyStart start, {
  required int selected,
  Map<int, String> letters = const {},
}) {
  final lettered = <String>[];
  var isSelected = false;
  var others = 0;
  for (final i in start.journeys) {
    if (letters[i] case final letter? when letter.isNotEmpty) {
      lettered.add(letter);
    } else if (i == selected) {
      isSelected = true;
    } else {
      others++;
    }
  }
  final onlyPlans = !isSelected && others == 0;
  final named = [
    if (isSelected) 'this journey',
    // "Plans A and B", but "Plan A, Plan B and another": one "and" only.
    if (onlyPlans && lettered.length > 1)
      'Plans ${_andList(lettered)}'
    else
      for (final letter in lettered) 'Plan $letter',
    if (others > 0)
      switch ((isSelected || lettered.isNotEmpty, others)) {
        (true, 1) => 'another',
        (true, _) => '$others others',
        (false, 1) => 'another journey',
        (false, _) => '$others other journeys',
      },
  ];
  final verb = start.journeys.length == 1 ? 'starts' : 'start';
  return 'Where ${_andList(named)} $verb';
}

/// "A", "A and B", "A, B and C".
String _andList(List<String> items) => items.length == 1
    ? items.single
    : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}';
