import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/transitous/enums.dart';
import 'package:transportia/utils/told_tracks.dart';

void main() {
  test('trains from regional ones up have their tracks told, known or not', () {
    for (final calls in [
      <({TransitMode? mode, String? track})>[],
      [(mode: TransitMode.regionalRail, track: null)],
    ]) {
      final tracks = ToldTracks(calls);
      for (final mode in [
        TransitMode.regionalRail,
        TransitMode.regionalFastRail,
        TransitMode.rail,
        TransitMode.nightRail,
        TransitMode.longDistance,
        TransitMode.highspeedRail,
      ]) {
        expect(tracks.has(mode), isTrue, reason: mode.name);
      }
    }
  });

  test('any other type has none told where none is known', () {
    for (final calls in [
      <({TransitMode? mode, String? track})>[],
      [
        for (final mode in TransitMode.values) (mode: mode, track: null),
        (mode: TransitMode.regionalRail, track: '4'),
      ],
    ]) {
      final tracks = ToldTracks(calls);
      for (final mode in [
        TransitMode.suburban,
        TransitMode.subway,
        TransitMode.tram,
        TransitMode.ferry,
        TransitMode.bus,
        TransitMode.coach,
        TransitMode.other,
      ]) {
        expect(tracks.has(mode), isFalse, reason: mode.name);
      }
    }
  });

  test('one known track has all of its type told, and no other', () {
    final tracks = ToldTracks([
      (mode: TransitMode.suburban, track: null),
      (mode: TransitMode.suburban, track: '16'),
      (mode: TransitMode.bus, track: null),
    ]);
    expect(tracks.has(TransitMode.suburban), isTrue);
    expect(tracks.has(TransitMode.subway), isFalse);
    expect(tracks.has(TransitMode.bus), isFalse);
  });

  test('two names of one type are one', () {
    expect(
      ToldTracks([
        (mode: TransitMode.metro, track: '1'),
      ]).has(TransitMode.subway),
      isTrue,
    );
    expect(
      ToldTracks([
        (mode: TransitMode.subway, track: '1'),
      ]).has(TransitMode.metro),
      isTrue,
    );
  });

  test('a mode nobody knows has none told, whatever it has', () {
    final tracks = ToldTracks([(mode: null, track: '1')]);
    expect(tracks.has(null), isFalse);
    expect(tracks.has(TransitMode.bus), isFalse);
  });
}
