import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../providers/save_target.dart';
import '../services/saved_trips_service.dart';
import '../theme/app_colors.dart';
import '../utils/haptics.dart';
import '../utils/trip_match.dart';
import 'add_to_trip_dialog.dart';
import 'validation_toast.dart';

/// Bookmark toggle for keeping a connection.
///
/// Shared by the results list and the detail screen so the two cannot drift:
/// both read the same stored state, so a trip saved from one immediately
/// shows as saved in the other.
///
/// A save goes to the screen's [saveTarget] trip as another plan of it,
/// else asks when it looks like a trip already saved; removing offers Undo.
///
/// Renders nothing for an itinerary that cannot be stored — one built in
/// code rather than parsed from the planner, or one with no legs.
class SaveTripButton extends StatefulWidget {
  const SaveTripButton({
    super.key,
    required this.itinerary,
    this.fromName,
    this.toName,
    this.saveTarget,
    this.size = 20,
    this.padding = const EdgeInsets.all(6),
  });

  final Itinerary itinerary;

  /// The trip saves from this screen go to; see [SaveTarget].
  final SaveTarget? saveTarget;

  /// The places the user searched for, when the caller knows them. Without
  /// these the trip is named after the stops it boards and leaves from.
  final String? fromName;
  final String? toName;

  final double size;
  final EdgeInsetsGeometry padding;

  @override
  State<SaveTripButton> createState() => _SaveTripButtonState();
}

class _SaveTripButtonState extends State<SaveTripButton> {
  SavedTrip? _trip;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _trip = _buildTrip();
    // Populate the listenable so the icon reflects stored state on first
    // build rather than flicking from unsaved to saved.
    unawaited(SavedTripsService.getSavedTrips());
  }

  @override
  void didUpdateWidget(SaveTripButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.itinerary, widget.itinerary) ||
        oldWidget.fromName != widget.fromName ||
        oldWidget.toName != widget.toName) {
      _trip = _buildTrip();
    }
  }

  SavedTrip? _buildTrip() {
    try {
      return SavedTrip.fromItinerary(
        itinerary: widget.itinerary,
        fromName: widget.fromName,
        toName: widget.toName,
      );
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _toggle(bool isSaved) async {
    final trip = _trip;
    if (trip == null || _isBusy) return;

    setState(() => _isBusy = true);
    unawaited(Haptics.lightTick());

    try {
      if (isSaved) {
        await _remove(trip);
      } else {
        await _save(trip);
      }
    } catch (_) {
      if (!mounted) return;
      showValidationToast(context, 'Could not update saved trips.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _save(SavedTrip trip) async {
    final groups = TripGroup.fromTrips(
      SavedTripsService.savedTripsListenable.value,
    );
    String? into = widget.saveTarget?.value;
    // The trip saves went to may have been removed meanwhile.
    if (into != null && !groups.any((g) => g.id == into)) into = null;
    var savedWithBackup = false;
    final backupFor = widget.saveTarget?.backupFor;
    if (into == null &&
        backupFor != null &&
        backupFor.id != trip.id &&
        !groups.any((g) => g.plans.any((p) => p.id == backupFor.id))) {
      // A backup for a journey not saved yet: keep that journey too, as
      // Plan A, so the backup has something to be a backup of.
      await SavedTripsService.saveTrip(backupFor);
      into = SavedTripsService.savedTripsListenable.value
          .firstWhere((t) => t.id == backupFor.id)
          .group;
      savedWithBackup = true;
    }
    if (into == null) {
      final matches = matchingTrips(trip, groups, now: DateTime.now());
      if (matches.isNotEmpty) {
        final choice = await showAddToTripDialog(
          context,
          candidate: trip,
          matches: matches,
        );
        if (choice == null) return;
        into = switch (choice) {
          AddAsPlan(:final group) => group,
          AddAsNewTrip() => null,
        };
      }
    }

    await SavedTripsService.saveTrip(trip, into: into);
    final stored = SavedTripsService.savedTripsListenable.value
        .where((t) => t.id == trip.id)
        .firstOrNull;
    widget.saveTarget?.value = stored?.group;
    if (!mounted) return;
    final accent = AppColors.accentOf(context);
    final letter = stored?.letter;
    if (into == null || stored == null || letter == null) {
      showValidationToast(context, 'Trip saved', accentColor: accent);
      return;
    }
    if (savedWithBackup) {
      showValidationToast(
        context,
        'Saved with a backup: Plans A and $letter',
        accentColor: accent,
        actionLabel: 'Undo',
        onAction: () => unawaited(SavedTripsService.removeGroup(stored.group)),
      );
      return;
    }
    showValidationToast(
      context,
      'Added to your trip to ${stored.toName} as Plan $letter',
      accentColor: accent,
      actionLabel: 'Not this trip',
      onAction: () {
        widget.saveTarget?.value = null;
        unawaited(SavedTripsService.moveTrip(trip.id));
      },
    );
  }

  /// Removes [trip] (one plan, when its trip has others) and offers to put
  /// it back exactly as it was.
  Future<void> _remove(SavedTrip trip) async {
    final saved = SavedTripsService.savedTripsListenable.value;
    final stored = saved.where((t) => t.id == trip.id).firstOrNull;
    if (stored == null) return;
    final before = [
      for (final t in saved)
        if (t.group == stored.group) t,
    ];
    await SavedTripsService.removeTrip(trip.id);
    if (!mounted) return;
    showValidationToast(
      context,
      stored.letter == null ? 'Trip removed' : 'Plan ${stored.letter} removed',
      accentColor: AppColors.accentOf(context),
      actionLabel: 'Undo',
      onAction: () =>
          unawaited(SavedTripsService.restoreGroup(stored.group, before)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    if (trip == null) return const SizedBox.shrink();

    return ValueListenableBuilder<List<SavedTrip>>(
      valueListenable: SavedTripsService.savedTripsListenable,
      builder: (context, savedTrips, _) {
        final isSaved = savedTrips.any((t) => t.id == trip.id);
        final accent = AppColors.accentOf(context);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggle(isSaved),
          child: Padding(
            padding: widget.padding,
            child: Icon(
              isSaved ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
              size: widget.size,
              color: isSaved ? accent : AppColors.black.withValues(alpha: 0.45),
            ),
          ),
        );
      },
    );
  }
}
