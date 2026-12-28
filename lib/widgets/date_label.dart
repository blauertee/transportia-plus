import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../theme/app_colors.dart';
import '../theme/text_formats.dart';
import '../utils/time_utils.dart';

/// Which day the trips next to it are on: 'Mon 28 Dec', and both days for
/// one over midnight, when [end] says when it gets in.
class DateLabel extends StatelessWidget {
  const DateLabel(
    this.start, {
    super.key,
    required this.tz,
    this.end,
    this.endTz,
  }) : _isDivider = false;

  /// Between the trips of a list where another day starts: the date, and a
  /// rule from it to the edge.
  const DateLabel.divider(this.start, {super.key, required this.tz})
    : end = null,
      endTz = null,
      _isDivider = true;

  final DateTime start;

  /// The time zone of the place it starts at, and of where [end] is.
  final String? tz;
  final DateTime? end;
  final String? endTz;
  final bool _isDivider;

  @override
  Widget build(BuildContext context) {
    final date = Text(
      end == null
          ? formatDate(start, tz: tz)
          : formatDateRange(start, end!, startTz: tz, endTz: endTz),
      style: TextFormats.footnote.copyWith(
        color: AppColors.black.withValues(alpha: 0.8),
      ),
    );
    return Row(
      children: [
        Icon(
          UiIcons.date,
          size: 14,
          color: AppColors.black.withValues(alpha: 0.5),
        ),
        const SizedBox(width: 6),
        if (_isDivider) ...[
          Semantics(header: true, child: date),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: AppColors.hairline)),
        ] else
          Expanded(child: date),
      ],
    );
  }
}
