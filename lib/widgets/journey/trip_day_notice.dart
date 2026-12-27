import 'package:flutter/widgets.dart';

import '../../models/trip_group.dart';
import '../../theme/ui_icons.dart';
import '../../theme/app_colors.dart';
import '../../utils/journey_colors.dart';
import '../../utils/still_works.dart';
import '../../theme/text_formats.dart';

/// On the day, what a trip's plans mean for the one on screen, in a
/// sentence: when it breaks, which others still work ("Plans B and C still
/// work."), and from where one that can't be taken whole does; when a change
/// is at risk, the plan that takes over if it is missed. Where and when each
/// is boarded is on its branch card in the timeline, and the switcher above
/// opens it. Facts from live data only: the rider knows where they are, the
/// app doesn't guess.
class TripDayNotice extends StatelessWidget {
  /// The plan breaks: [working] lists the plans that still work, and
  /// [recovery] is the way out when none does or the rider wants another.
  const TripDayNotice.broken({
    super.key,
    required this.message,
    required List<WorkingPlan> this.working,
    required this.recovery,
    this.stillMade,
  }) : atRisk = false,
       ifMissed = null;

  /// A change is at risk; [ifMissed] is the plan that parts there, if any.
  const TripDayNotice.atRisk({
    super.key,
    required this.message,
    required this.ifMissed,
  }) : atRisk = true,
       working = null,
       stillMade = null,
       recovery = null;

  final String message;
  final bool atRisk;
  final List<WorkingPlan>? working;
  final WorkingPlan? ifMissed;

  /// The sooner arrival several plans together still make than any of them
  /// alone, in a sentence ([stillMadeMessage]).
  final String? stillMade;

  /// The link under a broken plan's notice: its words and what it does.
  final ({String label, VoidCallback onTap})? recovery;

  String get _sentence {
    final stillMade = this.stillMade;
    if (stillMade == null) return _whatPlansDo;
    // No other plan works alone, but not all is lost.
    if (working?.isEmpty ?? true) return '$message $stillMade';
    return '$_whatPlansDo $stillMade';
  }

  /// What the other plans do about it, after [message].
  String get _whatPlansDo {
    final working = this.working;
    final ifMissed = this.ifMissed;
    if (ifMissed != null) {
      return '$message If you miss it, Plan ${ifMissed.plan.letter ?? ''} '
          'takes over.';
    }
    if (working == null) return message;
    if (working.isEmpty) return '$message None of the other plans still works.';
    if (working.length == 1) {
      final option = working.single;
      final from = switch (option.onlyFrom) {
        final place? => ' from ${place.boardingName}',
        null => '',
      };
      return '$message Plan ${option.plan.letter ?? ''} still works$from.';
    }
    final byLetter = working.toList()
      ..sort((a, b) => TripGroup.compareLetters(a.plan, b.plan));
    final names = [
      for (final option in byLetter)
        switch (option.onlyFrom) {
          final place? =>
            '${option.plan.letter ?? ''} (from ${place.boardingName})',
          null => option.plan.letter ?? '',
        },
    ];
    final last = names.removeLast();
    return '$message Plans ${names.join(', ')} and $last still work.';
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
                atRisk ? UiIcons.warning : UiIcons.problem,
                size: 18,
                color: tint,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _sentence,
                  style: TextFormats.footnote.copyWith(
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
                  style: TextFormats.body.copyWith(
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
