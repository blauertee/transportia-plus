import 'package:flutter/foundation.dart';

import '../services/transitous_geocode_service.dart';
import 'my_location.dart';
import 'routing_options.dart';
import 'time_selection.dart';

/// What a search for journeys is made of: the one value screens hand each
/// other for it.
@immutable
class RoutingParams {
  const RoutingParams({
    required this.from,
    required this.to,
    required this.time,
    this.options,
  });

  /// Either end may be My Location, which is looked up only once the search
  /// is made. Null is for the rider to fill in on the routing screen; a
  /// search needs both.
  final TransitousLocationSuggestion? from;
  final TransitousLocationSuggestion? to;
  final TimeSelection time;

  /// The time zone [time] counts in: that of the place it is about, which is
  /// the start to leave at and the destination to arrive by.
  String? get timeTz => time.isArriveBy ? to?.tz : from?.tz;

  /// Null where nobody chose any: the stored defaults for a search, and
  /// whatever the routing screen holds there.
  final RoutingOptions? options;

  /// This search with [place], one of its ends, known to be in the time zone
  /// [tz]. The digits picked for it stay, by the clock there from now on.
  RoutingParams withZone(TransitousLocationSuggestion place, String tz) {
    TransitousLocationSuggestion? zoned(TransitousLocationSuggestion? end) =>
        identical(end, place) ? place.inZone(tz) : end;
    RoutingParams at(TimeSelection time) => RoutingParams(
      from: zoned(from),
      to: zoned(to),
      time: time,
      options: options,
    );
    return at(time.movedTo(from: timeTz, to: at(time).timeTz));
  }

  /// The names to save a journey found by this search under. Null for My
  /// Location: a trip saved from it is reopened from somewhere else, where
  /// it would name the wrong place.
  String? get fromName => _nameOf(from);
  String? get toName => _nameOf(to);

  static String? _nameOf(TransitousLocationSuggestion? place) =>
      place.isMyLocation ? null : place?.name;
}
