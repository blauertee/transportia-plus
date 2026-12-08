import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/itinerary.dart';
import '../../models/saved_trip.dart';
import '../../theme/app_colors.dart';
import '../../utils/color_utils.dart';
import '../../utils/journey_colors.dart';
import '../../utils/still_works.dart';
import '../../utils/time_utils.dart';
import '../plan_letter_tag.dart';
import '../route_badge_pill.dart';

/// On the day, what a trip's plans mean for the one on screen: when it
/// breaks, which others still work and where each can be boarded; when a
/// change is at risk, the plan that takes over if it is missed. Facts from
/// live data only: the rider knows where they are, the app doesn't guess.
class TripDayNotice extends StatelessWidget {
  /// The plan breaks: [working] lists the plans that still work, and
  /// [recovery] is the way out when none does or the rider wants another.
  const TripDayNotice.broken({
    super.key,
    required this.message,
    required List<WorkingPlan> this.working,
    required this.onOpenPlan,
    required this.recovery,
  }) : atRisk = false,
       ifMissed = null;

  /// A change is at risk; [ifMissed] is the plan that parts there, if any.
  const TripDayNotice.atRisk({
    super.key,
    required this.message,
    required this.ifMissed,
    required this.onOpenPlan,
  }) : atRisk = true,
       working = null,
       recovery = null;

  final String message;
  final bool atRisk;
  final List<WorkingPlan>? working;
  final WorkingPlan? ifMissed;
  final ValueChanged<SavedTrip> onOpenPlan;

  /// The link under a broken plan's list: its words and what it does.
  final ({String label, VoidCallback onTap})? recovery;

  @override
  Widget build(BuildContext context) {
    final tint = atRisk ? AppColors.alertIcon : kMissedChangeColor;
    final working = this.working;
    final ifMissed = this.ifMissed;
    final recovery = this.recovery;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                atRisk ? LucideIcons.triangleAlert : LucideIcons.octagonAlert,
                size: 18,
                color: tint,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  working == null
                      ? message
                      : working.isEmpty
                      ? '$message None of the other plans still works.'
                      : working.length == 1
                      ? '$message This still works:'
                      : '$message These still work:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
          if (ifMissed != null) ...[
            const SizedBox(height: 8),
            _PlanOption(
              option: ifMissed,
              lead: 'If you miss it',
              onTap: () => onOpenPlan(ifMissed.plan),
            ),
          ],
          for (final option in working ?? const <WorkingPlan>[]) ...[
            const SizedBox(height: 8),
            _PlanOption(option: option, onTap: () => onOpenPlan(option.plan)),
          ],
          if (recovery != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: recovery.onTap,
              child: Padding(
                padding: const EdgeInsets.only(top: 12, left: 4, bottom: 2),
                child: Text(
                  '${recovery.label} ›',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accentOf(context),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One plan that still works: its letter, the ride boarded, and every place
/// it can be boarded, then when it gets in.
class _PlanOption extends StatelessWidget {
  const _PlanOption({required this.option, required this.onTap, this.lead});

  final WorkingPlan option;
  final VoidCallback onTap;
  final String? lead;

  @override
  Widget build(BuildContext context) {
    final places = option.places;
    final ride = places.first.ride;
    final text =
        '${boardingText(places.first)} · '
        'arr ${formatTime(option.plan.arrivalTime)}';
    // Other places to board it on a quieter line, worded as the card words
    // them.
    final also = alsoBoardedText(option);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Semantics(
        button: true,
        label:
            'Plan ${option.plan.letter}: $text${also == null ? '' : ', $also'}',
        excludeSemantics: true,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              PlanLetterTag(letter: option.plan.letter ?? '', size: 20),
              const SizedBox(width: 8),
              if (lead != null) ...[
                Text(
                  lead!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black.withValues(alpha: 0.75),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (ride.displayName?.isNotEmpty ?? false) ...[
                _badge(context, ride),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.black.withValues(alpha: 0.8),
                      ),
                    ),
                    if (also != null)
                      Text(
                        also,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.black.withValues(alpha: 0.55),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _badge(BuildContext context, Leg leg) {
    final routeColor = lineColor(leg.routeColor);
    return RouteBadgePill(
      label: leg.displayName!,
      background: routeColor ?? AppColors.accentOf(context),
      foreground: routeColor == null
          ? AppColors.solidWhite
          : onLineColor(routeColor, leg.routeTextColor),
    );
  }
}
