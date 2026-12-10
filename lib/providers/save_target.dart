import 'package:flutter/foundation.dart';

import '../models/itinerary.dart';
import '../models/saved_trip.dart';

/// Which saved trip new saves go to, as a plan of it, on one results screen
/// and the screens opened from it. Null: the next save decides (a trip of
/// its own, or the trip the rider picks when it looks like one already
/// saved).
///
/// A results screen opened from a saved trip (a backup from one of its
/// changes, say) starts with that trip. Otherwise the first save sets it,
/// so the second save from the same results becomes Plan B of the first.
class SaveTarget extends ValueNotifier<String?> {
  SaveTarget([super.group]) : backupFor = null, extending = null;

  /// Results looking for a backup for [journey], which isn't saved yet: the
  /// first save keeps [journey] as Plan A and the backup as Plan B.
  SaveTarget.backupFor(SavedTrip journey)
    : backupFor = journey,
      extending = null,
      super(null);

  /// Results looking for a further destination or an earlier start for
  /// [journey], a saved plan or a journey not saved yet: a save joins on to
  /// it, rather than becoming another plan.
  SaveTarget.extending(SavedTrip journey)
    : extending = journey,
      backupFor = null,
      super(null);

  /// The unsaved journey a backup is being found for, if any.
  final SavedTrip? backupFor;

  /// The journey a save is joined on to, if any.
  final SavedTrip? extending;

  /// Takes the trip whose plans [results] show, when they show plans of
  /// exactly one trip and nothing is chosen yet: a rider looking at Plan A
  /// among the results is adding to that trip.
  void adoptFromResults(Iterable<Itinerary> results, List<SavedTrip> saved) {
    if (value != null || saved.isEmpty) return;
    final groupById = {for (final trip in saved) trip.id: trip.group};
    final shown = <String>{};
    for (final itinerary in results) {
      final id = savedIdOf(itinerary);
      final group = id == null ? null : groupById[id];
      if (group != null) shown.add(group);
    }
    if (shown.length == 1) value = shown.single;
  }

  /// The id [itinerary] would be saved under, or null when it can't be.
  static String? savedIdOf(Itinerary itinerary) {
    try {
      return SavedTrip.fromItinerary(itinerary: itinerary).id;
    } on ArgumentError {
      return null;
    }
  }
}
