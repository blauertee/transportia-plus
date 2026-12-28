import '../models/itinerary.dart';
import 'duration_formatter.dart';
import 'leg_helper.dart';

/// Words for a leg [Leg.isOnWheels]: a bike, a car, a shared vehicle.

/// What it is called: "Bike", "Shared scooter".
String wheelsName(Leg leg) => switch (leg.transitMode) {
  TransitMode.rental => 'Shared ${_vehicleOf(leg)}',
  // The same word whether the rider drives, parks or is dropped off: which of
  // them it is, the planner's answer doesn't say.
  TransitMode.car || TransitMode.carParking || TransitMode.carDropoff => 'Car',
  _ => getTransitModeName(leg.mode),
};

String _vehicleOf(Leg leg) => switch (leg.rental?.formFactor) {
  RentalFormFactor.bicycle || RentalFormFactor.cargoBicycle => 'bike',
  RentalFormFactor.scooterStanding ||
  RentalFormFactor.scooterSeated => 'scooter',
  RentalFormFactor.moped => 'moped',
  RentalFormFactor.car => 'car',
  _ => 'vehicle',
};

/// "11m · 2.4 km · Dott berlin".
String wheelsInWords(Leg leg) => [
  formatDuration(leg.endTime.difference(leg.startTime).inSeconds),
  if ((leg.distance ?? 0) > 0) formatDistanceKm(leg.distance!, decimals: 1),
  ?_clean(leg.rental?.systemName),
].join(' · ');

/// The station a shared vehicle is taken from, where it has to go back to one.
/// One that can be left anywhere only has a code for where it stands.
String? rentalStationOf(Leg leg) => _clean(leg.rental?.toStationName) == null
    ? null
    : _clean(leg.rental?.fromStationName);

/// The name of where [leg] ends, where the data has one: the station a shared
/// vehicle goes back to, or a stop.
String? wheelsEndName(Leg leg) =>
    _clean(leg.rental?.toStationName) ??
    (leg.to.isStop ? _clean(leg.toName) : null);

/// What happens to the vehicle at the end; null where what follows says so, and
/// for the rider's own bike, which may come along.
String? wheelsLeftWords(Leg leg) => switch (leg.transitMode) {
  TransitMode.rental when _clean(leg.rental?.toStationName) != null =>
    'Return the ${_vehicleOf(leg)}',
  TransitMode.rental when leg.to.isStop => null,
  TransitMode.rental => 'Park the ${_vehicleOf(leg)}',
  TransitMode.car ||
  TransitMode.carParking ||
  TransitMode.carDropoff => 'Leave the car',
  _ => null,
};

String? _clean(String? text) {
  final trimmed = text?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}
