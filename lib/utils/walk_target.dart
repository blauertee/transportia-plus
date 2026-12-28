import '../models/itinerary.dart';
import 'geo_utils.dart';
import 'journey_graph.dart' show GraphStation;
import 'station_names.dart';

/// The most two platforms of one station are apart, in a straight line. The
/// furthest in the captures are 257 m, at Freiburg; Paris-Nord and Paris Est
/// are 520.
const double kSameStationMetres = 300;

/// Where a walk between two rides leads, as someone getting off sees it: the
/// itinerary names a place again only where the rider has to go to another one.
sealed class WalkTarget {
  const WalkTarget();

  /// Where the walk from [from] to [to] leads. [fromName] is what the page has
  /// called the place so far, where that is not the feed's own name for it.
  ///
  /// An address, a square or the rider's own position has no stop id, and is
  /// another place than a stop even where the two share a name:
  /// "Alexanderplatz" is where the walk to "S+U Alexanderplatz Bhf" starts.
  ///
  /// The ids decide where both feeds know the station, then the names. In
  /// doubt it is another station: a name said twice costs a line, one left out
  /// sends the rider to the wrong platforms.
  factory WalkTarget.between(
    TransitPlace from,
    TransitPlace to, {
    String? fromName,
  }) {
    if (to.name.isEmpty) return const SameStation();
    if (_isStop(from) != _isStop(to)) {
      return AnotherStation(stopInWords(to.name));
    }
    final here = fromName ?? from.name;
    if (here.isEmpty) return const SameStation();
    final isOneStation = _keyOf(from) == _keyOf(to);
    if (isOneStation || shortStationName(here) == shortStationName(to.name)) {
      final part = _part(to.name);
      if (part != null && part != _part(here)) return StationPart(part);
      return !isOneStation && _areTwoStopsOfOneTown(here, to.name)
          ? AnotherStation(to.name)
          : const SameStation();
    }
    final isNear =
        coordinateDistanceInMeters(from.lat, from.lon, to.lat, to.lon) <=
        kSameStationMetres;
    return isNear && _isSameInOtherWords(here, to.name)
        ? const SameStation()
        : AnotherStation(stopInWords(to.name));
  }
}

/// Whether [a] and [b] are one station to a rider of the trip, who boards or
/// gets off at either: by the ids where both feeds know it, then by the rules
/// of [WalkTarget]. Two platforms are; a stop and an address of the same name,
/// and a station and the tram stop outside it, are not: there is a way between
/// them that somebody has to know.
///
/// Unlike the two ends of a walk these can be anywhere, so names alone never
/// make them one: there is more than one "Hauptbahnhof".
bool isOneStation(TransitPlace a, TransitPlace b) {
  if (_keyOf(a) == _keyOf(b)) return true;
  if (a.name.isEmpty || b.name.isEmpty) return false;
  return coordinateDistanceInMeters(a.lat, a.lon, b.lat, b.lon) <=
          kSameStationMetres &&
      WalkTarget.between(a, b) is SameStation &&
      WalkTarget.between(b, a) is SameStation;
}

/// The station the rider is at already, however the other feed spells it.
class SameStation extends WalkTarget {
  const SameStation();
}

/// Another part of it: "Tram/Bus", of "Leipzig, Hauptbahnhof (Tram/Bus)".
class StationPart extends WalkTarget {
  const StationPart(this.name);
  final String name;
}

/// Another place, with a name of its own on its signs.
class AnotherStation extends WalkTarget {
  const AnotherStation(this.name);
  final String name;
}

/// [name] within a sentence: without the town in its brackets, which a walk
/// never leaves ("U Strausberger Platz (Berlin)"). Kept whole where hardly
/// anything would be left ("Paris (Bercy Seine)").
String stopInWords(String name) {
  final bare = name.replaceFirst(_brackets, '').trim();
  return bare.contains(' ') ? bare : name;
}

bool _isStop(TransitPlace place) => place.stopId?.isNotEmpty ?? false;

String _keyOf(TransitPlace place) => GraphStation(
  id: place.parentId ?? place.stopId ?? place.name,
  name: place.name,
).key;

final RegExp _brackets = RegExp(r'\s*\(([^)]*)\)\s*$');

String? _bracketed(String name) => _brackets.firstMatch(name)?.group(1);

/// The bracketed end of [name] where it says which part of a station it is,
/// not which town the station is in ("Alexanderplatz (Berlin)").
String? _part(String name) {
  final bracketed = _bracketed(name);
  return bracketed != null && _stationPart.hasMatch(bracketed)
      ? bracketed
      : null;
}

final RegExp _stationPart = RegExp(
  r'\b(tram|bus|zob|stadtbahn|u-bahn|s-bahn|fernbus|tief|oben|unten)\b',
  caseSensitive: false,
);

/// One town's two coach stops, told apart only in their brackets: "Paris
/// (Bercy Seine)" and "Paris (Gallieni)".
bool _areTwoStopsOfOneTown(String a, String b) {
  final here = _bracketed(a);
  final there = _bracketed(b);
  return here != null && there != null && here != there;
}

/// Whether [a] and [b] are one name put differently: "Freiburg Hauptbahnhof"
/// and "Freiburg (im Breisgau) central station", "Gare de l'Est" and "Paris
/// Est". Only for places next to each other: the town counts for nothing here.
bool _isSameInOtherWords(String a, String b) {
  final here = _StationWords(a);
  final there = _StationWords(b);
  if (here.own.isEmpty || there.own.isEmpty) return here.isMain && there.isMain;
  return here.own.join(' ') == there.own.join(' ') ||
      here.leavesOutTownOf(there) ||
      there.leavesOutTownOf(here);
}

/// What of a station's name says which one it is.
class _StationWords {
  factory _StationWords(String name) {
    final lower = name.toLowerCase();
    final words = lower
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .replaceAll(_main, ' ')
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((word) => word.isNotEmpty)
        .toList();
    return _StationWords._(
      own: [
        for (final word in words)
          if (!_general.contains(word)) word,
      ],
      isMain: lower.contains(_main),
      startsWithStation: _station.contains(words.firstOrNull),
    );
  }

  const _StationWords._({
    required this.own,
    required this.isMain,
    required this.startsWithStation,
  });

  final List<String> own;

  /// It is the town's main station: "Hbf", "Centraal".
  final bool isMain;

  /// "Gare du Nord", which leaves out the town that "Paris-Nord" has.
  final bool startsWithStation;

  bool leavesOutTownOf(_StationWords other) =>
      startsWithStation && own.join(' ') == other.own.skip(1).join(' ');

  static final RegExp _main = RegExp(
    r'\b(hauptbahnhof|hbf|central station|centraal|centrale)\b',
  );
  static const Set<String> _station = {
    'bahnhof',
    'bf',
    'bhf',
    'gare',
    'station',
  };
  static const Set<String> _general = {
    ..._station,
    's',
    'u',
    'd',
    'de',
    'du',
    'des',
    'l',
    'la',
    'le',
    'railway',
    'train',
  };
}
