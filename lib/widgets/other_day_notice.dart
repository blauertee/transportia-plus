import 'package:flutter/widgets.dart';

import '../theme/ui_icons.dart';
import '../models/time_selection.dart';
import '../utils/other_day.dart';
import '../utils/time_utils.dart';
import 'warning_notice.dart';

/// Over results that are all for another day than the one [asked] for: that
/// there is nothing on that day, and which day these are for.
class OtherDayNotice extends StatelessWidget {
  const OtherDayNotice({
    super.key,
    required this.asked,
    required this.nearest,
    required this.tz,
    this.things = 'trips',
  });

  final TimeSelection asked;

  /// The time zone of where that time counts, and [nearest] is.
  final String? tz;

  /// The result nearest to what was asked, see [nearestOnOtherDay]; null
  /// when there are no results at all.
  final DateTime? nearest;

  /// What was searched for: "trips", "departures".
  final String things;

  @override
  Widget build(BuildContext context) {
    return WarningNotice(
      icon: UiIcons.otherDay,
      title: nothingOnDayText(asked, tz: tz, things: things),
      body: switch (nearest) {
        null => null,
        final nearest when asked.isArriveBy =>
          'These results are for another day: the last $things before then '
              'arrive on ${formatDate(nearest, tz: tz)}.',
        final nearest =>
          'These results are for another day: the next $things leave on '
              '${formatDate(nearest, tz: tz)}.',
      },
    );
  }
}
