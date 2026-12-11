import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../providers/trip_task.dart';
import '../screens/itinerary_list_screen.dart';
import '../services/saved_trips_service.dart';
import '../services/trip_stitch_service.dart';
import '../utils/app_log.dart';
import '../utils/trip_match.dart';
import 'extend_trip_dialog.dart';
import 'validation_toast.dart';

const String _kLog = 'JoinTrip';

/// What [joinOnSave] did with a save.
sealed class JoinOutcome {
  const JoinOutcome();
}

/// It joined a saved trip, or the rider cancelled: nothing more to do.
class JoinDone extends JoinOutcome {
  const JoinDone([this.plan]);

  /// The saved plan it is now part of, for a screen showing the journey
  /// alone to show the whole of it instead. Null when nothing was saved,
  /// and when every plan took it, which opens them side by side.
  final SavedTrip? plan;
}

/// The rider wants it as a trip of its own, asking nothing more.
class JoinAsNewTrip extends JoinOutcome {
  const JoinAsNewTrip();
}

/// It goes together with no saved trip: save it the usual way.
class NotJoined extends JoinOutcome {
  const NotJoined();
}

/// Saves [candidate] joined on to the saved trip it goes together with
/// (#95), and says so with a way back:
///
/// * on from where a trip ends, or to where it starts, with a trip of one
///   plan: the rider picks that trip, or a trip of its own;
/// * the same with a trip of several plans: the rider picks every plan,
///   one of those it fits, or a trip of its own, and with every plan sees
///   them side by side;
/// * off or in at a change of a plan while that plan is under way: it
///   collides with that plan's other legs only, and once the rider says
///   so, the plan up to there with it becomes another plan of the trip;
/// * fitting no trip, it is not joined.
///
/// [task] says which journey the rider asked to add to, if they did.
Future<JoinOutcome> joinOnSave(
  BuildContext context,
  SavedTrip candidate, {
  TripTask? task,
  DateTime? now,
}) async {
  final saved = SavedTripsService.savedTripsListenable.value;
  final groups = TripGroup.fromTrips(saved);
  final asked = task is ExtendTrip ? task.journey : null;
  TripStitches? match;
  if (asked != null) {
    final stored = saved.where((t) => t.covers(asked.id)).firstOrNull;
    if (stored == null) {
      return _joinUnsaved(context, candidate, asked);
    }
    final group = groups.firstWhere((g) => g.id == stored.group);
    final stitches = stitchesInto(candidate, group, allowReturn: true);
    if (stitches.isNotEmpty) match = TripStitches(group, stitches);
  }
  match ??= stitchableTrips(
    candidate,
    groups,
    now: now ?? DateTime.now(),
  ).firstOrNull;
  if (match == null) return const NotJoined();
  if (!context.mounted) return const JoinDone();

  final extending = match.extending;
  if (extending.isEmpty) {
    final branch =
        match.stitches.where((s) => s.plan.id == asked?.id).firstOrNull ??
        match.stitches.first;
    // Off or in at a change: it may go somewhere else entirely, so ask.
    final choice = await context.open(
      BranchTripDialog(
        candidate: candidate,
        group: match.group,
        stitch: branch,
      ),
    );
    AppLog.info(_kLog, 'At a change: ${choice?.name ?? 'not saved'}');
    if (!context.mounted) return const JoinDone();
    return switch (choice) {
      null => const JoinDone(),
      BranchTripChoice.newTrip => const JoinAsNewTrip(),
      BranchTripChoice.addAsPlan => _branch(
        context,
        candidate,
        match.group,
        branch,
      ),
    };
  }
  // Every plan joined the same way: on from where they end, or to where
  // they start.
  final end = extending.first.end;
  final fitting = [
    for (final stitch in extending)
      if (stitch.end == end) stitch,
  ];
  if (!match.group.hasPlans && asked != null) {
    // The rider asked to take this trip further from its own screen.
    return _extendOne(context, candidate, match.group, fitting.single);
  }
  final choice = await context.open(
    ExtendTripDialog(
      candidate: candidate,
      group: match.group,
      extending: fitting,
      first: asked?.id,
    ),
  );
  AppLog.info(
    _kLog,
    'Joins ${fitting.length} of ${match.group.plans.length} plans: '
    '${switch (choice) {
      null => 'not saved',
      ExtendAllPlans() => 'every plan',
      ExtendOnePlan() => 'one plan',
      ExtendAsNewTrip() => 'a trip of its own',
    }}',
  );
  if (!context.mounted) return const JoinDone();
  return switch (choice) {
    null => const JoinDone(),
    ExtendAsNewTrip() => const JoinAsNewTrip(),
    ExtendOnePlan(:final stitch) => _extendOne(
      context,
      candidate,
      match.group,
      stitch,
    ),
    ExtendAllPlans() => _extendAll(context, candidate, match.group, end),
  };
}

/// The words for a trip that now goes on to, or starts from, [candidate]'s
/// far end; for several plans with [plural].
String _extendedTo(
  SavedTrip candidate,
  TripEnd end, {
  bool plural = false,
}) => switch (end) {
  TripEnd.destination => '${plural ? 'go' : 'goes'} on to ${candidate.toName}',
  TripEnd.start => '${plural ? 'start' : 'starts'} from ${candidate.fromName}',
};

