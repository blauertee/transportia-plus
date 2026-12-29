import 'package:flutter/cupertino.dart';

import '../theme/ui_icons.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../utils/duration_formatter.dart';
import '../utils/plan_names.dart' show timedNameOf;
import '../utils/time_utils.dart';
import '../utils/trip_plan_edits.dart';
import '../utils/trip_match.dart';
import '../utils/trip_plan_summary.dart';
import 'overlay_dialog.dart';
import 'plan_letter_tag.dart';
import 'replace_trip.dart';

/// What the rider picked in [ExtendTripDialog].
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
/// [extending], the plans it fits. A trip of one plan is only asked
/// whether it takes the journey or the journey is a trip of its own. Null
/// when the rider cancels, and then nothing is saved.
///
/// For a save that merely turns out to fit a trip: one the rider asked to
/// take further asks [WhichPlansDialog] up front instead.
class ExtendTripDialog extends StatelessWidget with Dialog<ExtendTripChoice> {
  const ExtendTripDialog({
    super.key,
    required this.candidate,
    required this.group,
    required this.extending,
  });

  final SavedTrip candidate;
  final TripGroup group;
  final List<PlanStitch> extending;

  @override
  String get routeLabel =>
      group.hasPlans ? 'Add to which plans?' : 'Extend this trip?';

  bool get _onward => extending.first.end == TripEnd.destination;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final place = _onward ? candidate.toName : candidate.fromName;
    final trip = group.label ?? group.main.toName;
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
        icon: UiIcons.extendTrip,
        title: title,
        subtitle: tripWhen(candidate),
      ),
      body: [
        OverlayDialogText(text),
        OverlayRowGroup(
          rows: [
            if (several)
              OverlayRow.answer(
                leading: Icon(UiIcons.plans, size: 20, color: accent),
                title: group.plans.length == 2
                    ? 'Both plans'
                    : 'All ${group.plans.length} plans',
                subtitle: _allPlansLine(),
                onTap: () => answer(context, const ExtendAllPlans()),
              ),
            for (final stitch in extending)
              OverlayRow.answer(
                leading: several
                    ? PlanLetterTag(letter: stitch.plan.letter ?? '', size: 20)
                    : Icon(UiIcons.addToPlan, size: 20, color: accent),
                title: several
                    ? 'Only Plan ${stitch.plan.letter ?? ''}'
                    : 'Add to your trip to $trip',
                subtitle: _planLine(stitch),
                onTap: () => answer(context, ExtendOnePlan(stitch)),
              ),
            OverlayRow.answer(
              leading: Icon(UiIcons.newTrip, size: 20, color: accent),
              title: 'A new trip',
              subtitle: 'Keep your trip as it is',
              onTap: () => answer(context, const ExtendAsNewTrip()),
            ),
          ],
        ),
      ],
      actions: OverlayDialogActions.cancelOnly(
        cancelLabel: 'Cancel, save nothing',
        onCancel: () => context.goBack(),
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
              '${formatTime(plan.arrivalTime, tz: plan.arrivalTz)}, '
              'after this leaves.'
        else if (!_onward && plan.departureTime.isBefore(candidate.arrivalTime))
          ' Plan ${plan.letter ?? ''} leaves at '
              '${formatTime(plan.departureTime, tz: plan.departureTz)}, '
              'before this gets there.',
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
        ? 'Arrives ${formatTime(plan.arrivalTime, tz: plan.arrivalTz)} · '
              '$wait to wait'
        : 'Leaves ${formatTime(plan.departureTime, tz: plan.departureTz)} · '
              '$wait to wait';
  }
}

/// Asks, as the rider sets out to take [plan] further, whether every plan
/// of [group] goes along: asked only when they end at different stations
/// ([TripEnd.destination]), or start at different ones, so one place to go
/// on to may suit some and not others. True for every plan, false for
/// [plan] alone; null when the rider cancels.
class WhichPlansDialog extends StatelessWidget with Dialog<bool> {
  const WhichPlansDialog({
    super.key,
    required this.group,
    required this.plan,
    required this.end,
  });

  final TripGroup group;
  final SavedTrip plan;
  final TripEnd end;

  @override
  String get routeLabel => 'Which plans?';

  bool get _onward => end == TripEnd.destination;

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final letter = plan.letter ?? '';
    final count = group.plans.length;
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: UiIcons.extendTrip,
        title: _onward
            ? 'Which plans go further?'
            : 'Which plans start earlier?',
      ),
      body: [
        OverlayDialogText(
          _onward
              ? 'Your plans end at different stations. Each can go on '
                    'to where you pick next, or just Plan $letter.'
              : 'Your plans start at different stations. Each can start '
                    'from where you pick next, or just Plan $letter.',
        ),
        OverlayRowGroup(
          rows: [
            OverlayRow.answer(
              leading: Icon(UiIcons.plans, size: 20, color: accent),
              title: count == 2 ? 'Both plans' : 'All $count plans',
              subtitle: _onward
                  ? 'Each finds its own way on from where it ends'
                  : 'Each finds its own way to where it starts',
              onTap: () => answer(context, true),
            ),
            OverlayRow.answer(
              leading: PlanLetterTag(letter: letter, size: 20),
              title: 'Only Plan $letter',
              subtitle: _onward
                  ? 'Ends at ${plan.itinerary.legs.last.to.name}'
                  : 'Starts at ${plan.itinerary.legs.first.from.name}',
              onTap: () => answer(context, false),
            ),
          ],
        ),
      ],
      actions: OverlayDialogActions.cancelOnly(
        cancelLabel: 'Cancel',
        onCancel: () => context.goBack(),
      ),
    );
  }
}

