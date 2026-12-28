import 'package:flutter/foundation.dart';

import '../models/itinerary.dart';
import '../models/routing_options.dart';
import 'time_utils.dart';

/// How long each street leg may be in the wider search.
///
/// Wide enough to get past MOTIS finding no stop near a point that has
/// several within a few minutes (motis-project/osr#157), and to offer a
/// longer walk that saves hours; narrow enough to stay inside what
/// Transitous allows, an hour.
const Duration kWiderStreetLegLimit = Duration(hours: 1);

/// Below this much past the limit a street stretch counts as within it: the
/// planner measures its limit in whole minutes, the legs it returns in
/// seconds.
const Duration _kOverrunTolerance = Duration(minutes: 1);

const int _kMinutesPerHour = 60;

/// Which end of a journey a street stretch is at.
enum StreetEnd { start, destination }

/// The rider's budget for the street stretch at each end of a journey.
@immutable
class StreetLegLimits {
  const StreetLegLimits({required this.first, required this.last});

  factory StreetLegLimits.of(RoutingOptions options) => StreetLegLimits(
    first: options.maxFirstMileTime,
    last: options.maxLastMileTimeInUse,
  );

  final Duration first;
  final Duration last;

  Duration at(StreetEnd end) => end == StreetEnd.start ? first : last;

  /// Whether the wider search can find anything these limits cannot.
  bool get canWiden =>
      first < kWiderStreetLegLimit || last < kWiderStreetLegLimit;
}

/// A street stretch at one end of a journey that runs past the rider's
/// limit.
@immutable
class StreetOverrun {
  const StreetOverrun({
    required this.end,
    required this.mode,
    required this.length,
    required this.limit,
  });

  final StreetEnd end;

  /// The wire mode the stretch is travelled by: its first leg that is not a
  /// walk, since walking to a bike or a car is part of riding it.
  final String mode;
  final Duration length;
  final Duration limit;

  int get lengthMinutes => length.inMinutes;
  int get overMinutes => length.inMinutes - limit.inMinutes;

  @override
  bool operator ==(Object other) =>
      other is StreetOverrun &&
      other.end == end &&
      other.mode == mode &&
      other.length == length &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(end, mode, length, limit);

  @override
  String toString() =>
      'StreetOverrun($end, $mode, ${length.inSeconds}s > '
      '${limit.inSeconds}s)';
}

/// The ends of [itinerary] whose street stretch runs past [limits], start
/// first. Empty for a journey with no transit, which has no station to reach.
List<StreetOverrun> overrunsOf(Itinerary itinerary, StreetLegLimits limits) {
  StreetOverrun? check(StreetEnd end, List<Leg> stretch) {
    if (stretch.isEmpty) return null;
    final length = Duration(
      seconds: stretch.fold(0, (total, leg) => total + leg.duration),
    );
    final limit = limits.at(end);
    if (length - limit < _kOverrunTolerance) return null;
    final ridden = stretch.where((leg) => leg.mode != 'WALK').firstOrNull;
    return StreetOverrun(
      end: end,
      mode: ridden?.mode ?? 'WALK',
      length: length,
      limit: limit,
    );
  }

  return [
    ?check(StreetEnd.start, itinerary.firstMileLegs),
    ?check(StreetEnd.destination, itinerary.lastMileLegs),
  ];
}

/// For each end, the longest overrun among [routes], start first.
List<StreetOverrun> longestOverruns(
  Iterable<Itinerary> routes,
  StreetLegLimits limits,
) {
  final longest = <StreetEnd, StreetOverrun>{};
  for (final route in routes) {
    for (final overrun in overrunsOf(route, limits)) {
      final kept = longest[overrun.end];
      if (kept == null || overrun.length > kept.length) {
        longest[overrun.end] = overrun;
      }
    }
  }
  return [for (final end in StreetEnd.values) ?longest[end]];
}

/// The route within the limits that [route] beats: the earliest to arrive
/// of those leaving no earlier than it, or null when none leaves that late.
Itinerary? beatenBy(Itinerary route, Iterable<Itinerary> withinLimits) {
  Itinerary? beaten;
  for (final other in withinLimits) {
    if (other.startTime.isBefore(route.startTime)) continue;
    if (beaten == null || other.endTime.isBefore(beaten.endTime)) {
      beaten = other;
    }
  }
  return beaten;
}

/// The routes from the wider search worth offering: past the rider's limits,
/// and arriving before every route within them that leaves no earlier.
///
/// Leaving earlier and arriving later than one of the rider's own routes is
/// no gain, whatever the walk. A route leaving after the last one within the
/// limits is left out: the next page of those could still beat it.
List<Itinerary> fasterBeyondLimits({
  required Iterable<Itinerary> wider,
  required List<Itinerary> withinLimits,
  required StreetLegLimits limits,
}) => [
  for (final route in wider)
    if (overrunsOf(route, limits).isNotEmpty)
      if (beatenBy(route, withinLimits) case final beaten?
          when route.endTime.isBefore(beaten.endTime))
        route,
];

