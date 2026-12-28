import '../models/itinerary.dart';
import '../models/routing_options.dart';
import 'journey_graph.dart';

/// The via stops a search with something locked still has to go through.
///
/// [stay] is how long the rider has to stay at the station where the search
/// meets the rides kept, for a via stop there: the planner finds nothing
/// when told to stay where a search starts or ends, so the search has to
/// start that much later, or end that much earlier.
typedef OpenVias = ({List<ViaStopOption> stops, Duration stay});

/// The rider's [own] via stops, in their order, and the [locked] stations
/// among them, less those the rides [kept] as they are already pass. A
/// station that is both is sent once, as the rider's own.
///
/// [seam] is where the search meets [kept]: the stop it goes on from, or
/// gets to. For a ride stayed on further than [kept] has it, that is the
/// stop it is stayed on to.
///
/// The planner takes the stops in the order given. [along] is a journey
/// through them all, the one the latest station was locked on: a locked
/// station goes where it is passed there, or last where that says nothing.
OpenVias viaStopsLeft({
  required List<ViaStopOption> own,
  Iterable<GraphStation> locked = const [],
  Itinerary? along,
  List<Leg> kept = const [],
  TransitPlace? seam,
}) {
  final end = seam == null ? null : GraphStation.ofPlace(seam);
  final passed = [for (final ride in kept) ..._stopsOf(ride), ?end];
  final stops = <ViaStopOption>[];
  var stay = Duration.zero;
  for (final via in own) {
    final station = _stationOf(via);
    if (via.minimumStay == Duration.zero) {
      if (!passed.any(station.isAt)) stops.add(via);
    } else if (!_stays(kept, station, via.minimumStay)) {
      if (end == null || !station.isAt(end)) {
        stops.add(via);
      } else if (via.minimumStay > stay) {
        stay = via.minimumStay;
      }
    }
  }

  final way = [
    for (final leg in along?.legs ?? const <Leg>[])
      if (leg.isRide) ..._stopsOf(leg),
  ];
  // Where on the way each of [stops] is passed, -1 when it isn't.
  final places = <int>[];
  var from = 0;
  for (final via in stops) {
    final at = way.indexWhere(_stationOf(via).isAt, from);
    places.add(at);
    if (at >= 0) from = at;
  }
  for (final station in locked) {
    if (own.any((via) => _stationOf(via).isAt(station))) continue;
    if (passed.any(station.isAt)) continue;
    final at = way.indexWhere(station.isAt);
    final next = at < 0 ? -1 : places.indexWhere((place) => place > at);
    final index = next < 0 ? stops.length : next;
    stops.insert(
      index,
      ViaStopOption(
        stopId: station.id,
        name: station.name,
        lat: station.lat,
        lon: station.lon,
      ),
    );
    places.insert(index, at);
  }
  return (stops: stops, stay: stay);
}

GraphStation _stationOf(ViaStopOption via) =>
    GraphStation(id: via.stopId, name: via.name, lat: via.lat, lon: via.lon);

/// Every stop [ride] calls at while the rider is on it.
List<GraphStation> _stopsOf(Leg ride) => [
  for (final stop in [ride.from, ...ride.intermediateStops, ride.to])
    GraphStation.ofPlace(stop),
];

/// Whether the rider changes at [station] between two of [rides] with at
/// least [stay] there, as planned or by live times.
bool _stays(List<Leg> rides, GraphStation station, Duration stay) {
  for (var i = 1; i < rides.length; i++) {
    final (off, on) = (rides[i - 1], rides[i]);
    if (!Leg.isBareChange(off, on)) continue;
    final isThere =
        station.isAt(GraphStation.of(off, arriving: true)) ||
        station.isAt(GraphStation.of(on, arriving: false));
    if (!isThere) continue;
    final planned = (on.scheduledStartTime ?? on.startTime).difference(
      off.scheduledEndTime ?? off.endTime,
    );
    if (planned >= stay || on.startTime.difference(off.endTime) >= stay) {
      return true;
    }
  }
  return false;
}
