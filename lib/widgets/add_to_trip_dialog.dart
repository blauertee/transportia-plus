import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_edits.dart';
import 'overlay_dialog.dart';
import 'replace_plan.dart';

/// What the rider picked in [AddToTripDialog].
sealed class AddToTripChoice {
  const AddToTripChoice();
}

/// Save it as a plan of the trip [group].
class AddAsPlan extends AddToTripChoice {
  const AddAsPlan(this.group);
  final String group;
}

/// Save it in the place of [group]'s Plan A, which goes.
class ReplaceMainPlan extends AddToTripChoice {
  const ReplaceMainPlan(this.group);
  final TripGroup group;
}

/// Save it as a trip of its own: someone else's, or another journey.
class AddAsNewTrip extends AddToTripChoice {
  const AddAsNewTrip();
}

/// Asks where a save that looks like an already saved trip goes: as another
/// plan of one of [matches], in the place of its Plan A, or as a trip of its
/// own. Null when the rider
/// cancels, and then nothing is saved.
class AddToTripDialog extends StatelessWidget with Dialog<AddToTripChoice> {
  const AddToTripDialog({
    super.key,
    required this.candidate,
    required this.matches,
  });

  final SavedTrip candidate;
  final List<TripGroup> matches;

  @override
  String get routeLabel => 'Add to a saved trip?';

  @override
  Widget build(BuildContext context) {
    final departure = candidate.departureTime.toLocal();
    final when =
        '${formatRelativeDay(departure)} ${formatTime(departure)}'
        ' – ${formatTime(candidate.arrivalTime)}';
    final accent = AppColors.accentOf(context);
    Widget icon(IconData data) => Icon(data, size: 20, color: accent);
    return OverlayDialogCard(
      header: OverlayDialogHeader(
        icon: LucideIcons.layers,
        title: 'Add to a saved trip?',
        subtitle: when,
      ),
      body: [
        const OverlayDialogText(
          'It looks like the same journey as a trip you saved. Plans of '
          'one trip sit together in Saved trips.',
        ),
        OverlayRowGroup(
          rows: [
            for (final group in matches) ...[
              OverlayRow.answer(
                leading: icon(LucideIcons.layers),
                title: group.label ?? group.main.toName,
                subtitle: _plansLine(group),
                outcome: 'Add as Plan ${_nextLetter(group)}',
                onTap: () => answer(context, AddAsPlan(group.id)),
              ),
              replaceMainPlanRow(
                group,
                // Which trip's, when there are several to pick from.
                ofTrip: matches.length > 1,
                onTap: () => answer(context, ReplaceMainPlan(group)),
              ),
            ],
            OverlayRow.answer(
              leading: icon(LucideIcons.bookmarkPlus),
              title: 'A new trip',
              subtitle: 'For someone else, or another journey',
              onTap: () => answer(context, const AddAsNewTrip()),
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

  static String _plansLine(TripGroup group) {
    final departure = group.main.departureTime.toLocal();
    final when = '${formatRelativeDay(departure)} ${formatTime(departure)}';
    if (!group.hasPlans) return when;
    final letters = [for (final plan in group.plans) plan.letter].join(', ');
    return '$when · Plans $letters';
  }

  static String _nextLetter(TripGroup group) {
    if (!group.hasPlans) return 'B';
    return TripPlanEdits.nextLetter({
      for (final plan in group.plans) ?plan.letter,
    });
  }
}
