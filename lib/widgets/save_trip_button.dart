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
import '../utils/trip_plan_edits.dart';
import 'add_to_trip_dialog.dart';
import 'join_trip_flow.dart';
import 'plan_letter_tag.dart';
import 'validation_toast.dart';

import '../utils/app_log.dart';

const String _kLog = 'SaveTripButton';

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
    this.now,
    this.onJoined,
    this.size = 20,
    this.padding = const EdgeInsets.all(6),
  }) : labelled = false,
       readOnly = false;

  /// A button that says where the save goes: "Save", "Save as Plan B",
  /// "Add to trip" when it joins on, and once saved "Plan B ✓". For the
  /// Mesh view's bar, where the bookmark alone would not say which journey
  /// or which trip.
  const SaveTripButton.labelled({
    super.key,
    required this.itinerary,
    this.fromName,
    this.toName,
    this.saveTarget,
    this.now,
  }) : labelled = true,
       readOnly = false,
       onJoined = null,
       size = 18,
       padding = EdgeInsets.zero;

  /// Not a button: which plan of its trip [itinerary] is, "Plan B", as
  /// [SaveTripButton.labelled] looks. For a screen showing a trip's own
  /// plans, where a tap removing one would be a surprise; plans are
  /// removed from the trip sheet.
  const SaveTripButton.planLabel({super.key, required this.itinerary})
    : labelled = true,
      readOnly = true,
      fromName = null,
      toName = null,
      saveTarget = null,
      now = null,
      onJoined = null,
      size = 18,
      padding = EdgeInsets.zero;

  final bool labelled;

  /// See [SaveTripButton.planLabel].
  final bool readOnly;

  final Itinerary itinerary;

  /// The trip saves from this screen go to; see [SaveTarget].
  final SaveTarget? saveTarget;

  /// The places the user searched for, when the caller knows them. Without
  /// these the trip is named after the stops it boards and leaves from.
  final String? fromName;
  final String? toName;

  /// The clock, for tests and drafts; the real one otherwise.
  final DateTime? now;

  /// Given the saved plan a save was joined on to, for a screen showing
  /// this journey alone to show the whole trip instead.
  final ValueChanged<SavedTrip>? onJoined;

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
    } on ArgumentError catch (e) {
      AppLog.warning(_kLog, 'Cannot be saved: $e');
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
    } catch (e, stackTrace) {
      AppLog.error(_kLog, 'Failed: toggle', error: e, stackTrace: stackTrace);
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
      AppLog.info(_kLog, 'Saving the journey this is a backup for as well');
      await SavedTripsService.saveTrip(backupFor);
      into = SavedTripsService.savedTripsListenable.value
          .firstWhere((t) => t.id == backupFor.id)
          .group;
      savedWithBackup = true;
    }
    if (into == null) {
      final joined = await joinOnSave(
        context,
        trip,
        target: widget.saveTarget,
        now: widget.now,
        onJoined: widget.onJoined,
      );
      if (joined == JoinOutcome.done) return;
      if (!mounted) return;
      final matches = joined == JoinOutcome.newTrip
          ? const <TripGroup>[]
          : matchingTrips(trip, groups, now: widget.now ?? DateTime.now());
      if (matches.isNotEmpty) {
        final choice = await showAddToTripDialog(
          context,
          candidate: trip,
          matches: matches,
        );
        AppLog.info(
          _kLog,
          'Looks like ${matches.length} saved trip(s): '
          '${switch (choice) {
            null => 'not saved',
            AddAsPlan() => 'added as a plan',
            AddAsNewTrip() => 'saved as a trip of its own',
          }}',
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
    final letter = stored?.letter;
    if (into == null || stored == null || letter == null) {
      showConfirmationToast(context, 'Trip saved');
      return;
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
      return;
    }
    showConfirmationToast(
      context,
      'Added to your trip to ${stored.toName} as Plan $letter',
      actionLabel: 'Not this trip',
      onAction: () {
        AppLog.info(_kLog, 'Not this trip: moved to a trip of its own');
        widget.saveTarget?.value = null;
        unawaited(SavedTripsService.moveTrip(trip.id));
      },
    );
  }

  /// Removes [trip] (one plan, when its trip has others) and offers to put
  /// it back exactly as it was.
  Future<void> _remove(SavedTrip trip) async {
    final saved = SavedTripsService.savedTripsListenable.value;
    // A journey joined on to a saved one is saved as a part of it, and goes
    // with it.
    final stored = saved.where((t) => t.covers(trip.id)).firstOrNull;
    if (stored == null) return;
    final before = [
      for (final t in saved)
        if (t.group == stored.group) t,
    ];
    await SavedTripsService.removeTrip(stored.id);
    if (!mounted) return;
    // Joined on, this journey is only a part of what goes: the toast says
    // the whole of it, so nobody thinks just this stretch was dropped.
    final part = stored.id != trip.id;
    final what = switch (stored.letter) {
      null when part => 'Whole trip to ${stored.toName}',
      null => 'Trip',
      final letter when part => 'Plan $letter to ${stored.toName}',
      final letter => 'Plan $letter',
    };
    showConfirmationToast(
      context,
      '$what removed',
      actionLabel: 'Undo',
      onAction: () {
        AppLog.info(_kLog, 'Undo: removal');
        unawaited(SavedTripsService.restoreGroup(stored.group, before));
      },
    );
  }

  /// The letter a save would get in the target trip, or null when it would
  /// be a trip of its own (or no trip is chosen yet).
  String? _nextLetter(List<SavedTrip> saved) {
    final target = widget.saveTarget?.value;
    if (target == null) return null;
    final plans = saved.where((t) => t.group == target).toList();
    if (plans.isEmpty) return null;
    if (plans.length == 1) return 'B';
    return TripPlanEdits.nextLetter({for (final p in plans) ?p.letter});
  }

  @override
  Widget build(BuildContext context) {
    final trip = _trip;
    if (trip == null) return const SizedBox.shrink();

    // The label says which trip a save goes to, which can change without a
    // save: results that show a saved plan adopt its trip.
    return ListenableBuilder(
      listenable: Listenable.merge([
        SavedTripsService.savedTripsListenable,
        ?widget.saveTarget,
      ]),
      builder: (context, _) {
        final savedTrips = SavedTripsService.savedTripsListenable.value;
        final saved = savedTrips.where((t) => t.covers(trip.id)).firstOrNull;
        final isSaved = saved != null;
        final accent = AppColors.accentOf(context);
        if (widget.readOnly) {
          return _SaveLabel(saved: saved, nextLetter: null, readOnly: true);
        }
        if (widget.labelled) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggle(isSaved),
            child: _SaveLabel(
              saved: saved,
              nextLetter: _nextLetter(savedTrips),
              joinsOn: widget.saveTarget?.extending != null,
            ),
          );
        }

        return Semantics(
          button: true,
          label: isSaved ? 'Saved, tap to remove' : 'Save this trip',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggle(isSaved),
            child: Padding(
              padding: widget.padding,
              child: Icon(
                isSaved ? LucideIcons.bookmarkCheck : LucideIcons.bookmark,
                size: widget.size,
                color: isSaved
                    ? accent
                    : AppColors.black.withValues(alpha: 0.45),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The labelled save button's face: what a tap does, and once saved, under
/// which letter.
class _SaveLabel extends StatelessWidget {
  const _SaveLabel({
    required this.saved,
    required this.nextLetter,
    this.joinsOn = false,
    this.readOnly = false,
  });

  final SavedTrip? saved;
  final String? nextLetter;

  /// Says which plan, with nothing a tap would do: no check mark, and
  /// "Not saved" for a plan removed meanwhile.
  final bool readOnly;

  /// A save joins on to the journey these results were searched from.
  final bool joinsOn;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final saved = this.saved;
    final letter = saved?.letter;
    final label = saved != null
        ? (letter == null ? 'Saved' : 'Plan $letter')
        : readOnly
        ? 'Not saved'
        : joinsOn
        ? 'Add to trip'
        : nextLetter == null
        ? 'Save'
        : 'Save as Plan $nextLetter';
    // As tall as the bar it sits in makes it, beside the bar's Open.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: saved == null
            ? AppColors.black.withValues(alpha: 0.04)
            : AppColors.accentWash(accent),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: saved == null
              ? AppColors.hairline
              : accent.withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (letter != null)
            PlanLetterTag(letter: letter, size: 20)
          else
            Icon(
              saved == null
                  ? LucideIcons.bookmarkPlus
                  : LucideIcons.bookmarkCheck,
              size: 18,
              color: accent,
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          if (saved != null && !readOnly) ...[
            const SizedBox(width: 3),
            Icon(LucideIcons.check, size: 16, color: accent),
          ],
        ],
      ),
    );
  }
}
