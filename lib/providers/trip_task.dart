import 'package:flutter/foundation.dart';

import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../navigation/routes.dart';

/// What the rider is doing with trips on a results screen and the screens
/// opened from it, and so what a save from any of them means.
///
/// A new way through the app that ends in a save is a new one of these, not
/// another flag on the screens it passes.
sealed class TripTask extends Task<SavedTrip> {
  TripTask([String? group]) : savesInto = ValueNotifier(group);

  /// Which saved trip new saves become a plan of. Null: the next save
  /// decides (a trip of its own, or the trip the rider picks when it looks
  /// like one already saved).
  ///
  /// The first save sets it, so the second save from the same results
  /// becomes Plan B of the first.
  final ValueNotifier<String?> savesInto;

  /// Takes the trip whose plans [results] show, when they show plans of
  /// exactly one trip and nothing is chosen yet: a rider looking at Plan A
  /// among the results is adding to that trip.
  void adoptFromResults(Iterable<Itinerary> results, List<SavedTrip> saved) {
    if (savesInto.value != null || saved.isEmpty) return;
    final groupById = {for (final trip in saved) trip.id: trip.group};
    final shown = <String>{};
    for (final itinerary in results) {
      final id = SavedTrip.idOf(itinerary);
      final group = id == null ? null : groupById[id];
      if (group != null) shown.add(group);
    }
    if (shown.length == 1) savesInto.value = shown.single;
  }
}

/// Planning a trip from a search: the usual.
class PlanTrip extends TripTask {}

/// Finding another plan for a trip: a backup from one of its changes, say.
class AddPlan extends TripTask {
  /// For the saved trip [group].
  AddPlan.to(String super.group) : backupFor = null;

  /// For [journey], which isn't saved yet: the first save keeps it as Plan A
  /// and the backup as Plan B.
  AddPlan.asBackupFor(SavedTrip journey) : backupFor = journey;

  /// The unsaved journey a backup is being found for, if any.
  final SavedTrip? backupFor;
}

/// Looking for a further destination or an earlier start for [journey], a
/// saved plan or a journey not saved yet: a save joins on to it, rather
/// than becoming another plan.
class ExtendTrip extends TripTask {
  ExtendTrip(this.journey);

  final SavedTrip journey;
}