/// [routes] with [extra] each placed before the first route that leaves
/// after it. Journeys with no transit stay where they are, at the top: the
/// planner lists them apart from the rest.
List<Itinerary> mergeByDeparture(
  List<Itinerary> routes,
  List<Itinerary> extra,
) {
  final merged = [...routes];
  for (final route in extra) {
    final at = merged.indexWhere(
      (other) => !other.isDirect && other.startTime.isAfter(route.startTime),
    );
    merged.insert(at < 0 ? merged.length : at, route);
  }
  return merged;
}

/// How a street stretch reads in a sentence.
typedef _Phrase = ({String noun, String verb, String gerund, String by});

_Phrase _phrase(String mode) => switch (mode) {
  'BIKE' => (
    noun: 'bike ride',
    verb: 'cycle',
    gerund: 'cycling',
    by: 'by bike',
  ),
  'CAR' || 'CAR_PARKING' || 'CAR_DROPOFF' => (
    noun: 'drive',
    verb: 'drive',
    gerund: 'driving',
    by: 'by car',
  ),
  'RENTAL' => (
    noun: 'ride',
    verb: 'ride',
    gerund: 'riding',
    by: 'on a shared vehicle',
  ),
  'ODM' => (noun: 'ride', verb: 'ride', gerund: 'riding', by: 'on demand'),
  _ => (noun: 'walk', verb: 'walk', gerund: 'walking', by: 'on foot'),
};

String _capitalised(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String _towards(StreetEnd end) =>
    end == StreetEnd.start ? 'to the station' : 'from the station';

/// What [overruns] are called together: one noun when they share it, plural
/// for two of the same, and a generic phrase for a mix.
String _nouns(List<StreetOverrun> overruns, {required bool article}) {
  final nouns = {for (final o in overruns) _phrase(o.mode).noun};
  if (nouns.length > 1) return 'longer trips to and from the station';
  if (overruns.length > 1) return 'longer ${nouns.single}s';
  return '${article ? 'a ' : ''}longer ${nouns.single}';
}

/// A gap between two arrivals, the way the app prints a short one.
String formatGap(Duration gap) {
  final minutes = gap.inMinutes;
  if (minutes < _kMinutesPerHour) return '$minutes min';
  final hours = minutes ~/ _kMinutesPerHour;
  final rest = minutes % _kMinutesPerHour;
  return rest == 0 ? '${hours}h' : '${hours}h ${rest}m';
}

/// The warning over routes found only by the wider search, when the rider's
/// limits found none: which ends ran over, and by how much.
({String title, String body}) overLimitNoticeText(
  List<StreetOverrun> overruns, {
  required int routeCount,
}) {
  final title = _nouns(overruns, article: false);
  final these = routeCount == 1 ? 'this route' : 'these routes';
  final body = [
    for (final o in overruns)
      'No stop is within ${o.limit.inMinutes} min ${_phrase(o.mode).by} of '
          '${o.end == StreetEnd.start ? 'your start' : 'your destination'}, '
          'so $these ${_phrase(o.mode).verb}${routeCount == 1 ? 's' : ''} '
          'up to ${o.lengthMinutes} min ${_towards(o.end)}.',
  ].join('\n');
  return (title: '${_capitalised(title)} than you set', body: body);
}

/// The offer of [fast], a route past the limits, over [beaten], the route
/// within them it arrives before.
({String title, String body}) fasterRoutesNoticeText({
  required Itinerary fast,
  required Itinerary beaten,
  required StreetLegLimits limits,
}) {
  final overruns = overrunsOf(fast, limits);
  final gap = beaten.endTime.difference(fast.endTime);
  final title =
      'Arrive ${formatGap(gap)} sooner with '
      '${_nouns(overruns, article: true)}';
  final how = [
    for (final o in overruns)
      '${_phrase(o.mode).gerund} ${o.lengthMinutes} min ${_towards(o.end)}, '
          '${o.overMinutes} over your limit',
  ].join(', and ');
  final sooner = formatTime(fast.endTime, tz: fast.endTz);
  final later = formatTime(beaten.endTime, tz: beaten.endTz);
  final body =
      '${_capitalised(how)}, gets you there at $sooner instead of $later.';
  return (title: title, body: body);
}

/// The tag over a route past the limits, one per end that ran over.
String overrunTagText(StreetOverrun overrun) =>
    '${overrun.lengthMinutes} min ${_phrase(overrun.mode).noun} at the '
    '${overrun.end == StreetEnd.start ? 'start' : 'end'} · '
    '${overrun.overMinutes} over your limit';
