import '../models/itinerary.dart';
import 'itinerary_leg_utils.dart';

/// Walking pace for the walk a change physically takes: 4.2 km/h. The
/// planner's transfer time pads the walk with a safety margin; this is the
/// walk itself, the line under which a change is really lost.
const double kChangeWalkMetresPerMinute = 70;

/// A change whose live gap has shrunk below the planner's transfer time plus
/// this is at risk: still makeable, but only just.
const Duration kAtRiskSlack = Duration(minutes: 2);

/// Less than a minute is no time to change, also where that was the plan.
const Duration _kLeastGap = Duration(minutes: 1);

/// What live data says about one change.
enum ChangeState {
  /// Nothing to say: as planned, or nobody reporting.
  fine,

  /// Shorter than planned and tight: makeable, but only just.
  atRisk,

  /// Less time than the walk itself takes, or the onward ride has gone.
  likelyMissed,
}

/// One change between two services, seen from both sides.
///
/// A walk carries no real-time of its own, so whether a change still works can
/// only be answered by the ride arriving and the ride leaving. This holds that
/// pair, and only that.
class Changeover {
  const Changeover({required this.transfer, this.arriving, this.departing});

  /// The ride that gets you here. Null for [SettingOff], before any ride.
  final Leg? arriving;

  /// The walk across, which is what makes this a change rather than a stop.
  final Leg transfer;

  /// The ride that leaves. Null when the journey ends on this walk.
  final Leg? departing;

  /// The stop the change happens at.
  TransitPlace get place => transfer.from;

  String get placeName => transfer.fromName;

  /// When you really get here — the operator's figure where there is one.
  ///
  /// The arriving ride says so itself. The place the walk starts at says it
  /// too, as of when the walk was planned, and stands in where no ride is
  /// known; the walk's own start is padded, and says when to set off.
  DateTime? get arrivesAt =>
      arriving?.to.arrival ??
      arriving?.endTime ??
      transfer.from.arrival ??
      transfer.startTime;

  /// When the onward service really leaves.
  DateTime? get departsAt =>
      departing?.from.departure ?? departing?.startTime ?? transfer.endTime;

  /// Whether the onward service has left by [now].
  bool hasLeftBy(DateTime now) => departsAt?.isBefore(now) ?? false;

  /// What you have between getting here and it leaving.
  Duration? get gap {
    final from = arrivesAt;
    final to = departsAt;
    if (from == null || to == null) return null;
    return to.difference(from);
  }

  /// What the change costs you: the walk itself.
  Duration get needs => Duration(seconds: transfer.duration);

  /// True when an operator is reporting one of the two services, so the
  /// numbers above are observations rather than a timetable.
  bool get isLive =>
      (arriving?.realTime ?? false) || (departing?.realTime ?? false);

  /// The walk itself: its distance at [kChangeWalkMetresPerMinute], never
  /// more than [needs]. Without a distance, [needs] is all there is; a
  /// distance of 0 is a walk the planner did not route (it comes with
  /// minutes of transfer time), not the same platform. See
  /// docs/change-states.md.
  Duration get walk {
    final metres = transfer.distance;
    if (metres == null || metres <= 0) return needs;
    final walked = Duration(
      seconds: (metres / kChangeWalkMetresPerMinute * 60).round(),
    );
    return walked < needs ? walked : needs;
  }

  /// The gap the timetable planned: what "shorter than planned" is against.
  Duration? get plannedGap {
    final from =
        arriving?.scheduledEndTime ??
        transfer.from.scheduledArrival ??
        arriving?.endTime;
    final to =
        departing?.from.scheduledDeparture ??
        departing?.scheduledStartTime ??
        departing?.startTime;
    if (from == null || to == null) return null;
    return to.difference(from);
  }

  /// One verdict for the change, which its row and every notice share.
  ///
  /// Likely missed below the walk itself, not below the planner's padded
  /// transfer time: on a tight change the two are the planned gap, so the
  /// padded one would call every minute of delay a miss and leave no room
  /// for "at risk" on exactly the changes it is for.
  ///
  /// Gated on [isLive] deliberately. A planner never builds a change it cannot
  /// make, by planned or by live times (one joined in the app is kept only
  /// once `everyChangeFits` says so: asked for a journey whole, MOTIS checks
  /// nothing), so a negative gap can only come from real-time — and judging a
  /// purely scheduled itinerary would invent a problem, making every saved
  /// trip opened offline shout about a connection that is fine.
  ChangeState get state {
    if (!isLive) return ChangeState.fine;
    if (arriving == null || departing == null) return ChangeState.fine;
    final gap = this.gap;
    if (gap == null) return ChangeState.fine;
    if (gap < walk) return ChangeState.likelyMissed;
    // Said as "0 min to change", which is never fine.
    if (gap < _kLeastGap) return ChangeState.atRisk;
    final planned = plannedGap;
    final shrank = planned == null || gap < planned;
    if (shrank && gap < needs + kAtRiskSlack) return ChangeState.atRisk;
    return ChangeState.fine;
  }

