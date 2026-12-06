import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../theme/app_colors.dart';
import '../utils/time_utils.dart';
import '../utils/trip_plan_edits.dart';
import 'overlay_dialog.dart';

/// What the rider picked in [showAddToTripDialog].
sealed class AddToTripChoice {
  const AddToTripChoice();
}

/// Save it as a plan of the trip [group].
class AddAsPlan extends AddToTripChoice {
  const AddAsPlan(this.group);
  final String group;
}

/// Save it as a trip of its own: someone else's, or another journey.
class AddAsNewTrip extends AddToTripChoice {
  const AddAsNewTrip();
}

/// Asks where a save that looks like an already saved trip goes: as another
/// plan of one of [matches], or as a trip of its own. Null when the rider
/// cancels, and then nothing is saved.
Future<AddToTripChoice?> showAddToTripDialog(
  BuildContext context, {
  required SavedTrip candidate,
  required List<TripGroup> matches,
}) => context.openDialog<AddToTripChoice>(
  label: 'Add to a saved trip?',
  builder: (_) => _AddToTripDialog(candidate: candidate, matches: matches),
);

class _AddToTripDialog extends StatelessWidget {
  const _AddToTripDialog({required this.candidate, required this.matches});

  final SavedTrip candidate;
  final List<TripGroup> matches;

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
            for (final group in matches)
              OverlayRow.answer(
                leading: icon(LucideIcons.layers),
                title: group.label ?? group.main.toName,
                subtitle: _plansLine(group),
                outcome: 'Add as Plan ${_nextLetter(group)}',
                onTap: () => Navigator.of(context).pop(AddAsPlan(group.id)),
              ),
            OverlayRow.answer(
              leading: icon(LucideIcons.bookmarkPlus),
              title: 'A new trip',
              subtitle: 'For someone else, or another journey',
              onTap: () => Navigator.of(context).pop(const AddAsNewTrip()),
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
