import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/transitous/enums.dart';
import '../utils/transportia_icons.dart';

/// How a mode is drawn and what it is called, wherever the app shows it.
@immutable
class ModeLook {
  const ModeLook(this.name, this.icon, this.iconName);

  /// Rider-facing name, in the singular: `Regional rail`.
  final String name;

  final IconData icon;

  /// What [icon] is saved as, for the icons a rider can keep: a hearted
  /// stop's, a quick-access section's. `AppIcons` resolves it.
  final String iconName;
}

/// The look of every mode. The only place a mode gets an icon or a name:
/// anything that draws one reads it here, through [lookOf] or, for a mode as
/// the server spells it, `getLegIcon` and `getTransitModeName`.
///
/// Trains and buses follow one rule: from the front when they are local,
/// from the side when they go far.
///
/// Holds every [TransitMode] but the debug routes, which no rider sees.
const Map<TransitMode, ModeLook> kModeLooks = {
  // Rail.
  TransitMode.highspeedRail: ModeLook(
    'High-speed rail',
    LucideIcons.trainHighSpeed,
    'lucide:train-high-speed',
  ),
  TransitMode.longDistance: ModeLook(
    'Intercity rail',
    LucideIcons.trainHighSpeed,
    'lucide:train-high-speed',
  ),
  TransitMode.nightRail: ModeLook(
    'Night rail',
    LucideIcons.trainHighSpeed,
    'lucide:train-high-speed',
  ),
  TransitMode.regionalRail: _regionalRail,
  TransitMode.regionalFastRail: _regionalRail,
  TransitMode.rail: ModeLook(
    'Rail',
    LucideIcons.trainFront,
    'lucide:train-front',
  ),
  // Lucide calls this one a tram, but it is the face of a Berlin S-Bahn.
  TransitMode.suburban: ModeLook(
    'Suburban rail',
    LucideIcons.tramFront,
    'lucide:tram-front',
  ),
  TransitMode.subway: _subway,
  TransitMode.metro: _subway,
  TransitMode.tram: ModeLook('Tram', TransportiaIcons.tram, 'transportia:tram'),

  // Road.
  TransitMode.bus: ModeLook('Bus', LucideIcons.busFront, 'lucide:bus-front'),
  TransitMode.coach: ModeLook(
    'Long-distance bus',
    LucideIcons.bus,
    'lucide:bus',
  ),
  TransitMode.odm: ModeLook(
    'On demand',
    LucideIcons.carTaxiFront,
    'lucide:car-taxi-front',
  ),
  TransitMode.flex: ModeLook(
    'Flexible',
    LucideIcons.carTaxiFront,
    'lucide:car-taxi-front',
  ),
  TransitMode.rideSharing: ModeLook(
    'Ride share',
    LucideIcons.carFront,
    'lucide:car-front',
  ),

  // Water, air and cable.
  TransitMode.ferry: ModeLook('Ferry', LucideIcons.ship, 'lucide:ship'),
  TransitMode.airplane: ModeLook('Flight', LucideIcons.plane, 'lucide:plane'),
  TransitMode.funicular: ModeLook(
    'Funicular',
    LucideIcons.cableCar,
    'lucide:cable-car',
  ),
  TransitMode.aerialLift: _cableCar,
  TransitMode.arealLift: _cableCar,
  TransitMode.cableCar: _cableCar,

  // The rider's own way.
  TransitMode.walk: ModeLook(
    'Walk',
    LucideIcons.footprints,
    'lucide:footprints',
  ),
  TransitMode.bike: ModeLook('Bike', LucideIcons.bike, 'lucide:bike'),
  // For a rental whose kind is not known; `rentalIcon` has the others.
  TransitMode.rental: ModeLook('Rental', LucideIcons.scooter, 'lucide:scooter'),
  // From the side, so that a car from the front is someone else's.
  TransitMode.car: ModeLook('Drive', LucideIcons.car, 'lucide:car'),
  TransitMode.hgv: ModeLook('Lorry', LucideIcons.truck, 'lucide:truck'),
  TransitMode.carParking: ModeLook(
    'Park & ride',
    LucideIcons.squareLetterP,
    'lucide:square-letter-p',
  ),
  TransitMode.carDropoff: ModeLook('Drop-off', LucideIcons.car, 'lucide:car'),

  // Vague on purpose.
  TransitMode.transit: ModeLook(
    'Transit',
    LucideIcons.trainFront,
    'lucide:train-front',
  ),
  TransitMode.other: ModeLook('Other', LucideIcons.shapes, 'lucide:shapes'),
};

const _regionalRail = ModeLook(
  'Regional rail',
  LucideIcons.trainFront,
  'lucide:train-front',
);
const _subway = ModeLook(
  'Subway',
  LucideIcons.trainFrontTunnel,
  'lucide:train-front-tunnel',
);
const _cableCar = ModeLook(
  'Cable car',
  LucideIcons.cableCar,
  'lucide:cable-car',
);

/// The look of [mode]; a mode without one looks like [TransitMode.other].
ModeLook lookOf(TransitMode mode) =>
    kModeLooks[mode] ?? kModeLooks[TransitMode.other]!;

/// What a rented vehicle of [factor] is drawn as in a journey: the vehicle
/// itself. One of no known kind looks like any [TransitMode.rental].
IconData rentalIcon(RentalFormFactor? factor) => switch (factor) {
  RentalFormFactor.bicycle ||
  RentalFormFactor.cargoBicycle => lookOf(TransitMode.bike).icon,
  RentalFormFactor.car => lookOf(TransitMode.car).icon,
  RentalFormFactor.scooterStanding ||
  RentalFormFactor.scooterSeated ||
  RentalFormFactor.moped ||
  RentalFormFactor.other ||
  null => lookOf(TransitMode.rental).icon,
};