  /// The change will likely not be made: the onward service leaves before
  /// the walk can be done.
  bool get isMissed => state == ChangeState.likelyMissed;

  /// The change got tight: makeable, but only just.
  bool get isAtRisk => state == ChangeState.atRisk;

  /// The change is at a mainline station and a train on one side of it has
  /// no platform there, so the walk between them was routed to a guess.
  ///
  /// At a small stop the walk is short whatever the platforms. At a station
  /// a regional or longer train calls at it can be most of the change, and
  /// without both ends the planner's route and time for it are an estimate.
  /// Only trains are asked for a platform: a tram or bus on the other side
  /// usually has none in the feed, and not knowing it is no news.
  bool get platformUnknown {
    final sides = [
      if (arriving case final ride?) (ride, _arrivalPlatform),
      if (departing case final ride?) (ride, _departurePlatform),
    ];
    final atMainlineStation = sides.any(
      (side) => _modeOf(side.$1)?.isRegionalOrLongerRail ?? false,
    );
    if (!atMainlineStation) return false;
    return sides.any(
      (side) => (_modeOf(side.$1)?.isTrain ?? false) && side.$2 == null,
    );
  }

  /// Where the arriving train stops. The walk starts from the same place, so
  /// its platform stands in where the train's own is missing.
  String? get _arrivalPlatform => _firstPlatform([
    arriving?.to.track,
    arriving?.to.scheduledTrack,
    transfer.from.track,
    transfer.from.scheduledTrack,
  ]);

  /// Where the departing train leaves from, or failing that where the walk
  /// ends.
  String? get _departurePlatform => _firstPlatform([
    departing?.from.track,
    departing?.from.scheduledTrack,
    transfer.to.track,
    transfer.to.scheduledTrack,
  ]);

  static String? _firstPlatform(List<String?> candidates) {
    for (final candidate in candidates) {
      final trimmed = candidate?.trim();
      if (trimmed != null && trimmed.isNotEmpty) return trimmed;
    }
    return null;
  }

  static TransitMode? _modeOf(Leg leg) => TransitMode.fromWire(leg.mode);
}

/// The way to a journey's first service, a change from no ride,
/// judged by its own rule. The app doesn't know when the rider leaves: it takes
/// it that they set off as planned.
///
/// The planner moves this way with the service, so its time only gets short
/// where the server was asked for the rides alone, and that service now leaves
/// earlier.
class SettingOff extends Changeover {
  const SettingOff._({required super.transfer, required Leg super.departing});

  /// That of a journey of [legs] at [now]. Null before the rider is to set
  /// off, as they can still leave sooner; where the journey starts with a
  /// service, or nobody reports on that; and where a change leads to it, which
  /// is judged as every other.
  static SettingOff? of(List<Leg> legs, {required DateTime now}) {
    if (legs.isEmpty || now.isBefore(legs.first.startTime)) return null;
    final at = legs.indexWhere((leg) => !leg.isStreet);
    if (at <= 0 || !legs[at].realTime) return null;
    final way = legs[at - 1];
    // On foot from where the rider's own bike, or a shared one, is left.
    final isChange =
        !way.isOnWheels &&
        changeoversOf(
          buildDisplayLegs(legs),
        ).any((change) => identical(change.transfer, way));
    return isChange ? null : SettingOff._(transfer: way, departing: legs[at]);
  }

  Leg get _service => departing!;

  /// The stop the service leaves from.
  @override
  TransitPlace get place => _service.from;

  @override
  String get placeName => _service.fromName;

  /// When the walk there starts; a bike has got there.
  @override
  DateTime get arrivesAt => transfer.isOnWheels
      ? transfer.to.arrival ?? transfer.endTime
      : transfer.startTime;

  @override
  DateTime get departsAt => _service.startTime;

  @override
  Duration get needs => transfer.isOnWheels ? Duration.zero : super.needs;

  /// When the rider is at the stop.
  DateTime get thereAt => arrivesAt.add(walk);

  @override
  ChangeState get state {
    final gap = departsAt.difference(arrivesAt);
    if (gap < walk) return ChangeState.likelyMissed;
    if (gap < needs) return ChangeState.atRisk;
    return ChangeState.fine;
  }
}

/// Every change in a journey, in the order they are travelled.
///
/// Reads [buildDisplayLegs]' own verdict on what counts as a change — any
/// street leg with a ride on either side — so the warning and the row it
/// points at can never disagree about which legs those are.
List<Changeover> changeoversOf(List<DisplayLegInfo> displayLegs) {
  final changes = <Changeover>[];
  for (var i = 0; i < displayLegs.length; i++) {
    final entry = displayLegs[i];
    if (!entry.isTransfer) continue;
    changes.add(
      Changeover(
        transfer: entry.leg,
        arriving: i > 0 ? displayLegs[i - 1].leg : null,
        departing: i + 1 < displayLegs.length ? displayLegs[i + 1].leg : null,
      ),
    );
  }
  return changes;
}
