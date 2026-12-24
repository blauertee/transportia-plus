import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../services/saved_trips_service.dart';
import '../theme/app_colors.dart';
import '../utils/app_log.dart';
import '../utils/trip_plan_summary.dart';
import 'overlay_dialog.dart';
import 'validation_toast.dart';

const String _kLog = 'ReplaceTrip';

/// The answer, in a dialog asking where a save goes, that puts it in the
/// place of [trip]. Offered only for what [replaceableTrip] finds.
OverlayRow replaceTripRow(
  BuildContext context,
  TripGroup trip, {
  required VoidCallback onTap,
}) => OverlayRow.answer(
  leading: Icon(
    LucideIcons.replace,
    size: 20,
    color: AppColors.accentOf(context),
  ),
  title: 'Replace trip',
  subtitle: 'Instead of ${planTimes(trip.main)}',
  onTap: onTap,
);

/// Saves [journey] in the place of the one plan of [trip], keeping the
/// trip's name, and says so with a way back; [onUndo] runs when the rider
/// takes it. Returns [journey] as it was stored.
Future<SavedTrip?> replaceTrip(
  BuildContext context,
  TripGroup trip,
  SavedTrip journey, {
  VoidCallback? onUndo,
}) async {
  // As stored now: live times may have come in while the rider was asked.
  final before = [
    for (final t in SavedTripsService.savedTripsListenable.value)
      if (t.group == trip.id) t,
  ];
  await SavedTripsService.replacePlans({trip.main.id: journey});
  AppLog.info(_kLog, 'Took the place of a trip');
  if (context.mounted) {
    showConfirmationToast(
      context,
      'Replaced your trip to ${trip.label ?? trip.main.toName}',
      actionLabel: 'Undo',
      onAction: () {
        AppLog.info(_kLog, 'Undo: taking the place of a trip');
        onUndo?.call();
        unawaited(SavedTripsService.restoreGroup(trip.id, before));
      },
    );
  }
  return SavedTripsService.savedTripsListenable.value
      .where((t) => t.id == journey.id)
      .firstOrNull;
}
