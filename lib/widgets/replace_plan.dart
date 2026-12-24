import 'dart:async';

import 'package:flutter/widgets.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../services/saved_trips_service.dart';
import '../utils/app_log.dart';
import '../utils/trip_plan_summary.dart';
import 'overlay_dialog.dart';
import 'plan_letter_tag.dart';
import 'validation_toast.dart';

const String _kLog = 'ReplacePlan';

/// The answer, in a dialog asking where a save goes, that puts it in the
/// place of [group]'s Plan A; [ofTrip] names the trip as well.
OverlayRow replaceMainPlanRow(
  TripGroup group, {
  bool ofTrip = false,
  required VoidCallback onTap,
}) {
  final instead = 'Instead of ${planTimes(group.main)}';
  return OverlayRow.answer(
    leading: const PlanLetterTag(letter: kMainPlanLetter, size: 20),
    title: 'Replace Plan $kMainPlanLetter',
    subtitle: ofTrip ? '${_nameOf(group)} · $instead' : instead,
    onTap: onTap,
  );
}

/// Saves [trip] in the place of [group]'s Plan A, which goes, and says so
/// with a way back; [onUndo] runs when the rider takes it. Returns [trip] as
/// it was stored.
Future<SavedTrip?> replaceMainPlan(
  BuildContext context,
  TripGroup group,
  SavedTrip trip, {
  VoidCallback? onUndo,
}) async {
  // As stored now: live times may have come in while the rider was asked.
  final before = [
    for (final t in SavedTripsService.savedTripsListenable.value)
      if (t.group == group.id) t,
  ];
  await SavedTripsService.replacePlans({group.main.id: trip});
  AppLog.info(_kLog, 'Took the place of Plan A');
  if (context.mounted) {
    showConfirmationToast(
      context,
      'Replaced Plan $kMainPlanLetter of your trip to ${_nameOf(group)}',
      actionLabel: 'Undo',
      onAction: () {
        AppLog.info(_kLog, 'Undo: taking the place of Plan A');
        onUndo?.call();
        unawaited(SavedTripsService.restoreGroup(group.id, before));
      },
    );
  }
  return SavedTripsService.savedTripsListenable.value
      .where((t) => t.id == trip.id)
      .firstOrNull;
}

String _nameOf(TripGroup group) => group.label ?? group.main.toName;
