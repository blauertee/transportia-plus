import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/transit_mode_group.dart';
import 'package:transportia/models/transit_mode_ranking.dart';
import 'package:transportia/models/transitous/enums.dart';

void main() {
  test('every mode a leg can be in has one place in the ranking', () {
    expect(kTransitModeRanking.toSet(), hasLength(kTransitModeRanking.length));
    const never = {
      // Asked for, never answered with.
      TransitMode.transit,
      TransitMode.hgv,
      TransitMode.debugBusRoute,
      TransitMode.debugRailwayRoute,
      TransitMode.debugFerryRoute,
    };
    for (final mode in TransitMode.values) {
      expect(
        mode.rank == kUnrankedMode,
        never.contains(mode),
        reason: mode.wireName,
      );
    }
  });

  test('long distance before regional, city lines before walks', () {
    final ranks = [
      for (final mode in [
        TransitMode.highspeedRail,
        TransitMode.coach,
        TransitMode.regionalRail,
        TransitMode.suburban,
        TransitMode.subway,
        TransitMode.tram,
        TransitMode.bus,
        TransitMode.walk,
      ])
        mode.rank,
    ];
    expect(ranks, [...ranks]..sort());
    expect(ranks.toSet(), hasLength(ranks.length));
  });

  test('a deprecated alias ranks as what it stands for', () {
    expect(TransitMode.metro.rank, TransitMode.subway.rank);
    expect(TransitMode.regionalFastRail.rank, TransitMode.regionalRail.rank);
    expect(TransitMode.cableCar.rank, TransitMode.aerialLift.rank);
  });

  test('a journey is known by its long-distance rides and flights', () {
    expect(TransitMode.values.where((mode) => mode.isMainRide).toSet(), {
      TransitMode.airplane,
      ...TransitModeGroup.longDistance,
    });
  });
}
