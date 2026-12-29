import 'dart:math' as math;

import '../models/itinerary.dart';
import 'duration_formatter.dart';
import 'journey_line.dart';
import 'leg_helper.dart';
import 'station_names.dart';

/// The words beside the itinerary's line: names, times and numbers, and as
/// little as possible between them.

/// Keeps a number and its word on one line.
const String _kHardSpace = ' ';

/// A walk this long says how far it is: with what to carry, or in what weather,
/// that decides something. A shorter one only does on a change that is tight.
const int kLongWalkMinutes = 10;

/// "≈5m walk", "≈11m walk (0.73 km)".
String walkWords(
  int minutes, {
  bool isGuess = false,
  double? metres,
  bool isClose = false,
}) {
  final takes = '${isGuess ? '≈' : ''}${formatDuration(minutes * 60)}';
  final isFar = isClose || minutes >= kLongWalkMinutes;
  final distance = metres == null || metres <= 0 || !isFar
      ? ''
      : ' (${formatDistanceKm(metres).replaceFirst(' ', _kHardSpace)})';
  return '$takes${_kHardSpace}walk$distance';
}

/// Why nobody gets on [line]'s lost ride: "Cancelled", "6m too late", "8m for a
/// ≈11m walk (0.73 km)". Null where nothing breaks.
String? breakWords(JourneyLine line) {
  if (line.lostFrom == null) return null;
  // Where, when that is not the place right above.
  final where = switch (line.breaksElsewhere) {
    final place? => ' at ${shortStationName(place)}',
    null => '',
  };
  final change = line.missed;
  if (change == null) return 'Cancelled$where';
  final minutes = change.spanMinutes;
  if (minutes < 0) return '${formatDuration(-minutes * 60)} too late$where';
  final walk = walkWords(
    change.walkMinutes,
    isGuess: change.walkIsGuess,
    metres: change.walk?.distance,
    isClose: true,
  );
  return '${formatDuration(minutes * 60)} for a $walk$where';
}

/// What stands under a place about the stretch from it.
class StretchWords {
  const StretchWords({this.note, this.time, this.walk, this.isTight = false});

  /// "Return the bike".
  final String? note;

  /// How long there is, or why that isn't enough: "3m to change".
  final String? time;

  /// "1m walk".
  final String? walk;
  final bool isTight;

  /// A walk is all there is: no change to judge, and nothing to do first.
  bool get isOnlyWalk => walk != null && time == null && note == null;

  String get whole => [?note, ?time, ?walk].join(', ');
}

/// What the stretch from place [step] of [line] is; null where that is no news,
/// or folded away.
StretchWords? stretchWordsOf(JourneyLine line, int step) {
  final stretch = line.stretchOf(step);
  final here = line.steps[step];
  if (stretch == null || !here.isPlace) return null;
  if (here.staysSeated) return const StretchWords(time: 'Stay seated');
  final isBreak = line.isBreak(step);
  // Nobody walks to a train that doesn't run.
  if (isBreak && line.missed == null) return null;
  final next = line.rideAfter(step);
  final leaves = next != null && line.steps[next].isService;
  final isChange =
      leaves &&
      switch (here.kind) {
        LineStepKind.change => !(here.arriving?.isStreet ?? true),
        // From the start there is nothing to change from.
        LineStepKind.goOn => here.arriving != null,
        _ => false,
      };
  final waits =
      leaves && here.isOffWheels && stretch.there > stretch.onFoot && !isBreak;
  final span = formatDuration(math.max(0, stretch.there) * 60);
  final time = isBreak
      ? breakWords(line)
      : isChange
      ? '$span to change'
      : waits
      ? '$span until it leaves'
      : null;
  // Too short a time has named the walk itself.
  final saysWalk = stretch.onFoot > 0 && !(isBreak && stretch.there >= 0);
  final walk = saysWalk
      ? walkWords(
          stretch.onFoot,
          isGuess: stretch.isGuess,
          metres: here.walk?.distance,
          isClose: stretch.isTight,
        )
      : null;
  final note = isBreak ? null : here.note;
  if (note == null && time == null && walk == null) return null;
  // The trip starts at that very station.
  final toWhere =
      walk != null &&
          leaves &&
          here.kind == LineStepKind.setOff &&
          !line.leadsElsewhere(step)
      ? switch (line.steps[next].ride!.transitMode) {
          final mode? when mode.isTrain => ' to the platform',
          _ => ' to the stop',
        }
      : '';
  return StretchWords(
    note: note,
    time: time,
    walk: walk == null ? null : '$walk$toWhere',
    isTight: stretch.isTight,
  );
}

/// Which plan a step of [line]'s way on is one of, read out: "with Plan B".
String? wayOnWords(JourneyLine line) => switch (line.wayOn?.plan?.letter) {
  final letter? => 'with Plan $letter',
  null => null,
};

/// What a ride is called: its line's name, or its mode's where it has none.
String rideLabel(Leg ride) {
  final name = ride.displayName?.trim() ?? '';
  return name.isEmpty ? getTransitModeName(ride.mode) : name;
}

/// Which platform a walk leaves from and which it leads to; null where the feed
/// knows neither.
String? platformWords(Leg walk) {
  String? clean(String? track) {
    final trimmed = track?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  // "to", not an arrow: as the notices word it, and in every font.
  return switch ((clean(walk.fromTrack), clean(walk.toTrack))) {
    (final from?, final to?) when from == to => 'Stays on Track $to',
    (final from?, final to?) => 'Track $from to Track $to',
    (null, final to?) => 'To Track $to',
    (final from?, null) => 'From Track $from',
    (null, null) => null,
  };
}

/// [text] as it is read out: "≈5m" is about 5 min, not 5 metres.
String spokenWords(String text) => text
    .replaceAll('≈', 'about ')
    .replaceAll(_kHardSpace, ' ')
    .replaceAllMapped(RegExp(r'(\d+)h\b'), (m) => '${m[1]} h')
    .replaceAllMapped(RegExp(r'(\d+)m\b'), (m) => '${m[1]} min');
