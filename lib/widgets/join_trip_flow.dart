import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../providers/save_target.dart';
import '../screens/itinerary_list_screen.dart';
import '../services/saved_trips_service.dart';
import '../services/trip_stitch_service.dart';
import '../utils/app_log.dart';
import '../utils/trip_match.dart';
import 'extend_trip_dialog.dart';
import 'validation_toast.dart';

const String _kLog = 'JoinTrip';

/// What [joinOnSave] did with a save.
enum JoinOutcome {
  /// It joined a saved trip, or the rider cancelled: nothing more to do.
  done,

  /// The rider wants it as a trip of its own, asking nothing more.
  newTrip,

  /// It goes together with no saved trip: save it the usual way.
  notJoined,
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
/// [target] says which journey the rider asked to add to, if they did.
/// [onJoined] is given the saved plan it is now part of, for a screen
/// showing [candidate] alone to show the whole of it instead; not called
/// when every plan took it, which opens them side by side.
Future<JoinOutcome> joinOnSave(
  BuildContext context,
  SavedTrip candidate, {
  SaveTarget? target,
  DateTime? now,
  ValueChanged<SavedTrip>? onJoined,
}) async {
  final saved = SavedTripsService.savedTripsListenable.value;
  final groups = TripGroup.fromTrips(saved);
  final asked = target?.extending;
  TripStitches? match;
  if (asked != null) {
    final stored = saved.where((t) => t.covers(asked.id)).firstOrNull;
    if (stored == null) {
      return _joinUnsaved(context, candidate, asked, onJoined);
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
  if (match == null) return JoinOutcome.notJoined;
  if (!context.mounted) return JoinOutcome.done;

  final extending = match.extending;
  if (extending.isEmpty) {
    final branch =
        match.stitches.where((s) => s.plan.id == asked?.id).firstOrNull ??
        match.stitches.first;
    // Off or in at a change: it may go somewhere else entirely, so ask.
    final choice = await showBranchTripDialog(
      context,
      candidate: candidate,
      group: match.group,
      stitch: branch,
    );
    AppLog.info(_kLog, 'At a change: ${choice?.name ?? 'not saved'}');
    if (!context.mounted) return JoinOutcome.done;
    return switch (choice) {
      null => JoinOutcome.done,
      BranchTripChoice.newTrip => JoinOutcome.newTrip,
      BranchTripChoice.addAsPlan => _branch(
        context,
        candidate,
        match.group,
        branch,
        onJoined,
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
    return _extendOne(
      context,
      candidate,
      match.group,
      fitting.single,
      onJoined,
    );
  }
  final choice = await showExtendTripDialog(
    context,
    candidate: candidate,
    group: match.group,
    extending: fitting,
    first: asked?.id,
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
  if (!context.mounted) return JoinOutcome.done;
  return switch (choice) {
    null => JoinOutcome.done,
    ExtendAsNewTrip() => JoinOutcome.newTrip,
    ExtendOnePlan(:final stitch) => _extendOne(
      context,
      candidate,
      match.group,
      stitch,
      onJoined,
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
  ValueChanged<SavedTrip>? onJoined,
) async {
  final joined = await TripStitchService.join(candidate, stitch);
  if (joined == null) return JoinOutcome.notJoined;
  final before = _plansOf(group.id);
  await SavedTripsService.replacePlans({stitch.plan.id: joined});
  final stored = _stored(joined);
  AppLog.info(_kLog, 'Joined on to a plan (${stitch.fit.name})');
  if (!context.mounted) return JoinOutcome.done;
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
  if (stored != null) onJoined?.call(stored);
  return JoinOutcome.done;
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
  ValueChanged<SavedTrip>? onJoined,
) async {
  final joined = await TripStitchService.join(candidate, stitch);
  if (joined == null) return JoinOutcome.notJoined;
  final before = _plansOf(group.id);
  await SavedTripsService.saveTrip(joined, into: group.id);
  final stored = _stored(joined);
  AppLog.info(_kLog, 'Joined at a change as another plan');
  if (!context.mounted) return JoinOutcome.done;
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
  if (stored != null) onJoined?.call(stored);
  return JoinOutcome.done;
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
    return JoinOutcome.done;
  }
  final before = _plansOf(group.id);
  await SavedTripsService.replacePlans(replacements);
  if (!context.mounted) return JoinOutcome.done;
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
  return JoinOutcome.done;
}

/// The plans of the trip [group] in the Mesh, as they now are.
void _showSideBySide(BuildContext context, String group) {
  final plans = TripGroup.fromTrips(
    SavedTripsService.savedTripsListenable.value,
  ).where((g) => g.id == group).firstOrNull;
  if (plans == null) return;
  unawaited(context.openScreen(ItineraryListScreen.plansOf(plans)));
}

/// [candidate] joined on to [journey], which is not saved yet: the two are
/// saved as one trip.
Future<JoinOutcome> _joinUnsaved(
  BuildContext context,
  SavedTrip candidate,
  SavedTrip journey,
  ValueChanged<SavedTrip>? onJoined,
) async {
  final stitch = stitchWith(candidate, journey, allowReturn: true);
  if (stitch == null || !stitch.extendsPlan) return JoinOutcome.notJoined;
  final joined = await TripStitchService.join(candidate, stitch);
  if (joined == null) return JoinOutcome.notJoined;
  await SavedTripsService.saveTrip(joined);
  final stored = SavedTripsService.savedTripsListenable.value
      .where((t) => t.id == joined.id)
      .firstOrNull;
  AppLog.info(_kLog, 'Saved with the journey it joins on to');
  if (!context.mounted || stored == null) return JoinOutcome.done;
  showConfirmationToast(
    context,
    'Trip saved: it now ${_extendedTo(candidate, stitch.end)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: saving a joined trip');
      unawaited(SavedTripsService.removeGroup(stored.group));
    },
  );
  onJoined?.call(stored);
  return JoinOutcome.done;
}
