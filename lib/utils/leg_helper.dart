import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../constants/mode_looks.dart';
import '../models/itinerary.dart';

/// The icon of a leg's [mode], as the server spells it. A mode this build
/// does not know gets a question mark.
IconData getLegIcon(String mode) =>
    kModeLooks[TransitMode.fromWire(mode)]?.icon ?? UiIcons.unknownMode;

/// The icon of [leg]: its mode's, or for a rental the vehicle's.
IconData legIcon(Leg leg) =>
    TransitMode.fromWire(leg.mode) == TransitMode.rental
    ? rentalIcon(leg.rental?.formFactor)
    : getLegIcon(leg.mode);

/// The name of a leg's [mode], as the server spells it. A mode this build
/// does not know keeps the server's word.
String getTransitModeName(String mode) =>
    kModeLooks[TransitMode.fromWire(mode)]?.name ?? mode;
