import 'package:flutter/foundation.dart';

import '../api/query.dart';
import '../services/transitous_geocode_service.dart';
import 'transitous/place.dart';

/// One end of a search as the planner takes it: a stop by its id, or a
/// point on the street.
///
/// The difference is what the journey starts with. Given a stop, the
/// planner boards there, or walks to a better stop nearby; given a point,
/// every journey opens with a walk from it, a few metres long when the
/// point is a station's own coordinate.
@immutable
sealed class PlannerPlace {
  const PlannerPlace(this.lat, this.lon);

  /// The stop [stopId], at [lat]/[lon]: where it is drawn and measured
  /// from, never what is asked.
  const factory PlannerPlace.stop(String stopId, double lat, double lon) =
      PlannerStop;

  /// A point on the street.
  const factory PlannerPlace.at(double lat, double lon) = PlannerPoint;

  /// The stop where [stopId] is a stop's id, else the point.
  factory PlannerPlace.of(String? stopId, double lat, double lon) =>
      stopId == null || stopId.isEmpty
      ? PlannerPlace.at(lat, lon)
      : PlannerPlace.stop(stopId, lat, lon);

  /// [place] by its stop, where the planner named one.
  factory PlannerPlace.ofTransit(TransitPlace place) =>
      PlannerPlace.of(place.stopId, place.lat, place.lon);

  /// A picked place: by its stop where it is one. Not for My Location,
  /// which has no position of its own until it is looked up.
  factory PlannerPlace.ofSuggestion(TransitousLocationSuggestion place) =>
      PlannerPlace.of(place.stopId, place.lat, place.lon);

  final double lat;
  final double lon;

  /// What `fromPlace` / `toPlace` take for it.
  String get query;
}

final class PlannerStop extends PlannerPlace {
  const PlannerStop(this.stopId, super.lat, super.lon);

  final String stopId;

  @override
  String get query => stopId;

  @override
  bool operator ==(Object other) =>
      other is PlannerStop &&
      other.stopId == stopId &&
      other.lat == lat &&
      other.lon == lon;

  @override
  int get hashCode => Object.hash(stopId, lat, lon);

  @override
  String toString() => 'PlannerStop($stopId)';
}

final class PlannerPoint extends PlannerPlace {
  const PlannerPoint(super.lat, super.lon);

  @override
  String get query => Q.latLonComma(lat, lon);

  @override
  bool operator ==(Object other) =>
      other is PlannerPoint && other.lat == lat && other.lon == lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => 'PlannerPoint($lat, $lon)';
}
