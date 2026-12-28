import 'package:flutter/cupertino.dart';

import '../theme/ui_icons.dart';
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
        icon: UiIcons.extendTrip,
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
enum BranchTripChoice {
  /// Another plan of the trip: this journey, just as it is.
  asPicked,

  /// Another plan of the trip: the plan up to the change, then this, or
  /// this and then the plan.
  join,

  /// In the place of the trip, which goes: what the first row would add, so
  /// this journey as it is where it only ends near a change, else joined.
  replaceTrip,

  /// A trip of its own.
  newTrip,
}

/// Asks whether a journey leaving a change of [stitch]'s plan while it is
/// under way (or getting to one after it left) becomes another plan of
/// [group]: that plan up to the change, then the journey. Where it
/// [canReplace] the trip, it may take its place instead. Asked, not
/// assumed: the journey may go somewhere else entirely. Where it [worksAlone],
/// adding it just as it is is offered too: first where it comes from
/// elsewhere, second where it leaves from the change, which the rider has to
/// get to. Null when the rider cancels, and then nothing is saved.
class BranchTripDialog extends StatelessWidget with Dialog<BranchTripChoice> {
  const BranchTripDialog({
    super.key,
    required this.candidate,
    required this.group,
    required this.stitch,
    required this.canReplace,
    this.worksAlone = false,
  });

  final SavedTrip candidate;
  final TripGroup group;
  final PlanStitch stitch;

  /// Whether the journey gets to the trip's destination by itself: see
  /// [isAnotherWay].
  final bool worksAlone;

  /// Whether adding it as it is comes before joining it.
  bool get _asPickedFirst => worksAlone && stitch.fit == PlanFit.joinsIn;

  /// Whether taking the trip's place is offered: see [replaceableTrip].
  final bool canReplace;

  @override
  String get routeLabel => 'Add as another plan?';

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
    final text = _asPickedFirst
        ? 'It ends close to where your trip to $trip does. You can add it '
              'as you picked it, or take $plan on from $place.'
        : off
        ? 'It leaves from $place, where $plan of your trip to $trip '
              'changes. As Plan $letter, it takes $plan up to there, then '
              'goes on to ${candidate.toName}.'
        : 'It gets to $place in time for $plan of your trip to $trip. '
              'As Plan $letter, it comes from ${candidate.fromName}, then '
              'takes $plan on from there.';
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: UiIcons.backup,
        turnIcon: true,
        title: 'Add as Plan $letter?',
        subtitle:
            '${formatRelativeDay(departure)} ${formatTime(departure)}'
            ' – ${formatTime(candidate.arrivalTime)}',
      ),
      body: [
        OverlayDialogText(text),
        OverlayRowGroup(
          rows: [
            if (_asPickedFirst)
              OverlayRow.answer(
                leading: PlanLetterTag(letter: letter, size: 20),
                title: 'Add as Plan $letter',
                subtitle: 'As you picked it, to ${candidate.toName}',
                onTap: () => answer(context, BranchTripChoice.asPicked),
              ),
            OverlayRow.answer(
              leading: _asPickedFirst
                  ? Icon(UiIcons.addToPlan, size: 20, color: accent)
                  : PlanLetterTag(letter: letter, size: 20),
              title: _asPickedFirst ? 'Join with $plan' : 'Add as Plan $letter',
              subtitle: off
                  ? 'With $plan up to $place'
                  : 'Then $plan on from $place',
              onTap: () => answer(context, BranchTripChoice.join),
            ),
            if (worksAlone && !_asPickedFirst)
              OverlayRow.answer(
                leading: Icon(UiIcons.addToPlan, size: 20, color: accent),
                title: 'Add without $plan',
                subtitle: 'As you picked it, from ${candidate.fromName}',
                onTap: () => answer(context, BranchTripChoice.asPicked),
              ),
            if (canReplace)
              replaceTripRow(
                context,
                group,
                onTap: () => answer(context, BranchTripChoice.replaceTrip),
              ),
            OverlayRow.answer(
              leading: Icon(UiIcons.newTrip, size: 20, color: accent),
              title: 'A new trip',
              subtitle: 'Keep your trip as it is',
              onTap: () => answer(context, BranchTripChoice.newTrip),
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
}
