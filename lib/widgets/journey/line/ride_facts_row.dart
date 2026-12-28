import 'package:flutter/widgets.dart';

import '../../../models/itinerary.dart';
import '../../gtfs_fields_row.dart';
import 'line_columns.dart';
import 'line_row.dart';
import 'line_taps.dart';
import 'ride_facts.dart';

/// Under the stops of an open ride: what is known about it, and the way to its
/// whole trip.
class RideFactsRow extends StatelessWidget {
  const RideFactsRow({
    super.key,
    required this.ride,
    required this.columns,
    required this.onConnectionInfo,
  });

  final Leg ride;
  final LineColumns columns;

  /// Null for a ride that has no trip to look up.
  final VoidCallback? onConnectionInfo;

  @override
  Widget build(BuildContext context) => LineRow(
    columns: columns,
    body: Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RideFacts(ride),
          GtfsFieldsRow(
            fields: {
              'trip': ride.tripId,
              'from stop': ride.fromStopId,
              'to stop': ride.toStopId,
            },
          ),
          if (onConnectionInfo case final onTap?)
            Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Container(
                  constraints: const BoxConstraints(minHeight: kLineTarget),
                  alignment: Alignment.centerLeft,
                  child: const LineLink('Connection info'),
                ),
              ),
            )
          else
            const SizedBox(height: 12),
        ],
      ),
    ),
  );
}
