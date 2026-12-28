import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/readable_text_scaler.dart';
import '../../../theme/text_formats.dart';
import '../../../utils/duration_formatter.dart';
import '../../../utils/leg_helper.dart';

/// What is known about a ride beyond when and where, each under a label that
/// says what it is: a company's name alone means nothing to someone new to the
/// place (#198).
class RideFacts extends StatelessWidget {
  const RideFacts(this.ride, {super.key});

  final Leg ride;

  /// The labels' column, and the gap to the values.
  static const double _labelWidth = 88;
  static const double _gap = 8;

  /// Past this a line's name lists its stops, as some coaches' do, which the
  /// ride's own list does better.
  static const int _lineNameLimit = 60;

  static List<({String label, String value})> of(Leg ride) {
    final company = ride.agencyName?.trim() ?? '';
    final line = ride.routeLongName?.trim() ?? '';
    final saysMore =
        line.isNotEmpty &&
        line != ride.displayName &&
        line != ride.headsign &&
        line.length <= _lineNameLimit;
    final metres = ride.distance ?? 0;
    return [
      if (company.isNotEmpty) (label: 'Operated by', value: company),
      if (saysMore) (label: 'Line', value: line),
      (label: 'Vehicle', value: getTransitModeName(ride.mode)),
      if (metres > 0)
        (label: 'Distance', value: formatDistanceKm(metres, decimals: 1)),
      (
        label: 'Times',
        value: ride.realTime ? 'Live from the operator' : 'From the timetable',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 4,
    children: [
      for (final (:label, :value) in of(ride)) _fact(context, label, value),
    ],
  );

  Widget _fact(BuildContext context, String label, String value) {
    final isStacked = isTextLarge(context);
    return Semantics(
      label: '$label: $value',
      excludeSemantics: true,
      child: Flex(
        direction: isStacked ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: isStacked ? null : _labelWidth,
            child: Text(
              label,
              style: TextFormats.footnote.copyWith(color: AppColors.faint),
            ),
          ),
          if (!isStacked) const SizedBox(width: _gap),
          Flexible(
            child: Text(
              value,
              style: TextFormats.footnote.copyWith(color: AppColors.black),
            ),
          ),
        ],
      ),
    );
  }
}
