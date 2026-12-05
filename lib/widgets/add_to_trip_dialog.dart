import 'package:flutter/cupertino.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../models/saved_trip.dart';
import '../models/trip_group.dart';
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
}) => showCupertinoDialog<AddToTripChoice>(
  context: context,
  barrierDismissible: true,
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
    final faint = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w500,
      color: AppColors.black.withValues(alpha: 0.55),
    );
    return OverlayDialogCard(
      children: [
        OverlayDialogHeader(
          icon: LucideIcons.layers,
          title: 'Add to a saved trip?',
          subtitle: '$when looks like the same journey as:',
        ),
        const SizedBox(height: 12),
        for (final group in matches)
          _Choice(
            icon: LucideIcons.layers,
            title: group.label ?? group.main.toName,
            // What it would become on a line of its own, so it never
            // breaks across two.
            subtitle: '${_plansLine(group)}\nAdd as Plan ${_nextLetter(group)}',
            onTap: () => Navigator.of(context).pop(AddAsPlan(group.id)),
          ),
        _Choice(
          icon: LucideIcons.bookmarkPlus,
          title: 'A new trip',
          subtitle: 'For someone else, or another journey',
          onTap: () => Navigator.of(context).pop(const AddAsNewTrip()),
        ),
        const SizedBox(height: 8),
        Text(
          'Plans of one trip sit together in Saved trips.',
          textAlign: TextAlign.center,
          style: faint,
        ),
        const SizedBox(height: 4),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).pop(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Cancel, save nothing',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.accentOf(context),
              ),
            ),
          ),
        ),
      ],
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

/// One answer: a whole row commits it at once.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.black.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.hairline),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: AppColors.accentOf(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.black,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: AppColors.black.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
