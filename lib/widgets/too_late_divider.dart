import 'package:flutter/widgets.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';
import '../theme/ui_icons.dart';
import '../utils/time_utils.dart';

/// Between the trips of a search by arrival, where those start that get in
/// after the time asked to be there [by]: 'Too late for 09:00', and a rule
/// from it to the edge.
///
/// Built as the divider of a day is (`DateLabel.divider`), so the two can
/// follow each other.
class TooLateDivider extends StatelessWidget {
  const TooLateDivider({super.key, required this.by, required this.tz});

  final DateTime by;

  /// The time zone of where they get in.
  final String? tz;

  @override
  Widget build(BuildContext context) {
    final color = AppColors.tooLate;
    return Row(
      children: [
        Icon(UiIcons.tooLate, size: 14, color: color),
        const SizedBox(width: 6),
        Semantics(
          header: true,
          child: Text(
            'Too late for ${formatTime(by, tz: tz)}',
            style: TextFormats.footnote.copyWith(color: color),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Container(height: 1, color: color)),
      ],
    );
  }
}
