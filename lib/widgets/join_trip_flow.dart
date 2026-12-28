import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../providers/trip_task.dart';
import '../screens/itinerary_list_screen.dart';
import '../services/saved_trips_service.dart';
import '../services/trip_stitch_service.dart';
import '../utils/app_log.dart';
import '../utils/trip_match.dart';
import 'add_to_trip_dialog.dart';
import 'extend_trip_dialog.dart';
import 'replace_trip.dart';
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

/// The rider wants it as it is, joined to nothing, where [choice] says.
class SaveAsPicked extends JoinOutcome {
  const SaveAsPicked(this.choice);
  final AddToTripChoice choice;
}

/// It goes together with no saved trip, or is another way to where one goes
/// all by itself: save it the usual way.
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
///   so, the plan up to there with it becomes another plan of the trip, or
///   takes the trip's place. Where it is a way to the trip's destination by
///   itself too, the rider picks between it as it is and joined;
/// * fitting no trip, it is not joined.
///
/// A save the rider asked to join on to a trip doesn't come here: see
/// [extendOnSave].
Future<JoinOutcome> joinOnSave(
  BuildContext context,
  SavedTrip candidate, {
  DateTime? now,
}) async {
  final groups = TripGroup.fromTrips(
    SavedTripsService.savedTripsListenable.value,
  );
  final at = now ?? DateTime.now();
  final matches = stitchableTrips(candidate, groups, now: at);
  final match = matches.firstOrNull;
  if (match == null) return const NotJoined();
  if (!context.mounted) return const JoinDone();

  final extending = match.extending;
  final otherWayFor = matchingTrips(
    candidate,
    groups,
    now: at,
    like: isAnotherWay,
  );
  final worksAlone =
      extending.isEmpty && otherWayFor.any((g) => g.id == match.group.id);
  // Another way to where one trip goes is a plan of that trip before it is
  // a stretch of another.
  if (!worksAlone && otherWayFor.isNotEmpty) return const NotJoined();
  if (extending.isEmpty) {
    final branch = match.stitches.first;
    // Off or in at a change: it may go somewhere else entirely, so ask.
    final choice = await context.open(
      BranchTripDialog(
        candidate: candidate,
        group: match.group,
        stitch: branch,
        worksAlone: worksAlone,
        canReplace: replaceableTrip([for (final m in matches) m.group]) != null,
      ),
    );
    AppLog.info(_kLog, 'At a change: ${choice?.name ?? 'not saved'}');
    if (!context.mounted) return const JoinDone();
    return switch (choice) {
      null => const JoinDone(),
      BranchTripChoice.newTrip => const JoinAsNewTrip(),
      BranchTripChoice.asPicked => SaveAsPicked(AddAsPlan(match.group.id)),
      // What the dialog's first row adds.
      BranchTripChoice.replaceTrip
          when worksAlone && branch.fit == PlanFit.joinsIn =>
        SaveAsPicked(ReplaceTrip(match.group)),
      BranchTripChoice.join => _branch(context, candidate, match.group, branch),
      BranchTripChoice.replaceTrip => _branch(
        context,
        candidate,
        match.group,
        branch,
        replacesTrip: true,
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
  final choice = await context.open(
    ExtendTripDialog(
      candidate: candidate,
      group: match.group,
      extending: fitting,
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

/// Saves [candidate] joined on to the journey [task] takes further, as the
/// rider asked when they started it: no more questions. Returns the plan
/// as it now is, for the screen they asked from to show; null when
/// nothing could be joined, having said so.
///
/// The plan takes [candidate] where it makes the connection, and otherwise
/// finds its own way to where [candidate] goes (or from where it starts).
///
/// A journey that is only a part of a plan which goes on past it (or starts
/// before it) becomes a trip of its own with [candidate]: that plan would go
/// on from its own end, not from where the rider asked.
Future<SavedTrip?> extendOnSave(
  BuildContext context,
  SavedTrip candidate,
  ExtendTrip task,
) async {
  final saved = SavedTripsService.savedTripsListenable.value;
  final journey = SavedJourney.find(
    saved,
    task.journey.id,
    task.journey.itinerary,
  );
  final reachesEnd = switch (task.end) {
    TripEnd.destination => journey?.endsPlan ?? false,
    TripEnd.start => journey?.startsPlan ?? false,
  };
  final plan = reachesEnd ? journey?.plan : null;
  if (plan == null) {
    return _extendUnsaved(context, candidate, task.journey, task.end);
  }
  final group = TripGroup.fromTrips(
    saved,
  ).firstWhere((g) => g.id == plan.group);
  if (task.everyPlan && group.hasPlans) {
    final joined = await _extendEvery(context, candidate, group, task.end);
    if (joined.isEmpty) return null;
    return _stored(joined[plan.id] ?? plan);
  }
  return _extendPlan(context, candidate, group, plan, task.end);
}

/// [plan] of [group], and only it, going on to where [candidate] goes (or
/// starting from where it starts).
Future<SavedTrip?> _extendPlan(
  BuildContext context,
  SavedTrip candidate,
  TripGroup group,
  SavedTrip plan,
  TripEnd end,
) async {
  final joined = await TripStitchService.extend(plan, candidate, end);
  if (joined == null) {
    AppLog.info(_kLog, 'Asked to join on to a plan: nothing joins it');
    if (context.mounted) _cannotJoin(context, end);
    return null;
  }
  final before = _plansOf(group.id);
  await SavedTripsService.replacePlans({plan.id: joined});
  AppLog.info(_kLog, 'Joined on to the plan asked for');
  if (!context.mounted) return _stored(joined);
  final which = group.hasPlans ? 'Plan ${plan.letter ?? ''}' : 'Your trip';
  showConfirmationToast(
    context,
    '$which now ${_extendedTo(candidate, end)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: joining on to the plan asked for');
      unawaited(SavedTripsService.restoreGroup(group.id, before));
    },
  );
  return _stored(joined);
}

/// Says no way joins the trip to where the rider picked.
void _cannotJoin(BuildContext context, TripEnd end) => showValidationToast(
  context,
  end == TripEnd.destination
      ? 'No way on from your trip to there.'
      : 'No way from there to your trip.',
);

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
  final (trip: joined, :problem) = await TripStitchService.join(
    candidate,
    stitch,
  );
  if (joined == null) return _notJoined(context, problem);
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

/// Says why the join the rider picked came to nothing, and saves nothing: a
/// trip of its own instead is not what they asked for, and a join without
/// the change walk is no journey to keep. Trying again is offered only where
/// it may help.
JoinOutcome _notJoined(BuildContext context, JoinProblem? problem) {
  AppLog.info(_kLog, 'Join picked, nothing saved: ${problem?.name}');
  if (context.mounted) {
    showValidationToast(context, switch (problem) {
      JoinProblem.unreachable =>
        'Could not check the change between them. Try again.',
      JoinProblem.turnedDown => 'The change between them doesn\'t work.',
      JoinProblem.notStorable || null => 'These two can\'t be joined.',
    });
  }
  return const JoinDone();
}

/// [joined] as it was stored, with its letter and group.
SavedTrip? _stored(SavedTrip joined) => SavedTripsService
    .savedTripsListenable
    .value
    .where((t) => t.id == joined.id)
    .firstOrNull;

/// [candidate] and [stitch]'s plan joined at their change, saved as another
/// plan of [group], or in the place of the trip when it [replacesTrip].
Future<JoinOutcome> _branch(
  BuildContext context,
  SavedTrip candidate,
  TripGroup group,
  PlanStitch stitch, {
  bool replacesTrip = false,
}) async {
  final (trip: joined, :problem) = await TripStitchService.join(
    candidate,
    stitch,
  );
  if (joined == null) return _notJoined(context, problem);
  if (replacesTrip) {
    if (!context.mounted) return const JoinDone();
    return JoinDone(await replaceTrip(context, group, joined));
  }
  final before = _plansOf(group.id);
  await SavedTripsService.saveTrip(joined, into: group.id);
  final stored = _stored(joined);
  AppLog.info(_kLog, 'Joined at a change as another plan');
  if (!context.mounted) return const JoinDone();
  final plan = 'Plan ${stitch.plan.letter ?? 'A'}';
  final stretch = stitch.fit == PlanFit.branchesOff
      ? '$plan up to ${stitch.ride?.to.name ?? 'the change'}'
      : '$plan from ${stitch.ride?.from.name ?? 'the change'} on';
  showConfirmationToast(
    context,
    'Added as Plan ${stored?.letter ?? ''}, with $stretch',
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
  final joined = await _extendEvery(context, candidate, group, end);
  if (joined.isNotEmpty && context.mounted) _showSideBySide(context, group.id);
  return const JoinDone();
}

/// Every plan of [group] going on to where [candidate] goes, or starting
/// from where it starts, each by [candidate] where it makes the connection
/// and its own way where not; says how many did, with a way back. The
/// plans now in their place, by the id each replaced; empty when none
/// could be joined.
Future<Map<String, SavedTrip>> _extendEvery(
  BuildContext context,
  SavedTrip candidate,
  TripGroup group,
  TripEnd end,
) async {
  showConfirmationToast(context, 'Finding the way for every plan…');
  // Found in the Mesh with one plan locked, [candidate] takes that plan
  // further whole; the others join on to what it adds to it.
  final added = [
    for (final plan in group.plans)
      TripStitchService.addedTo(plan, candidate, end),
  ].nonNulls.firstOrNull;
  final results = await Future.wait([
    for (final plan in group.plans)
      TripStitchService.extend(
        plan,
        TripStitchService.takesFurther(plan, candidate, end)
            ? candidate
            : added ?? candidate,
        end,
      ),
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
    return const {};
  }
  final before = _plansOf(group.id);
  await SavedTripsService.replacePlans(replacements);
  if (!context.mounted) return replacements;
  final all = replacements.length == group.plans.length;
  final plans = switch ((all, group.plans.length)) {
    (true, 2) => 'Both plans',
    (true, final count) => 'All $count plans',
    (false, final count) => '${replacements.length} of $count plans',
  };
  showConfirmationToast(
    context,
    '$plans now ${_extendedTo(candidate, end, plural: true)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: joining on to every plan');
      unawaited(SavedTripsService.restoreGroup(group.id, before));
    },
  );
  return replacements;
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
Future<SavedTrip?> _extendUnsaved(
  BuildContext context,
  SavedTrip candidate,
  SavedTrip journey,
  TripEnd end,
) async {
  final joined = await TripStitchService.extend(journey, candidate, end);
  if (joined == null) {
    AppLog.info(_kLog, 'Asked to join on to a journey: nothing joins it');
    if (context.mounted) _cannotJoin(context, end);
    return null;
  }
  await SavedTripsService.saveTrip(joined);
  final stored = _stored(joined);
  AppLog.info(_kLog, 'Saved with the journey it joins on to');
  if (!context.mounted || stored == null) return stored;
  showConfirmationToast(
    context,
    'Trip saved: it now ${_extendedTo(candidate, end)}',
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info(_kLog, 'Undo: saving a joined trip');
      unawaited(SavedTripsService.removeGroup(stored.group));
    },
  );
  return stored;
}
