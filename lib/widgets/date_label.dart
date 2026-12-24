import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../theme/app_colors.dart';
import '../theme/text_formats.dart';
import '../utils/time_utils.dart';

/// Which day the trips next to it are on: 'Mon 28 Dec', and both days for
/// one over midnight, when [end] says when it gets in.
class DateLabel extends StatelessWidget {
  const DateLabel(this.start, {super.key, this.end});

  final DateTime start;
  final DateTime? end;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          LucideIcons.calendar,
          size: 14,
          color: AppColors.black.withValues(alpha: 0.5),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            formatDateRange(start, end ?? start),
            style: TextFormats.footnote.copyWith(
              color: AppColors.black.withValues(alpha: 0.8),
            ),
          ),
        ),
      ],
    );
  }
}
