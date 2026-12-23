import 'transitous/enums.dart';

/// The kinds of vehicle the map can show or hide.
///
/// Finer than the search's `TransitModeGroup`: on the map, metro and tram are
/// switched apart, and lifts have a switch of their own.
enum VehicleModeGroup {
  train,
  metro,
  tram,
  bus,
  ferry,
  lift,
  other;

  /// The group a vehicle with the server's mode [wireName] belongs to.
  ///
  /// A missing mode, or one this build does not know, is [other], so the
  /// vehicle still has a switch that hides it.
  static VehicleModeGroup fromWire(String? wireName) {
    final mode = TransitMode.fromWire(wireName);
    return mode == null ? other : of(mode);
  }

  /// Lists every mode instead of falling back to [other], so a mode added to
  /// [TransitMode] does not compile until it is given a group here.
  static VehicleModeGroup of(TransitMode mode) => switch (mode) {
    TransitMode.rail ||
    TransitMode.highspeedRail ||
    TransitMode.longDistance ||
    TransitMode.nightRail ||
    TransitMode.regionalRail ||
    TransitMode.regionalFastRail ||
    TransitMode.suburban ||
    TransitMode.debugRailwayRoute => train,
    TransitMode.subway || TransitMode.metro => metro,
    TransitMode.tram => tram,
    TransitMode.bus || TransitMode.coach || TransitMode.debugBusRoute => bus,
    TransitMode.ferry || TransitMode.debugFerryRoute => ferry,
    TransitMode.funicular ||
    TransitMode.aerialLift ||
    TransitMode.arealLift ||
    TransitMode.cableCar => lift,
    TransitMode.airplane ||
    TransitMode.odm ||
    TransitMode.rideSharing ||
    TransitMode.flex ||
    TransitMode.transit ||
    TransitMode.other ||
    TransitMode.walk ||
    TransitMode.bike ||
    TransitMode.rental ||
    TransitMode.car ||
    TransitMode.hgv ||
    TransitMode.carParking ||
    TransitMode.carDropoff => other,
  };
}
