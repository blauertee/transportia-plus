import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../utils/duration_formatter.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_edits.dart';
import '../utils/trip_match.dart';
import 'overlay_dialog.dart';
import 'plan_letter_tag.dart';

/// What the rider picked in [showExtendTripDialog].
sealed class ExtendTripChoice {
  const ExtendTripChoice();
}

/// Every plan of the trip goes on to the new destination, or starts from
/// the new start: by the journey where it fits, else the way the planner
/// finds.
class ExtendAllPlans extends ExtendTripChoice {
  const ExtendAllPlans();
}

/// Only [stitch]'s plan takes the journey.
class ExtendOnePlan extends ExtendTripChoice {
  const ExtendOnePlan(this.stitch);
  final PlanStitch stitch;
}

/// Save it as a trip of its own.
class ExtendAsNewTrip extends ExtendTripChoice {
  const ExtendAsNewTrip();
}

/// Asks which plans of [group] a journey that goes on from where they end
/// (or leads to where they start) joins: all of them, or one of
/// [extending], the plans it fits. [first] is listed first: the plan the
/// rider asked to extend, when they did. A trip of one plan is only asked
/// whether it takes the journey or the journey is a trip of its own. Null
/// when the rider cancels, and then nothing is saved.
Future<ExtendTripChoice?> showExtendTripDialog(
  BuildContext context, {
  required SavedTrip candidate,
  required TripGroup group,
  required List<PlanStitch> extending,
  String? first,
}) => context.openDialog<ExtendTripChoice>(
  label: group.hasPlans ? 'Add to which plans?' : 'Extend this trip?',
  builder: (_) => _ExtendTripDialog(
    candidate: candidate,
    group: group,
    extending: [
      ...extending.where((s) => s.plan.id == first),
      ...extending.where((s) => s.plan.id != first),
    ],
  ),
);

class _ExtendTripDialog extends StatelessWidget {
  const _ExtendTripDialog({
    required this.candidate,
    required this.group,
    required this.extending,
  });

  final SavedTrip candidate;
  final TripGroup group;
  final List<PlanStitch> extending;

  bool get _onward => extending.first.end == TripEnd.destination;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final place = _onward ? candidate.toName : candidate.fromName;
    final trip = group.label ?? group.main.toName;
    final departure = candidate.departureTime.toLocal();
    final several = group.hasPlans;
    final String title;
    final String text;
    switch ((_onward, several)) {
      case (true, true):
        title = 'Extend plans to $place?';
        text =
            'It leaves from where your trip to $trip ends. Every plan '
            'can go on to $place, or just one of them.${_notOffered()}';
      case (false, true):
        title = 'Start plans from $place?';
        text =
            'It gets to where your trip to $trip starts. Every plan '
            'can start from $place, or just one of them.${_notOffered()}';
      case (true, false):
        title = 'Extend trip to $place?';
        text =
            'It leaves from where your trip to $trip ends. Added, your '
            'trip goes on to $place.';
      case (false, false):
        title = 'Start trip from $place?';
        text =
            'It gets to where your trip to $trip starts. Added, your '
            'trip starts from $place.';
    }
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: _onward ? LucideIcons.mapPinPlus : LucideIcons.flag,
        title: title,
        subtitle:
            '${formatRelativeDay(departure)} ${formatTime(departure)}'
            ' – ${formatTime(candidate.arrivalTime)}',
      ),
      body: [
        OverlayDialogText(text),
        OverlayRowGroup(
          rows: [
            if (several)
              OverlayRow.answer(
                leading: Icon(LucideIcons.layers, size: 20, color: accent),
                title: group.plans.length == 2
                    ? 'Both plans'
                    : 'All ${group.plans.length} plans',
                subtitle: _allPlansLine(),
                onTap: () => Navigator.of(context).pop(const ExtendAllPlans()),
              ),
            for (final stitch in extending)
              OverlayRow.answer(
                leading: several
                    ? PlanLetterTag(letter: stitch.plan.letter ?? '', size: 20)
                    : Icon(LucideIcons.circlePlus, size: 20, color: accent),
                title: several
                    ? 'Only Plan ${stitch.plan.letter ?? ''}'
                    : 'Add to your trip to $trip',
                subtitle: _planLine(stitch),
                onTap: () => Navigator.of(context).pop(ExtendOnePlan(stitch)),
              ),
            OverlayRow.answer(
              leading: Icon(LucideIcons.bookmarkPlus, size: 20, color: accent),
              title: 'A new trip',
              subtitle: 'Keep your trip as it is',
              onTap: () => Navigator.of(context).pop(const ExtendAsNewTrip()),
            ),
          ],
        ),
      ],
      actions: OverlayDialogActions.cancelOnly(
        cancelLabel: 'Cancel, save nothing',
        onCancel: () => Navigator.of(context).pop(),
      ),
    );
  }

  /// The plans [extending] leaves out: the ones the journey doesn't fit.
  List<SavedTrip> get _unfit => [
    for (final plan in group.plans)
      if (!extending.any((s) => s.plan.id == plan.id)) plan,
  ];

  /// What "every plan" does: each takes the journey where it fits, and the
  /// rest find their own way.
  String _allPlansLine() {
    final unfit = _unfit;
    if (unfit.isEmpty) {
      return _onward
          ? 'Each goes on with this journey, shown side by side'
          : 'Each starts with this journey, shown side by side';
    }
    final names = _letters(unfit);
    final verb = unfit.length == 1 ? 'finds its' : 'find their';
    return _onward
        ? '$names $verb own way on, shown side by side'
        : '$names $verb own way there, shown side by side';
  }

  /// Why a plan isn't offered on its own: it gets in after this leaves, or
  /// leaves before this gets there. Empty when every plan is offered.
  String _notOffered() {
    final reasons = [
      for (final plan in _unfit)
        if (_onward && candidate.departureTime.isBefore(plan.arrivalTime))
          ' Plan ${plan.letter ?? ''} gets in at '
              '${formatTime(plan.arrivalTime)}, after this leaves.'
        else if (!_onward && plan.departureTime.isBefore(candidate.arrivalTime))
          ' Plan ${plan.letter ?? ''} leaves at '
              '${formatTime(plan.departureTime)}, before this gets there.',
    ];
    return reasons.join();
  }

  /// "Plan B", "Plans B and C", "Plans B, C and D".
  static String _letters(List<SavedTrip> plans) {
    final letters = [for (final plan in plans) plan.letter ?? ''];
    if (letters.length == 1) return 'Plan ${letters.single}';
    final head = letters.sublist(0, letters.length - 1).join(', ');
    return 'Plans $head and ${letters.last}';
  }

  /// When the plan gets in and this leaves, or this gets in and the plan
  /// leaves: the wait between the two.
  String _planLine(PlanStitch stitch) {
    final plan = stitch.plan;
    final wait = formatDuration(stitch.gap.inSeconds);
    return _onward
        ? 'Arrives ${formatTime(plan.arrivalTime)} · $wait to wait'
        : 'Leaves ${formatTime(plan.departureTime)} · $wait to wait';
  }
}

