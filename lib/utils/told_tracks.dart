import '../models/transit_mode_group.dart';
import '../models/transitous/enums.dart';

/// Whose tracks an itinerary tells, with a dash where one isn't known.
///
/// A train from a regional one up always has a track, so one nobody knows yet
/// is worth telling. Below that it depends on the place: some trams and buses
/// have numbered stops, and most have none. There a type of transport has its
/// tracks told as soon as one of it on this itinerary has one, and none
/// otherwise. Each type is judged by itself: the track of an S-Bahn says
/// nothing about a bus.
class ToldTracks {
  /// From every departure and arrival on the itinerary.
  ToldTracks(Iterable<({TransitMode? mode, String? track})> calls)
    : _types = {
        for (final (:mode, :track) in calls)
          if (mode != null && track != null) TransitModeGroup.canonical(mode),
      };

  final Set<TransitMode> _types;

  bool has(TransitMode? mode) =>
      mode != null &&
      (mode.isRegionalOrLongerRail ||
          _types.contains(TransitModeGroup.canonical(mode)));
}
