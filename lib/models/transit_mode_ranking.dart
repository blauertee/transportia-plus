import 'transit_mode_group.dart';
import 'transitous/enums.dart';

/// Every transport type, the one a journey is known by first.
///
/// The app's one answer to "which of these matters more": which ride keeps
/// its name when there isn't room for all of them, and which mode a stop is
/// drawn as. Anything else that has to choose between modes asks this too,
/// by [TransitModeRank.rank], rather than keeping an order of its own.
///
/// Holds canonical modes only; a deprecated alias ranks as what it stands
/// for ([TransitModeGroup.canonical]).
const List<TransitMode> kTransitModeRanking = [
  TransitMode.airplane,
  TransitMode.highspeedRail,
  TransitMode.longDistance,
  TransitMode.nightRail,
  TransitMode.coach,
  // A train its feed doesn't say more about.
  TransitMode.rail,
  TransitMode.regionalRail,
  TransitMode.suburban,
  TransitMode.subway,
  TransitMode.tram,
  TransitMode.ferry,
  TransitMode.aerialLift,
  TransitMode.funicular,
  TransitMode.bus,
  TransitMode.odm,
  TransitMode.flex,
  TransitMode.rideSharing,
  TransitMode.other,
  TransitMode.car,
  TransitMode.carParking,
  TransitMode.carDropoff,
  TransitMode.rental,
  TransitMode.bike,
  TransitMode.walk,
];

/// Below every mode in [kTransitModeRanking]: a mode this app doesn't know,
/// or one no leg is ever in.
final int kUnrankedMode = kTransitModeRanking.length;

final Map<TransitMode, int> _ranks = {
  for (final mode in TransitMode.values)
    mode: switch (kTransitModeRanking.indexOf(
      TransitModeGroup.canonical(mode),
    )) {
      < 0 => kUnrankedMode,
      final at => at,
    },
};

extension TransitModeRank on TransitMode {
  /// Its place in [kTransitModeRanking]: lower matters more.
  int get rank => _ranks[this]!;

  /// Whether it runs between regions, so that a journey is known by it:
  /// [TransitModeGroup.longDistance], and flights.
  bool get isMainRide => rank <= TransitMode.coach.rank;
}
