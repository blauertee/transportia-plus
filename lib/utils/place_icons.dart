import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/transit_mode_group.dart';
import '../models/transit_mode_ranking.dart';
import '../models/transitous/enums.dart';
import 'leg_helper.dart';

/// What a stop served by [mode] is drawn as, or null when nothing drawable
/// comes of it.
///
/// An S-Bahn station counts as a railway station, which is why every train
/// is [TransitMode.rail] rather than the suburban one borrowing its leg's
/// tram.
TransitMode? _stopShownAs(TransitMode mode) => switch (mode) {
  TransitMode.funicular || TransitMode.aerialLift => TransitMode.aerialLift,
  TransitMode.airplane ||
  TransitMode.subway ||
  TransitMode.tram ||
  TransitMode.ferry ||
  TransitMode.bus ||
  TransitMode.coach => mode,
  _ => mode.isTrain ? TransitMode.rail : null,
};

/// The app's ranking, but for coaches: they matter to a journey, and stop
/// at bus stops.
int _stopRank(TransitMode shownAs) =>
    shownAs == TransitMode.coach ? kUnrankedMode : shownAs.rank;

/// A stop nothing is known to serve: one remembered before modes were, or
/// one served only by modes too vague to draw (on demand, flexible).
const IconData kUnknownStopIcon = LucideIcons.signpost;

/// The mode a stop is known by, or null when nothing drawable serves it.
///
/// A stop is called after the biggest thing that calls at it
/// ([kTransitModeRanking]): Alexanderplatz is a railway station that also
/// has buses, not a bus stop with trains. Any train answers
/// [TransitMode.rail], any cable car [TransitMode.aerialLift].
TransitMode? headlineMode(Iterable<TransitMode> modes) {
  final shown = [
    for (final mode in modes) ?_stopShownAs(TransitModeGroup.canonical(mode)),
  ]..sort((a, b) => _stopRank(a).compareTo(_stopRank(b)));
  return shown.firstOrNull;
}

/// The icon for a stop served by [modes].
IconData stopIcon(Iterable<TransitMode> modes) => switch (headlineMode(modes)) {
  final mode? => getLegIcon(mode.wireName),
  null => kUnknownStopIcon,
};

/// The icon for a place of the geocoder's [type]; a stop is drawn by what
/// serves it.
IconData placeIcon(String type, {Iterable<TransitMode> modes = const []}) =>
    switch (type.toUpperCase()) {
      'STOP' => stopIcon(modes),
      'ADDRESS' => LucideIcons.locateFixed,
      _ => LucideIcons.mapPin,
    };
