import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../providers/trip_task.dart';
import '../services/saved_trips_service.dart';
import '../utils/app_log.dart';
import '../utils/trip_match.dart';
import 'add_to_trip_dialog.dart';
import 'join_trip_flow.dart';
import 'replace_trip.dart';
import 'validation_toast.dart';

const String _kLog = 'SaveTrip';

/// Saves [trip] the way [task] means it, asks where that leaves something
/// open, and says what was done with a way back:
///
/// * joined on to the journey an [ExtendTrip] takes further, asking
///   nothing, and that task then finishes (see [extendOnSave]);
/// * as another plan of the trip the task saves into, if it has one, or, for
///   a backup of a journey not saved yet, with that journey as Plan A. Where
///   it only gets to a change of that trip, or leaves from one, the rider says
///   whether it takes the rest from there (see [joinAtChange]);
/// * joined on to a saved trip it goes together with (see [joinOnSave]);
/// * else as a trip of its own, or, when it looks like one already saved,
///   where the rider says: another plan of that trip, in its place, or a
///   trip of its own.
///
/// Returns the saved plan it was joined on to, for a screen showing [trip]
/// alone to show the whole of it instead; null when it was not joined.
Future<SavedTrip?> saveTrip(
  BuildContext context,
  SavedTrip trip, {
  required TripTask? task,
  DateTime? now,
}) async {
  if (task is ExtendTrip) {
    final joined = await extendOnSave(context, trip, task);
    // Its screen is the one the rider asked from: it shows the trip.
    if (joined != null && context.mounted) task.finish(context, joined);
    return null;
  }
  final groups = TripGroup.fromTrips(
    SavedTripsService.savedTripsListenable.value,
  );
  String? into = task?.savesInto.value;
  // The trip saves went to may have been removed meanwhile.
  if (into != null && !groups.any((g) => g.id == into)) into = null;
  var savedWithBackup = false;
  final backupFor = into == null ? _unsavedBackupFor(task, trip) : null;
  final joinsTrip = backupFor == null
      ? groups.where((g) => g.id == into).firstOrNull
      : TripGroup.fromTrips([backupFor]).single;
  if (joinsTrip != null) {
    final outcome = await joinAtChange(
      context,
      trip,
      joinsTrip,
      unsaved: backupFor,
    );
    if (outcome is JoinDone) {
      if (outcome.plan case final plan?) task?.savesInto.value = plan.group;
      return outcome.plan;
    }
  }
  if (backupFor != null) {
    // A backup for a journey not saved yet: keep that journey too, as
    // Plan A, so the backup has something to be a backup of.
    AppLog.info(_kLog, 'Saving the journey this is a backup for as well');
    await SavedTripsService.saveTrip(backupFor);
    into = SavedTripsService.savedTripsListenable.value
        .firstWhere((t) => t.id == backupFor.id)
        .group;
    savedWithBackup = true;
  }
  if (into == null) {
    if (!context.mounted) return null;
    final outcome = await joinOnSave(context, trip, now: now);
    if (outcome is JoinDone) return outcome.plan;
    if (!context.mounted) return null;
    final choice = switch (outcome) {
      SaveAsPicked(:final choice) => choice,
      JoinAsNewTrip() => const AddAsNewTrip(),
      _ => await _askWhere(context, trip, groups, now: now),
    };
    switch (choice) {
      case null:
        return null;
      case ReplaceTrip(trip: final replaced):
        if (!context.mounted) return null;
        await replaceTrip(
          context,
          replaced,
          trip,
          onUndo: () => task?.savesInto.value = null,
        );
        // Saves after this one go into the trip too, unless it is undone.
        task?.savesInto.value = replaced.id;
        return null;
      case AddAsPlan(:final group):
        into = group;
      case AddAsNewTrip():
        into = null;
    }
  }

  await SavedTripsService.saveTrip(trip, into: into);
  final saved = SavedTripsService.savedTripsListenable.value;
  final stored = saved.where((t) => t.id == trip.id).firstOrNull;
  task?.savesInto.value = stored?.group;
  if (!context.mounted) return null;
  final letter = stored?.letter;
  if (into == null || stored == null || letter == null) {
    showConfirmationToast(context, 'Trip saved');
    return null;
  }
  if (savedWithBackup) {
    showConfirmationToast(
      context,
      'Saved with a backup: Plans A and $letter',
      actionLabel: 'Undo',
      onAction: () {
        AppLog.info(_kLog, 'Undo: save with a backup');
        unawaited(SavedTripsService.removeGroup(stored.group));
      },
    );
    return null;
  }
  final group = TripGroup.fromTrips(
    saved,
  ).firstWhere((g) => g.id == stored.group);
  showConfirmationToast(
    context,
    'Added to your trip to ${group.label ?? group.main.toName} as Plan $letter',
    actionLabel: 'Not this trip',
    onAction: () {
      AppLog.info(_kLog, 'Not this trip: moved to a trip of its own');
      task?.savesInto.value = null;
      unawaited(SavedTripsService.moveTrip(trip.id));
    },
  );
  return null;
}

/// The journey [task] finds a backup for, where that isn't saved yet and
/// [trip] is another one.
SavedTrip? _unsavedBackupFor(TripTask? task, SavedTrip trip) {
  final journey = task is AddPlan ? task.backupFor : null;
  if (journey == null || journey.id == trip.id) return null;
  final saved = SavedJourney.find(
    SavedTripsService.savedTripsListenable.value,
    journey.id,
    journey.itinerary,
  );
  return saved == null ? journey : null;
}

/// Where [trip] goes: a trip of its own unless it looks like one of
/// [groups], and then where the rider says. Null when they cancel.
Future<AddToTripChoice?> _askWhere(
  BuildContext context,
  SavedTrip trip,
  List<TripGroup> groups, {
  required DateTime? now,
}) async {
  final matches = matchingTrips(trip, groups, now: now ?? DateTime.now());
  if (matches.isEmpty) return const AddAsNewTrip();
  final choice = await context.open(
    AddToTripDialog(candidate: trip, matches: matches),
  );
  AppLog.info(
    _kLog,
    'Looks like ${matches.length} saved trip(s): '
    '${switch (choice) {
      null => 'not saved',
      AddAsPlan() => 'added as a plan',
      ReplaceTrip() => 'in the place of the trip',
      AddAsNewTrip() => 'saved as a trip of its own',
    }}',
  );
  return choice;
}
