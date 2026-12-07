import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../utils/duration_formatter.dart';
import '../utils/time_utils.dart';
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
            'It goes on from where your trip to $trip ends. Every plan '
            'can go on to $place, or just one of them.';
      case (false, true):
        title = 'Start plans from $place?';
        text =
            'It gets to where your trip to $trip starts. Every plan '
            'can start from $place, or just one of them.';
      case (true, false):
        title = 'Extend trip to $place?';
        text =
            'It goes on from where your trip to $trip ends, so it can '
            'go on to $place.';
      case (false, false):
        title = 'Start trip from $place?';
        text =
            'It gets to where your trip to $trip starts, so it can '
            'start from $place.';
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
                title: 'All ${group.plans.length} plans',
                subtitle: _onward
                    ? 'Each finds its way on, shown side by side'
                    : 'Each finds its way there, shown side by side',
                onTap: () => Navigator.of(context).pop(const ExtendAllPlans()),
              ),
            for (final stitch in extending)
              OverlayRow.answer(
                leading: several
                    ? PlanLetterTag(letter: stitch.plan.letter ?? '', size: 20)
                    : Icon(LucideIcons.route, size: 20, color: accent),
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
