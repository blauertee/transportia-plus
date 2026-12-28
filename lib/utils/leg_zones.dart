import '../models/transitous/json.dart';

/// The time zone at either end of a leg; null where nothing near it has one.
typedef LegZones = ({String? from, String? to});

/// The time zone each of [legs] starts and ends in, from their JSON.
///
/// The planner names it for every stop. A place without one, such as a street
/// address in an older answer, takes that of the place next to it: where two
/// legs meet they are at the same place, and otherwise the nearest along the
/// journey that has one, the one ahead before the one behind.
List<LegZones> zonesOfLegs(List<Object?> legs) {
  String? zoneOf(Object? leg, String end) {
    final tz = asString(asMap(asMap(leg)?[end])?['tz']);
    return tz == null || tz.isEmpty ? null : tz;
  }

  final ends = [
    for (final leg in legs) ...[zoneOf(leg, 'from'), zoneOf(leg, 'to')],
  ];
  if (!ends.contains(null)) return _paired(ends);
  final met = [...ends];
  // A leg ends where the next one starts.
  for (var i = 1; i + 1 < ends.length; i += 2) {
    met[i] ??= ends[i + 1];
    met[i + 1] ??= ends[i];
  }
  return _paired([for (var i = 0; i < met.length; i++) _nearest(met, i)]);
}

String? _nearest(List<String?> zones, int at) {
  for (var away = 0; away < zones.length; away++) {
    final ahead = zones.elementAtOrNull(at + away);
    if (ahead != null) return ahead;
    if (at - away >= 0 && zones[at - away] != null) return zones[at - away];
  }
  return null;
}

List<LegZones> _paired(List<String?> ends) => [
  for (var i = 0; i < ends.length; i += 2) (from: ends[i], to: ends[i + 1]),
];
