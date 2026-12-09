import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../theme/app_colors.dart';
import '../../utils/journey_colors.dart';
import '../../utils/still_works.dart';

/// On the day, what a trip's plans mean for the one on screen, in a
/// sentence: when it breaks, which others still work ("Plans B and C still
/// work."); when a change is at risk, the plan that takes over if it is
/// missed. Where and when each is boarded is on its branch card in the
/// timeline, and the switcher above opens it. Facts from live data only:
/// the rider knows where they are, the app doesn't guess.
class TripDayNotice extends StatelessWidget {
  /// The plan breaks: [working] lists the plans that still work, and
  /// [recovery] is the way out when none does or the rider wants another.
  const TripDayNotice.broken({
    super.key,
    required this.message,
    required List<WorkingPlan> this.working,
    required this.recovery,
  }) : atRisk = false,
       ifMissed = null;

  /// A change is at risk; [ifMissed] is the plan that parts there, if any.
  const TripDayNotice.atRisk({
    super.key,
    required this.message,
    required this.ifMissed,
  }) : atRisk = true,
       working = null,
       recovery = null;

  final String message;
  final bool atRisk;
  final List<WorkingPlan>? working;
  final WorkingPlan? ifMissed;

  /// The link under a broken plan's notice: its words and what it does.
  final ({String label, VoidCallback onTap})? recovery;

  /// What the other plans do about it, after [message].
  String get _sentence {
    final working = this.working;
    final ifMissed = this.ifMissed;
    if (ifMissed != null) {
      return '$message If you miss it, Plan ${ifMissed.plan.letter ?? ''} '
          'takes over.';
    }
    if (working == null) return message;
    if (working.isEmpty) return '$message None of the other plans still works.';
    final letters = [for (final option in working) option.plan.letter ?? '']
      ..sort();
    if (letters.length == 1)
      return '$message Plan ${letters.single} still works.';
    final last = letters.removeLast();
    return '$message Plans ${letters.join(', ')} and $last still work.';
  }

  @override
  Widget build(BuildContext context) {
    final tint = atRisk ? AppColors.alertIcon : kMissedChangeColor;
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
                  _sentence,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.black.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ],
          ),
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
