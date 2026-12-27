import 'package:flutter/foundation.dart';

import '../models/itinerary.dart';
import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../navigation/routes.dart';
import '../utils/trip_match.dart' show TripEnd;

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
  ///
  /// Whole plans only: a journey saved as a part of a plan runs along some
  /// of it, and so do the results beside it. Saved into the trip as they
  /// are, they would be plans that lack the rest of the way; left open, the
  /// save joins them on to it.
  void adoptFromResults(Iterable<Itinerary> results, List<SavedTrip> saved) {
    if (savesInto.value != null || saved.isEmpty) return;
    final shown = <String>{};
    for (final itinerary in results) {
      final id = SavedTrip.idOf(itinerary);
      final journey = SavedJourney.find(saved, id, itinerary);
      if (journey != null && journey.isWhole) shown.add(journey.plan.group);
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

/// Taking [journey] further: on from where it ends ([TripEnd.destination]),
/// or from somewhere before it starts. [journey] is a saved plan or a
/// journey not saved yet.
///
/// The rider said so by asking, so a save joins on to it without asking
/// again, and the task finishes with the plan as it now is. Which plans
/// take the journey was settled when they asked: [everyPlan], or [journey]
/// alone.
class ExtendTrip extends TripTask {
  ExtendTrip(this.journey, this.end, {this.everyPlan = false});

  final SavedTrip journey;
  final TripEnd end;

  /// Every plan of [journey]'s trip takes the journey, each by its own way
  /// where it can't make the connection picked.
  final bool everyPlan;
}
