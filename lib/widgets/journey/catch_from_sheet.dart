import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../models/itinerary.dart';
import '../../navigation/routes.dart';
import '../../utils/journey_starts.dart';
import '../../utils/station_names.dart';
import '../../utils/time_utils.dart';
import '../sheet_option.dart';

/// One place a ride can be caught from, as [CatchFromSheet] offers it.
class CatchFrom {
  const CatchFrom(this.start, {required this.name, required this.note});

  final JourneyStart start;

  /// What the place is called.
  final String name;

  /// Which of the journeys shown start there.
  final String note;
}

/// Where to look for ways to [ride] from, when the journeys shown start
/// from more than one place: it answers with the start picked.
class CatchFromSheet extends StatelessWidget with Sheet<CatchFrom> {
  const CatchFromSheet({super.key, required this.ride, required this.starts});

  final Leg ride;

  /// The first is the focused journey's own start.
  final List<CatchFrom> starts;

  @override
  String get routeLabel => 'Catch from';

  @override
  Widget build(BuildContext context) {
    return ActionSheetCard(
      leading: SheetLineBadge(ride),
      title: 'From where?',
      subtitle:
          'Ways to catch it at ${formatTime(ride.startTime)}, '
          '${shortStationName(ride.from.name)}',
      options: [
        for (final from in starts)
          SheetOption(
            icon: LucideIcons.mapPin,
            title: from.name,
            subtitle: from.note,
            onTap: () => answer(context, from),
          ),
      ],
    );
  }
}
