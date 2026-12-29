import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../services/journey_graph_service.dart';
import '../services/saved_trips_service.dart';
import '../utils/app_log.dart';
import '../utils/plan_names.dart';
import '../utils/plan_parts.dart';
import '../utils/trip_plan_summary.dart';
import '../utils/trip_ways.dart' show cantKeepMessage;
import 'journey/remove_plan_sheet.dart';
import 'plan_letter_tag.dart';
import 'sheet_option.dart';
import 'validation_toast.dart';

/// What can be done to one plan of a trip.
enum PlanActionKind { open, makeMain, keepOnly, remove }

/// The actions on [plan], one plan of [group]: what the ⋯ by a plan in the
/// trip's edit dialog opens, and holding a plan's tab in the detail.
///
/// It answers with the action picked; doing it is the caller's.
class PlanActionsSheet extends StatelessWidget with Sheet<PlanActionKind> {
  const PlanActionsSheet({
    super.key,
    required this.group,
    required this.plan,
    this.isOnScreen = false,
  });

  final TripGroup group;
  final SavedTrip plan;

  /// [plan] is the one the screen behind shows: there is nothing to open.
  final bool isOnScreen;

  @override
  String get routeLabel => 'Plan actions';

  @override
  Widget build(BuildContext context) {
    SheetOption option(IconData icon, String title, PlanActionKind kind) =>
        SheetOption(
          icon: icon,
          title: title,
          onTap: () => answer(context, kind),
        );
    return ActionSheetCard(
      title: 'Plan ${plan.letter}',
      subtitle: [
        ?nameInTrip(group, plan)?.inWords,
        planTimes(plan),
      ].join(' · '),
      leading: PlanLetterTag(letter: plan.letter ?? '', size: 22),
      options: [
        if (!isOnScreen) option(UiIcons.open, 'Open', PlanActionKind.open),
        if (!plan.isMainPlan)
          option(
            UiIcons.makeFirstPlan,
            'Make it Plan A',
            PlanActionKind.makeMain,
          ),
        option(UiIcons.picked, 'Keep only this plan', PlanActionKind.keepOnly),
        SheetOption.destructive(
          icon: UiIcons.remove,
          title: 'Remove',
          onTap: () => answer(context, PlanActionKind.remove),
        ),
      ],
    );
  }
}

/// Does [kind] to [plan] of [group] and offers to undo it. Opening is the
/// caller's, as it alone knows where; [PlanActionKind.open] does nothing
/// here. Completes once the change is stored.
Future<void> changePlan(
  BuildContext context,
  TripGroup group,
  SavedTrip plan,
  PlanActionKind kind,
) => switch (kind) {
  PlanActionKind.open => Future.value(),
  PlanActionKind.makeMain => changeTripWithUndo(
    context,
    group,
    'Plan ${plan.letter} is now Plan A',
    () => SavedTripsService.makeMain(plan.id),
  ),
  PlanActionKind.keepOnly => changeTripWithUndo(
    context,
    group,
    'Kept Plan ${plan.letter} only',
    () => SavedTripsService.keepOnly(plan.id),
  ),
  PlanActionKind.remove => removePlan(context, group, plan),
};

const String _kLog = 'PlanActions';

/// Takes [plan] out of [group] and offers to undo it: the one way there is,
/// whether by a tab, the bookmark or the bin. Where more than one part of it is
/// no other plan's, the rider says which is to go; nothing changes where they
/// go back from that. [what] is what the message calls it, where that is not
/// the plan alone. Completes once the change is stored.
Future<void> removePlan(
  BuildContext context,
  TripGroup group,
  SavedTrip plan, {
  String? what,
}) async {
  final removal = PlanRemoval.of(group.plans, plan);
  final answer = removal.asks
      ? await context.open(RemovePlanSheet(removal))
      : const WholePlanGoes();
  if (answer == null || !context.mounted) return;
  if (answer case PartGoes(:final part)) {
    return _removePart(context, group, plan, part);
  }
  await changeTripWithUndo(
    context,
    // A live check may have been stored while the rider was asked.
    _asStored(group) ?? group,
    '${what ?? 'Plan ${plan.letter}'} removed',
    () => SavedTripsService.removeTrip(plan.id),
  );
}

/// Takes only [part] out of [plan], which goes there as another plan does from
/// now on.
///
/// What is left is a way of the trip nobody saved, and is kept as one is that
/// the rider saves: planned whole, or without a connection as it is.
Future<void> _removePart(
  BuildContext context,
  TripGroup group,
  SavedTrip plan,
  OwnPart part,
) async {
  final name = nameOfRides(part.way.rides).inWords;
  final (:journey, :problem) = await JourneyGraphService.wayToKeep(part.left!);
  if (journey == null) {
    AppLog.info(_kLog, 'What is left can’t be kept: ${problem?.name}');
    if (!context.mounted) return;
    return showValidationToast(
      context,
      cantKeepMessage(problem, what: '$name can’t be removed by itself'),
    );
  }
  final trip = planWithout(part, plan, journey);
  // Another plan there already, whatever its feed calls the trains.
  final found = SavedJourney.find(
    SavedTripsService.savedTripsListenable.value,
    trip.id,
    trip.itinerary,
  );
  final same = found != null && found.isWhole ? found.plan : null;
  if (same != null && same.group != group.id) {
    if (!context.mounted) return;
    return showValidationToast(
      context,
      '$name can’t be removed by itself: what is left is saved as another '
      'trip already.',
    );
  }
  final now = _asStored(group);
  if (now == null || !now.plans.any((it) => it.id == plan.id)) return;
  Future<void> change() => same == null
      ? SavedTripsService.replacePlans({plan.id: trip})
      : SavedTripsService.removeTrip(plan.id);
  // The rider has gone on to another screen while the planner was asked: what
  // they said still counts.
  if (!context.mounted) return change();
  await changeTripWithUndo(
    context,
    now,
    same == null ? '$name removed' : 'Plan ${plan.letter} removed',
    change,
  );
}

/// [group] with its plans as they are stored now.
TripGroup? _asStored(TripGroup group) => TripGroup.fromTrips(
  SavedTripsService.savedTripsListenable.value,
).where((g) => g.id == group.id).firstOrNull;

/// Runs [change] to [group]'s plans and offers to undo it: the trip comes
/// back exactly as it was. Completes once the change is stored.
Future<void> changeTripWithUndo(
  BuildContext context,
  TripGroup group,
  String message,
  Future<void> Function() change,
) async {
  final before = List.of(group.plans);
  await change();
  if (!context.mounted) return;
  showConfirmationToast(
    context,
    message,
    actionLabel: 'Undo',
    onAction: () {
      AppLog.info('PlanActions', 'Undo: $message');
      unawaited(SavedTripsService.restoreGroup(group.id, before));
    },
  );
}
