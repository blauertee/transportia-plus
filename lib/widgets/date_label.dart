import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';
import '../utils/time_utils.dart';

/// Which day the trips next to it are on: 'Mon 28 Dec', and both days for
/// one over midnight, when [end] says when it gets in.
class DateLabel extends StatelessWidget {
  const DateLabel(this.start, {super.key, this.end}) : _isDivider = false;

  /// Between the trips of a list where another day starts: the date, and a
  /// rule from it to the edge.
  const DateLabel.divider(this.start, {super.key})
    : end = null,
      _isDivider = true;

  final DateTime start;
  final DateTime? end;
  final bool _isDivider;

  @override
  Widget build(BuildContext context) {
    final date = Text(
      formatDateRange(start, end ?? start),
      style: TextFormats.footnote.copyWith(
        color: AppColors.black.withValues(alpha: 0.8),
      ),
    );
    return Row(
      children: [
        Icon(
          LucideIcons.calendar,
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
