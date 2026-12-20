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
  for (final i in start.journeys) {
    final name = savedName?.call(i);
    if (!isPlaceholderEndpointName(name)) return name!.trim();
  }
  final own = start.place.name;
  if (!isPlaceholderEndpointName(own)) return shortStationName(own.trim());
  final first = journeys[start.journeys.first].legs;
  final boards = first.where((leg) => leg.isRide).firstOrNull?.from.name;
  if (isPlaceholderEndpointName(boards)) return 'Start';
  return '$_kNear${shortStationName(boards!.trim())}';
}

const String _kNear = 'Near ';

/// "from" a place called [name], as [startName] names it: "from Berlin
/// Hbf", "from near Alexanderplatz".
String fromPlace(String name) => name.startsWith(_kNear)
    ? 'from near ${name.substring(_kNear.length)}'
    : 'from $name';

/// Which journeys start at [start], to tell it from the others: by their
/// plan letters when every one of them is a lettered plan ([letters], by
/// journey), else as the [selected] journey or other journeys.
String startNote(
  JourneyStart start, {
  required int selected,
  Map<int, String> letters = const {},
}) {
  final lettered = [
    for (final i in start.journeys)
      if (letters[i] case final letter? when letter.isNotEmpty) letter,
  ];
  if (lettered.length == start.journeys.length) {
    if (lettered.length == 1) return 'Where Plan ${lettered.single} starts';
    final last = lettered.removeLast();
    return 'Where Plans ${lettered.join(', ')} and $last start';
  }
  final others = start.journeys.where((i) => i != selected).length;
  if (others == 0) return 'Where this journey starts';
  if (others < start.journeys.length) {
    return 'Where this journey and ${others == 1 ? 'another' : '$others others'} start';
  }
  return others == 1
      ? 'Where another journey starts'
      : 'Where $others other journeys start';
}
