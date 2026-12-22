import 'geo_utils.dart';

/// Two places with the same name this close are one place met twice — a stop
/// in two feeds, or a building the geocoder and the map's tiles each give a
/// centre of their own. Further apart, they are two places: the branches of
/// a chain are often a few hundred metres from each other.
const double _kSamePlaceMetres = 150;

/// What tells a place from another: its name and where it is.
typedef NamedPoint = ({String name, double lat, double lon});

/// True when [a] and [b] are one place, under the same name.
bool isSameNamedPlace(NamedPoint a, NamedPoint b) =>
    a.name.toLowerCase() == b.name.toLowerCase() &&
    coordinateDistanceInMeters(a.lat, a.lon, b.lat, b.lon) < _kSamePlaceMetres;
