import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../services/saved_trips_service.dart';
import '../utils/app_log.dart';
import '../utils/trip_plan_summary.dart';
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
    final times = planTimes(plan);
    final role = plan.isMainPlan ? null : summarizePlan(group.main, plan).role;
    SheetOption option(IconData icon, String title, PlanActionKind kind) =>
        SheetOption(
          icon: icon,
          title: title,
          onTap: () => answer(context, kind),
        );
    return ActionSheetCard(
      title: 'Plan ${plan.letter}',
      subtitle: role == null ? times : '$times · $role',
      leading: PlanLetterTag(letter: plan.letter ?? '', size: 22),
      options: [
        if (!isOnScreen)
          option(LucideIcons.arrowRight, 'Open', PlanActionKind.open),
        if (!plan.isMainPlan)
          option(
            LucideIcons.arrowUpToLine,
            'Make it Plan A',
            PlanActionKind.makeMain,
          ),
        option(
          LucideIcons.circleCheck,
          'Keep only this plan',
          PlanActionKind.keepOnly,
        ),
        SheetOption.destructive(
          icon: LucideIcons.trash2,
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
  PlanActionKind.remove => changeTripWithUndo(
    context,
    group,
    'Plan ${plan.letter} removed',
    () => SavedTripsService.removeTrip(plan.id),
  ),
};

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
