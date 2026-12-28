import 'package:flutter/widgets.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/text_formats.dart';
import '../../../theme/ui_icons.dart';
import '../../../utils/journey_colors.dart';
import '../../../utils/leg_notices.dart';
import 'clock_text.dart';

/// What an operator says about a ride or a place, in one quiet line: the worst
/// of [notices], and how many more there are. What a tap opens has them in
/// full. What matters most for the trip, a cancelled or a tight ride, is drawn.
class LineNotice extends StatelessWidget {
  const LineNotice(this.notices, {super.key});

  final List<LegNotice> notices;

  @override
  Widget build(BuildContext context) {
    final first = notices.first;
    final more = notices.length - 1;
    final ink = first.severity == NoticeSeverity.problem
        ? readableInk(kMissedChangeColor)
        : AppColors.muted;
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 4),
      child: Row(
        children: [
          Icon(
            switch (first.severity) {
              NoticeSeverity.problem => UiIcons.problem,
              NoticeSeverity.caution => UiIcons.warning,
              NoticeSeverity.info => UiIcons.info,
            },
            size: 15,
            color: ink,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              first.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextFormats.footnote.copyWith(color: ink),
            ),
          ),
          if (more > 0)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(
                '+$more',
                semanticsLabel: '$more more',
                style: TextFormats.footnote.copyWith(
                  color: AppColors.accentOf(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