/// What the rider picked in [BranchTripDialog].
sealed class BranchTripChoice {
  const BranchTripChoice();
}

/// Another plan of the trip: [stitch]'s plan up to the change, then the
/// journey, or the journey and then that plan.
class BranchJoined extends BranchTripChoice {
  const BranchJoined(this.stitch);
  final PlanStitch stitch;
}

/// Another plan of the trip: the journey, just as it is.
class BranchAsPicked extends BranchTripChoice {
  const BranchAsPicked();
}

/// In the place of the trip, which goes: what the first row would add, so the
/// journey as it is where it only ends near a change, else joined.
class BranchInPlace extends BranchTripChoice {
  const BranchInPlace();
}

/// A trip of its own.
class BranchAsNewTrip extends BranchTripChoice {
  const BranchAsNewTrip();
}

/// Asks what a journey getting to a change of [group]'s plans, or leaving from
/// one, becomes: another plan of the trip that goes on with one of them from
/// there (or starts with one up to there), or one that is only the journey.
/// Asked, not assumed: the rider may be going no further, or somewhere else
/// entirely.
///
/// [stitches] are the trains it can go on with, a row for each. Where it
/// [canReplace] the trip, it may take its place instead. Where it
/// [worksAlone] and only ends near the change, adding it just as it is comes
/// first. Null when the rider cancels, and then nothing is saved.
///
/// Started [fromTrip], the rider is finding a plan for it already: a trip of
/// its own, and taking the trip's place, are not offered.
class BranchTripDialog extends StatelessWidget with Dialog<BranchTripChoice> {
  const BranchTripDialog({
    super.key,
    required this.candidate,
    required this.group,
    required this.stitches,
    this.canReplace = false,
    this.worksAlone = false,
    this.fromTrip = false,
  });

  final SavedTrip candidate;
  final TripGroup group;

  /// All of one [PlanStitch.fit], at least one: see [trainsAtChange].
  final List<PlanStitch> stitches;

  /// Whether the journey gets to the trip's destination by itself: see
  /// [isAnotherWayTo].
  final bool worksAlone;

  /// Whether taking the trip's place is offered: see [replaceableTrip].
  final bool canReplace;

  final bool fromTrip;

  /// Whether the journey leaves from the change, rather than getting to it.
  bool get _leaves => stitches.first.fit == PlanFit.branchesOff;

  /// Whether adding it as it is comes before joining it.
  bool get _asPickedFirst => worksAlone && !_leaves;

  @override
  String get routeLabel => 'Add as another plan?';

  /// The letter the new plan gets.
  String get _letter => group.plans.length == 1
      ? 'B'
      : TripPlanEdits.nextLetter({for (final p in group.plans) ?p.letter});

  @override
  Widget build(BuildContext context) {
    final accent = AppColors.accentOf(context);
    final letter = _letter;
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: UiIcons.backup,
        turnIcon: true,
        title: 'Add as Plan $letter?',
        subtitle: tripWhen(candidate),
      ),
      body: [
        OverlayDialogText(_text()),
        OverlayRowGroup(
          rows: [
            if (_asPickedFirst) _asPickedRow(context),
            for (final stitch in stitches)
              OverlayRow.answer(
                leading: PlanLetterTag(letter: _letterOf(stitch), size: 20),
                title: _leaves
                    ? 'Start with Plan ${_letterOf(stitch)}'
                    : 'Go on with Plan ${_letterOf(stitch)}',
                subtitle: _trainOf(stitch),
                onTap: () => answer(context, BranchJoined(stitch)),
              ),
            if (!_asPickedFirst) _asPickedRow(context),
            if (canReplace && !fromTrip)
              replaceTripRow(
                context,
                group,
                onTap: () => answer(context, const BranchInPlace()),
              ),
            if (!fromTrip)
              OverlayRow.answer(
                leading: Icon(UiIcons.newTrip, size: 20, color: accent),
                title: 'A new trip',
                subtitle: 'Keep your trip as it is',
                onTap: () => answer(context, const BranchAsNewTrip()),
              ),
          ],
        ),
      ],
      actions: OverlayDialogActions.cancelOnly(
        cancelLabel: 'Cancel, save nothing',
        onCancel: () => context.goBack(),
      ),
    );
  }

  /// Where the journey and the trip meet.
  String _text() {
    final place = _placeOf(stitches.first);
    final trip = group.label ?? group.main.toName;
    if (_asPickedFirst) {
      return 'It ends close to where your trip to $trip does, and in time to '
          'go on from $place.';
    }
    if (_leaves) {
      return 'It leaves from $place, where your trip to $trip changes.';
    }
    return 'It ends at $place, in time to go on with your trip to $trip.';
  }

  OverlayRow _asPickedRow(BuildContext context) => OverlayRow.answer(
    leading: Icon(
      UiIcons.addToPlan,
      size: 20,
      color: AppColors.accentOf(context),
    ),
    title: _leaves
        ? 'Only from ${candidate.fromName}'
        : 'Only to ${candidate.toName}',
    subtitle: _leaves
        ? 'Plan $_letter starts there'
        : 'Plan $_letter ends there',
    onTap: () => answer(context, const BranchAsPicked()),
  );

  static String _letterOf(PlanStitch stitch) => stitch.plan.letter ?? 'A';

  static String _placeOf(PlanStitch stitch) =>
      (stitch.fit == PlanFit.branchesOff
          ? stitch.ride?.to.name
          : stitch.ride?.from.name) ??
      'the change';

  /// "ICE 597 09:32 · 22 min to change".
  static String _trainOf(PlanStitch stitch) => [
    if (stitch.ride case final ride?) timedNameOf(ride),
    '${formatDuration(stitch.gap.inSeconds)} to change',
  ].join(' · ');
}
