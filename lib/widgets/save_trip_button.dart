import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../models/itinerary.dart';
import '../models/saved_journey.dart';
import '../models/saved_trip.dart';
import '../navigation/routes.dart';
import '../providers/trip_task.dart';
import '../services/saved_trips_service.dart';
import '../theme/app_colors.dart';
import '../utils/haptics.dart';
import '../utils/trip_plan_edits.dart';
import 'plan_actions_sheet.dart';
import 'plan_letter_tag.dart';
import 'save_trip_flow.dart';
import 'validation_toast.dart';

import '../utils/app_log.dart';
import '../theme/text_formats.dart';

const String _kLog = 'SaveTripButton';

/// Bookmark toggle for keeping a connection.
///
/// Shared by the results list and the detail screen so the two cannot drift:
/// both read the same stored state, so a trip saved from one immediately
/// shows as saved in the other.
///
/// What a save does is up to the [TripTask] its screen is part of; see
/// [saveTrip]. Removing offers Undo.
///
/// Renders nothing for an itinerary that cannot be stored — one built in
/// code rather than parsed from the planner, or one with no legs.
class SaveTripButton extends StatefulWidget {
  const SaveTripButton({
    super.key,
    required this.itinerary,
    this.fromName,
    this.toName,
    this.now,
    this.onJoined,
    this.onRemoved,
    this.size = 20,
    this.padding = const EdgeInsets.all(6),
  }) : labelled = false;

  /// A button that says where the save goes: "Save", "Save as Plan B",
  /// "Add to trip" when it joins on, and once saved "Plan B ✓". For the
  /// Mesh view's bar, where the bookmark alone would not say which journey
  /// or which trip.
  const SaveTripButton.labelled({
    super.key,
    required this.itinerary,
    this.fromName,
    this.toName,
    this.now,
  }) : labelled = true,
       onJoined = null,
       onRemoved = null,
       size = 18,
       padding = EdgeInsets.zero;

  final bool labelled;

  final Itinerary itinerary;

  /// The places the user searched for, when the caller knows them. Without
  /// these the trip is named after the stops it boards and leaves from.
  final String? fromName;
  final String? toName;

  /// The clock, for tests and drafts; the real one otherwise.
  final DateTime? now;

  /// Given the saved plan a save was joined on to, for a screen showing
  /// this journey alone to show the whole trip instead.
  final ValueChanged<SavedTrip>? onJoined;

  /// Given how this journey was saved, once it no longer is, for a screen
  /// showing one plan of a trip to show what is left of the trip instead.
  final ValueChanged<SavedJourney>? onRemoved;

  final double size;
  final EdgeInsetsGeometry padding;

  @override
  State<SaveTripButton> createState() => _SaveTripButtonState();
}

class _SaveTripButtonState extends State<SaveTripButton> {
  SavedTrip? _trip;
  bool _isBusy = false;

  /// What the screen this is on is part of, which decides where a save goes.
  TripTask? get _task => context.task<TripTask>();

  @override
  void initState() {
    super.initState();
    _trip = _buildTrip();
    // Populate the listenable so the icon reflects stored state on first
    // build rather than flicking from unsaved to saved. Read once for every
    // button: a results list builds one per card.
    unawaited(SavedTripsService.ensureLoaded());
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
        final joined = await saveTrip(
          context,
          trip,
          task: _task,
          now: widget.now,
        );
        if (joined != null && mounted) widget.onJoined?.call(joined);
      }
    } catch (e, stackTrace) {
      AppLog.error(_kLog, 'Failed: toggle', error: e, stackTrace: stackTrace);
      if (!mounted) return;
      showValidationToast(context, 'Could not update saved trips.');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Removes [trip] (one plan, when its trip has others) and offers to put
  /// it back exactly as it was.
  Future<void> _remove(SavedTrip trip) async {
    final saved = SavedTripsService.savedTripsListenable.value;
    // A journey joined on to a saved one is saved as a part of it, and goes
    // with it.
    final journey = SavedJourney.find(saved, trip.id, trip.itinerary);
    if (journey == null) return;
    final stored = journey.plan;
    // Joined on, this journey is only a part of what goes: the toast says
    // the whole of it, so nobody thinks just this stretch was dropped.
    final part = !journey.isWhole;
    final what = switch (stored.letter) {
      null when part => 'Whole trip to ${stored.toName}',
      null => 'Trip',
      final letter when part => 'Plan $letter to ${stored.toName}',
      final letter => 'Plan $letter',
    };
    await changeTripWithUndo(
      context,
      journey.group,
      '$what removed',
      () => SavedTripsService.removeTrip(stored.id),
    );
    if (mounted) widget.onRemoved?.call(journey);
  }

  /// The letter a save would get in the target trip, or null when it would
  /// be a trip of its own (or no trip is chosen yet).
  String? _nextLetter(List<SavedTrip> saved) {
    final target = _task?.savesInto.value;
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
    final task = _task;
    return ListenableBuilder(
      listenable: Listenable.merge([
        SavedTripsService.savedTripsListenable,
        ?task?.savesInto,
      ]),
      builder: (context, _) {
        final savedTrips = SavedTripsService.savedTripsListenable.value;
        final saved = SavedJourney.find(
          savedTrips,
          trip.id,
          trip.itinerary,
        )?.plan;
        final isSaved = saved != null;
        final accent = AppColors.accentOf(context);
        if (widget.labelled) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _toggle(isSaved),
            child: _SaveLabel(
              saved: saved,
              nextLetter: _nextLetter(savedTrips),
              joinsOn: task is ExtendTrip,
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
                isSaved ? UiIcons.saved : UiIcons.savedTrips,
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
  });

  final SavedTrip? saved;
  final String? nextLetter;

  /// A save joins on to the journey these results were searched from.
  final bool joinsOn;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final saved = this.saved;
    final letter = saved?.letter;
    final label = saved != null
        ? (letter == null ? 'Saved' : 'Plan $letter')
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
              saved == null ? UiIcons.savedTrips : UiIcons.saved,
              size: 18,
              color: accent,
            ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextFormats.subheadlineMedium.copyWith(color: accent),
            ),
          ),
          // The bookmark of a trip on its own has one already.
          if (letter != null) ...[
            const SizedBox(width: 3),
            Icon(UiIcons.check, size: 16, color: accent),
          ],
        ],
      ),
    );
  }
}
