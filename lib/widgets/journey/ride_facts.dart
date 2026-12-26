import 'package:flutter/widgets.dart';

import '../../models/itinerary.dart';
import '../../theme/app_colors.dart';
import '../../theme/readable_text_scaler.dart';
import '../../theme/text_formats.dart';
import '../../utils/leg_helper.dart';

/// PROTOTYPE, not used by any screen yet: what is known about a ride beyond
/// when and where, each under a label that says what it is (#198). A
/// company's name alone means nothing to someone new to the place.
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
    return [
      if (company.isNotEmpty) (label: 'Operated by', value: company),
      if (saysMore) (label: 'Line', value: line),
      (label: 'Vehicle', value: getTransitModeName(ride.mode)),
      (
        label: 'Times',
        value: ride.realTime ? 'Live from the operator' : 'From the timetable',
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final stacked = isTextLarge(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (:label, :value) in of(ride))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Semantics(
              label: '$label: $value',
              excludeSemantics: true,
              child: Flex(
                direction: stacked ? Axis.vertical : Axis.horizontal,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: stacked ? null : _labelWidth,
                    child: Text(
                      label,
                      style: TextFormats.footnote.copyWith(
                        color: AppColors.faint,
                      ),
                    ),
                  ),
                  if (!stacked) const SizedBox(width: _gap),
                  Flexible(
                    child: Text(
                      value,
                      style: TextFormats.footnote.copyWith(
                        color: AppColors.black,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