/// What the rider picked in [showBranchTripDialog].
enum BranchTripChoice {
  /// Another plan of the trip: the plan up to the change, then this.
  addAsPlan,

  /// A trip of its own.
  newTrip,
}

/// Asks whether a journey leaving a change of [stitch]'s plan while it is
/// under way (or getting to one after it left) becomes another plan of
/// [group]: that plan up to the change, then the journey. Asked, not
/// assumed: the journey may go somewhere else entirely. Null when the
/// rider cancels, and then nothing is saved.
Future<BranchTripChoice?> showBranchTripDialog(
  BuildContext context, {
  required SavedTrip candidate,
  required TripGroup group,
  required PlanStitch stitch,
}) => context.openDialog<BranchTripChoice>(
  label: 'Add as another plan?',
  builder: (_) =>
      _BranchTripDialog(candidate: candidate, group: group, stitch: stitch),
);

class _BranchTripDialog extends StatelessWidget {
  const _BranchTripDialog({
    required this.candidate,
    required this.group,
    required this.stitch,
  });

  final SavedTrip candidate;
  final TripGroup group;
  final PlanStitch stitch;

  /// The letter the new plan gets.
  String get _letter => group.plans.length == 1
      ? 'B'
      : TripPlanEdits.nextLetter({for (final p in group.plans) ?p.letter});

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final plan = 'Plan ${stitch.plan.letter ?? 'A'}';
    final trip = group.label ?? group.main.toName;
    final departure = candidate.departureTime.toLocal();
    final off = stitch.fit == PlanFit.branchesOff;
    final place =
        (off ? stitch.ride?.to.name : stitch.ride?.from.name) ?? 'the change';
    final letter = _letter;
    final text = off
        ? 'It leaves $place while $plan of your trip to $trip is still '
              'under way there. As Plan $letter, it takes $plan up to '
              '$place, then goes on to ${candidate.toName}.'
        : 'It gets to $place after $plan of your trip to $trip has left. '
              'As Plan $letter, it comes from ${candidate.fromName}, then '
              'takes $plan on from $place.';
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: LucideIcons.gitBranch,
        title: 'Add as Plan $letter?',
        subtitle:
            '${formatRelativeDay(departure)} ${formatTime(departure)}'
            ' – ${formatTime(candidate.arrivalTime)}',
      ),
      body: [
        OverlayDialogText(text),
        OverlayRowGroup(
          rows: [
            OverlayRow.answer(
              leading: PlanLetterTag(letter: letter, size: 20),
              title: 'Add as Plan $letter',
              subtitle: off
                  ? 'With $plan up to $place'
                  : 'Then $plan on from $place',
              onTap: () =>
                  Navigator.of(context).pop(BranchTripChoice.addAsPlan),
            ),
            OverlayRow.answer(
              leading: Icon(LucideIcons.bookmarkPlus, size: 20, color: accent),
              title: 'A new trip',
              subtitle: 'Keep your trip as it is',
              onTap: () => Navigator.of(context).pop(BranchTripChoice.newTrip),
            ),
          ],
        ),
      ],
      actions: OverlayDialogActions.cancelOnly(
        cancelLabel: 'Cancel, save nothing',
        onCancel: () => Navigator.of(context).pop(),
      ),
    );
  }
}
