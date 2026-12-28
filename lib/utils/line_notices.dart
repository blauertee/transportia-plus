import '../models/itinerary.dart';
import 'journey_line.dart';
import 'leg_notices.dart';

/// What the itinerary says in words about [ride]. That it is cancelled is
/// drawn.
List<LegNotice> rideNotices(Leg ride) =>
    legNotices(ride).skip(ride.cancelled ? 1 : 0).toList();

/// What it says about the walk from the place at [step] and the places that
/// joins: not that the change is tight or missed, which is drawn, and nothing a
/// ride beside it says already.
List<LegNotice> placeNotices(JourneyLine line, int step) {
  final here = line.steps[step];
  // At a place another way leaves from, that one's walk is the one to know.
  final isWalked = here.kind != LineStepKind.finish && step != line.fork;
  final walk = isWalked ? here.walk : null;
  if (walk == null) return const [];
  final next = line.rideAfter(step);
  final said = {
    for (final ride in [
      ?here.arriving,
      if (next != null) line.steps[next].ride!,
    ])
      for (final notice in legNotices(ride)) notice.title,
  };
  return [
    for (final notice in legNotices(walk))
      if (!said.contains(notice.title)) notice,
  ];
}

/// Everything [line] says in words, for a count that matches what is there.
List<LegNotice> lineNotices(JourneyLine line) => [
  for (final (i, step) in line.steps.indexed)
    if (step.ride case final ride?)
      ...rideNotices(ride)
    else
      ...placeNotices(line, i),
];