/// The plans of [group] as they are, to put back.
List<SavedTrip> _plansOf(String group) => [
  for (final t in SavedTripsService.savedTripsListenable.value)
    if (t.group == group) t,
];

Future<JoinOutcome> _extendOne(
  BuildContext context,
  SavedTrip candidate,
  TripGroup group,
  PlanStitch stitch,
) async {
  final joined = await TripStitchService.join(candidate, stitch);
  if (joined == null) return const NotJoined();
  final before = _plansOf(group.id);
  await SavedTripsService.replacePlans({stitch.plan.id: joined});
  final stored = _stored(joined);
  AppLog.info(_kLog, 'Joined on to a plan (${stitch.fit.name})');
  if (!context.mounted) return const JoinDone();
  final letter = stitch.plan.letter;
  final which = letter == null ? 'Your trip' : 'Plan $letter';
  showConfirmationToast(
    context,
    '$which now ${_extendedTo(candidate, stitch.end)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: joining on to a plan');
      unawaited(SavedTripsService.restoreGroup(group.id, before));
    },
  );
  return JoinDone(stored);
}

/// [joined] as it was stored, with its letter and group.
SavedTrip? _stored(SavedTrip joined) => SavedTripsService
    .savedTripsListenable
    .value
    .where((t) => t.id == joined.id)
    .firstOrNull;

Future<JoinOutcome> _branch(
  BuildContext context,
  SavedTrip candidate,
  TripGroup group,
  PlanStitch stitch,
) async {
  final joined = await TripStitchService.join(candidate, stitch);
  if (joined == null) return const NotJoined();
  final before = _plansOf(group.id);
  await SavedTripsService.saveTrip(joined, into: group.id);
  final stored = _stored(joined);
  AppLog.info(_kLog, 'Joined at a change as another plan');
  if (!context.mounted) return const JoinDone();
  final place = stitch.fit == PlanFit.branchesOff
      ? stitch.ride?.to.name
      : stitch.ride?.from.name;
  showConfirmationToast(
    context,
    'Added as Plan ${stored?.letter ?? ''}, '
    'with Plan ${stitch.plan.letter ?? 'A'} up to ${place ?? 'the change'}',
    // The rider was asked, so Undo takes it back; it saves nothing else.
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: another plan at a change');
      unawaited(SavedTripsService.restoreGroup(group.id, before));
    },
  );
  return JoinDone(stored);
}

/// Every plan of [group] goes on to where [candidate] goes, or starts from
/// where it starts; then the rider sees them side by side in the Mesh.
Future<JoinOutcome> _extendAll(
  BuildContext context,
  SavedTrip candidate,
  TripGroup group,
  TripEnd end,
) async {
  showConfirmationToast(context, 'Finding the way for every plan…');
  final results = await Future.wait([
    for (final plan in group.plans)
      TripStitchService.extend(plan, candidate, end),
  ]);
  final replacements = {
    for (final (i, plan) in group.plans.indexed)
      if (results[i] case final joined?) plan.id: joined,
  };
  AppLog.info(
    _kLog,
    'Every plan: ${replacements.length} of ${group.plans.length} joined',
  );
  if (replacements.isEmpty) {
    if (context.mounted) {
      showValidationToast(context, 'No plan could be joined on to it.');
    }
    return const JoinDone();
  }
  final before = _plansOf(group.id);
  await SavedTripsService.replacePlans(replacements);
  if (!context.mounted) return const JoinDone();
  final all = replacements.length == group.plans.length;
  final plans = all
      ? 'All ${group.plans.length} plans'
      : '${replacements.length} of ${group.plans.length} plans';
  showConfirmationToast(
    context,
    '$plans now ${_extendedTo(candidate, end, plural: true)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: joining on to every plan');
      unawaited(SavedTripsService.restoreGroup(group.id, before));
    },
  );
  _showSideBySide(context, group.id);
  return const JoinDone();
}

/// The plans of the trip [group] in the Mesh, as they now are.
void _showSideBySide(BuildContext context, String group) {
  final plans = TripGroup.fromTrips(
    SavedTripsService.savedTripsListenable.value,
  ).where((g) => g.id == group).firstOrNull;
  if (plans == null) return;
  unawaited(
    context.start(AddPlan.to(group), ItineraryListScreen.plansOf(plans)),
  );
}

/// [candidate] joined on to [journey], which is not saved yet: the two are
/// saved as one trip.
Future<JoinOutcome> _joinUnsaved(
  BuildContext context,
  SavedTrip candidate,
  SavedTrip journey,
) async {
  final stitch = stitchWith(candidate, journey, allowReturn: true);
  if (stitch == null || !stitch.extendsPlan) return const NotJoined();
  final joined = await TripStitchService.join(candidate, stitch);
  if (joined == null) return const NotJoined();
  await SavedTripsService.saveTrip(joined);
  final stored = SavedTripsService.savedTripsListenable.value
      .where((t) => t.id == joined.id)
      .firstOrNull;
  AppLog.info(_kLog, 'Saved with the journey it joins on to');
  if (!context.mounted || stored == null) return const JoinDone();
  showConfirmationToast(
    context,
    'Trip saved: it now ${_extendedTo(candidate, stitch.end)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: saving a joined trip');
      unawaited(SavedTripsService.removeGroup(stored.group));
    },
  );
  return JoinDone(stored);
}
