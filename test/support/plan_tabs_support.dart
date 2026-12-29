import 'package:transportia/models/itinerary.dart';
import 'package:transportia/utils/plan_names.dart';
import 'package:transportia/widgets/journey/plan_tabs.dart';

import 'trip_ways_fixture.dart';

/// [journeys] as the tabs of one trip, the [open]th on screen.
PlanTabs planTabsOf(List<Itinerary> journeys, {int open = 0}) {
  final names = planNames(journeys);
  return PlanTabs(
    tabs: [
      for (final (i, plan) in plansOf(journeys).indexed)
        PlanTab(plan: plan, name: names[i]!, journey: journeys[i]),
    ],
    open: open,
    onOpen: (_) {},
    onHold: (_) {},
    onSave: () {},
  );
}
