import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../theme/app_text.dart';
import '../../../theme/journey_metrics.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/journey_line.dart';
import '../../../utils/line_words.dart';
import 'line_columns.dart';
import 'line_row.dart';
import 'line_taps.dart';
import 'plan_sign.dart';

/// Where another plan carries on, right under what broke: its sign at the top
/// of its line, and what the change to it takes.
class WayOnRow extends StatelessWidget {
  const WayOnRow({
    super.key,
    required this.line,
    required this.step,
    required this.columns,
    required this.onTap,
  });

  final JourneyLine line;

  /// A step of [LineStepKind.goOn].
  final int step;
  final LineColumns columns;
  final ValueChanged<LineTap> onTap;

  @override
  Widget build(BuildContext context) {
    final letter = line.wayOn?.plan?.letter;
    final words = stretchWordsOf(line, step);
    final muted = AppText.bodyMuted;
    final here = line.steps[step];
    final opens = here.walk != null;
    final tap = LineTap(LineTapKind.change, step: step);
    final pieces = [
      if (words?.time case final time?)
        (time, here.staysSeated ? muted : AppText.body),
      if (words?.walk case final walk?) (walk, muted),
    ];
    final joined = [
      for (final (i, piece) in pieces.indexed) ...[
        if (i > 0) (', ', muted),
        piece,
      ],
    ];
    return LineRow(
      columns: columns,
      spoken: [
        letter == null ? 'Another way carries on' : 'Plan $letter carries on',
        ?words?.whole,
      ].join(', '),
      tap: opens ? tap : null,
      spokenTap: opens ? tap : null,
      spokenHint: 'see what you can do here',
      onSpokenTap: onTap,
      minHeight: JourneyMetrics.ring,
      middle: JourneyMetrics.ring / 2,
      bodyTop: math.max(0, (JourneyMetrics.ring - kLineNameHeight) / 2),
      marks: [
        (
          x: columns.wayOn,
          dy: 0,
          child: letter == null
              ? const WayRing()
              : PlanSign(letter, look: PlanSignLook.needed),
        ),
      ],
      body: joined.isEmpty
          ? const SizedBox.shrink()
          : opens
          ? TextWithIcon(joined, icon: UiIcons.next)
          : Text.rich(
              TextSpan(
                children: [
                  for (final (text, style) in joined)
                    TextSpan(text: text, style: style),
                ],
              ),
            ),
    );
  }
}
