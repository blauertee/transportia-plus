import '../models/itinerary.dart';
import 'changeover.dart';
import 'itinerary_leg_utils.dart';
import 'journey_graph.dart' show GraphRide;
import 'still_works.dart';
import 'trip_ways.dart';

/// What live data says is wrong with a journey, for whatever draws it as bars:
/// its card on Saved trips and its column of the Mesh.
class JourneyTrouble {
  const JourneyTrouble._({
    this.broken,
    this.tight = const [],
    this.missed,
    this.caught = const {},
    this.lost = const {},
    this.isArrivalLost = false,
  });

  /// Nothing, as of a journey that is over: what the last check warned of no
  /// longer matters then.
  static const none = JourneyTrouble._();

  /// [itinerary]'s at [now], whose rider gets a ride of [takenAnyway], and those
  /// before it, whatever the times say. Once it breaks, [instead] is the way that
  /// still gets in soonest: where that comes back on to this journey, the rest of
  /// it holds.
  factory JourneyTrouble.of(
    Itinerary itinerary, {
    required DateTime now,
    Set<String> takenAnyway = const {},
    WorkingWay? instead,
  }) {
    final legs = itinerary.legs;
    final broken = PlanBreak.of(itinerary, now: now, takenAnyway: takenAnyway);
    final nobodyGets = broken?.cancelled ?? broken?.change?.departing;
    final brokenAt = nobodyGets == null
        ? legs.length
        : legs.indexOf(nobodyGets);
    int boards(Changeover change) => legs.indexOf(change.departing!);
    final changes = [
      ?SettingOff.of(legs, now: now),
      ...changeoversOf(buildDisplayLegs(legs)),
    ];
    final caught = [
      for (final change in changes)
        if (change.isMissed && boards(change) < brokenAt) change.departing!,
    ];
    // As the itinerary shows it: the last change missed is the one it breaks
    // at, also where the rider goes on all the same.
    final missed =
        broken?.change?.departing ??
        (broken == null ? caught.lastOrNull : null);
    final holds = instead?.keepsArrivalOf(itinerary) ?? false;
    return JourneyTrouble._(
      broken: broken,
      tight: [
        for (final change in changes)
          if (change.isAtRisk && boards(change) < brokenAt) change,
      ],
      missed: missed,
      caught: {...caught}..remove(missed),
      lost: {
        // A cancelled ride is red of itself, not faint.
        for (final leg in legs.skip(
          broken?.cancelled == null ? brokenAt : brokenAt + 1,
        ))
          if (!holds || !_isKept(instead!.way, leg)) leg,
      },
      isArrivalLost: broken != null && !holds,
    );
  }

  /// Where it breaks; null while it still works.
  final PlanBreak? broken;

  /// The changes on the way there is that are makeable, but only just; the way
  /// to the first ride too.
  final List<Changeover> tight;

  /// The ride the change to is likely missed, also where the rider goes on past
  /// it all the same.
  final Leg? missed;

  /// The rides before that the rider gets though the times say they miss them:
  /// drawn as tight.
  final Set<Leg> caught;

  /// What nobody gets to any more.
  final Set<Leg> lost;

  /// Whether it no longer gets in when it says.
  final bool isArrivalLost;

  /// The worst of it in a sentence; null when all is well.
  String? inWords({required DateTime now}) => switch (broken) {
    final broken? => breakMessage(broken, now: now),
    null => switch (tight.firstOrNull) {
      final change? => atRiskMessage(change),
      null => null,
    },
  };

  /// Whether [way] takes [leg] of the journey too: its train, or the walk after.
  static bool _isKept(TripWay way, Leg leg) => leg.isRide
      ? way.rides.any(
          (ride) => GraphRide.trainOf(ride) == GraphRide.trainOf(leg),
        )
      : way.itinerary.legs.any(
          (other) =>
              !other.isRide &&
              other.startTime.isAtSameMomentAs(leg.startTime) &&
              other.endTime.isAtSameMomentAs(leg.endTime),
        );
}
