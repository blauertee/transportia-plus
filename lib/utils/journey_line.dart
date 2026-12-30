import 'dart:math' as math;

import '../models/itinerary.dart';
import 'changeover.dart';
import 'duration_formatter.dart';
import 'itinerary_leg_utils.dart';
import 'journey_graph.dart' show GraphRide;
import 'journey_progress.dart';
import 'one_train.dart' show getOffTogether;
import 'reported_time.dart';
import 'still_works.dart';
import 'street_ride.dart';
import 'told_tracks.dart';
import 'walk_target.dart';
import 'way_on.dart';

/// What a ring on the itinerary's line stands for: one thing to do.
enum LineStepKind {
  /// Where the trip starts, and the walk to the first ride.
  setOff,

  /// Where the next ride leaves, when that is another place than the one the
  /// rider is at: right above that ride, with nothing between the two.
  board,

  /// Get on: a service, or a bike, a car, a scooter.
  ride,

  /// Get off, and to the next ride.
  change,

  /// Get off, and on foot from there: to the end, or to a stopover.
  walk,

  /// There.
  finish,

  /// The journey breaks, and another plan carries on: the way to its first
  /// ride, from the place it is taken at.
  goOn,
}

/// What a step is to the journey shown.
enum LinePart {
  /// The way there is.
  told,

  /// Nobody gets to it any more, and it is folded away.
  lost,

  /// The plan that carries on instead.
  wayOn,
}

/// One thing to do on a journey, and the stretch from it to the next.
class LineStep {
  LineStep._({
    required this.kind,
    required this.starts,
    required this.tz,
    this.name = '',
    this.ride,
    this.arriving,
    this.stop,
    this.isNamed = true,
    this.note,
    this.part,
    Duration? onFoot,
  }) : ends = starts,
       _onFoot = onFoot;

  final LineStepKind kind;

  /// What the place is called; empty for a ride, whose place the ring above it
  /// names.
  final String name;

  /// Whether [name] is a place's, and not what to do where the data names none:
  /// "Leave the car".
  final bool isNamed;

  /// The place, where it is a stop: things leave there.
  final TransitPlace? stop;

  /// What to do with a shared vehicle at a place that has a name.
  final String? note;

  /// The ride of a [LineStepKind.ride].
  final Leg? ride;

  /// The ride that gets here.
  final Leg? arriving;

  /// The part of the station a ride leaves from: "Tram/Bus".
  final String? part;

  /// The way on foot from here; at the end, the one that led there.
  Leg? get walk => _walk;
  Leg? _walk;

  /// The change made here, which says whether it works.
  Changeover? get change => _change;
  Changeover? _change;

  /// The next ride is the same vehicle: nobody gets off here.
  bool get staysSeated => _staysSeated;
  bool _staysSeated = false;

  /// The time zone of the place, whose clock it is shown by.
  final String? tz;

  /// From when to when the stretch below the ring takes.
  final DateTime starts;
  DateTime ends;

  /// The way on foot, where no leg of it is known.
  final Duration? _onFoot;

  /// What stood here on the journey that breaks: the same place, as it would
  /// have got there.
  LineStep? get insteadOf => _insteadOf;
  LineStep? _insteadOf;

  bool get isPlace => ride == null;

  /// A ride by a timetable, which leaves without the rider.
  bool get isService => ride != null && !ride!.isStreet;

  /// The rider gets here by bike or car.
  bool get isOffWheels => arriving?.isOnWheels ?? false;

  /// When it happens, and who says so; null where a ride right below says it.
  ReportedTime? get time {
    if (ride case final ride?) {
      return ReportedTime.from(
        ride.startTime,
        ride.scheduledStartTime,
        isLive: ride.realTime,
        tz: tz,
      );
    }
    if (kind == LineStepKind.board || kind == LineStepKind.goOn) return null;
    // Setting off on a ride, that says when.
    if (kind == LineStepKind.setOff && walk == null) return null;
    final leg = arriving;
    if (leg == null || (kind == LineStepKind.finish && walk != null)) {
      return ReportedTime.from(starts, null, isLive: false, tz: tz);
    }
    return ReportedTime.from(
      starts,
      // The walk's own place has the arriving service's times too.
      leg.scheduledEndTime ?? walk?.from.scheduledArrival,
      isLive: leg.realTime,
      tz: tz,
    );
  }

  /// The platform a ride leaves from, or gets in at.
  String? get track {
    if (ride case final ride?) return _clean(ride.from.track);
    final gotIn = _gettingIn;
    if (gotIn == null) return null;
    return _clean(gotIn.to.track) ?? _clean(walk?.from.track);
  }

  /// What kind of ride [track] is of; null where nothing leaves or gets in.
  TransitMode? get trackMode => (ride ?? _gettingIn)?.transitMode;

  /// The service that gets in right here.
  Leg? get _gettingIn {
    final isAfterWalk = kind == LineStepKind.finish && walk != null;
    return isOffWheels || isAfterWalk || kind == LineStepKind.goOn
        ? null
        : arriving;
  }

  /// The minutes a walk from here really takes: at a change the walk itself,
  /// without the margin the planner adds.
  int get walkMinutes {
    if (_onFoot ?? change?.walk case final estimate?) {
      return _minutesUp(estimate);
    }
    return wayMinutes(Duration(seconds: walk?.duration ?? 0));
  }

  /// The minutes there are; below zero once the next ride leaves first.
  int get spanMinutes =>
      (ends.difference(starts).inSeconds / Duration.secondsPerMinute).floor();

  /// The walk was routed to a platform nobody knows, or not routed at all.
  bool get walkIsGuess {
    final change = this.change;
    return change != null &&
        (change.platformUnknown || (change.transfer.distance ?? 0) <= 0);
  }
}

/// A walk worked out from its distance, in whole minutes, rounded up: what
/// takes longer than the time there is must not read as just as long. It has
/// no clock times beside it to disagree with, as [wayMinutes] would.
int _minutesUp(Duration walk) =>
    (walk.inSeconds / Duration.secondsPerMinute).ceil();

String? _clean(String? text) {
  final trimmed = text?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

/// Everything but a walk is ridden, a service the refresh lost the trip of too.
bool _isRidden(Leg leg) => !leg.isStreet || leg.isOnWheels;

/// [itinerary] as things to do, in order. [fromName] and [toName] are what its
/// ends are called where the planner has no name for them.
List<LineStep> lineStepsOf(
  Itinerary itinerary, {
  String? fromName,
  String? toName,
}) {
  final legs = itinerary.legs;
  if (legs.isEmpty) return const [];
  final changes = changeoversOf(buildDisplayLegs(legs));
  final first = legs.first;
  var here = LineStep._(
    kind: LineStepKind.setOff,
    name: endpointLabel(first.fromName, searched: fromName, fallback: 'Start'),
    starts: first.startTime,
    tz: first.from.tz,
    stop: first.from.isStop ? first.from : null,
  );
  final steps = [here];
  for (final (i, leg) in legs.indexed) {
    final before = i == 0 ? null : legs[i - 1];
    final next = i + 1 < legs.length ? legs[i + 1] : null;
    if (_isRidden(leg)) {
      steps.last.ends = leg.startTime;
      final to = _leadsTo(here, before, leg);
      if (to is AnotherStation) {
        steps.add(
          LineStep._(
            kind: LineStepKind.board,
            name: to.name,
            starts: leg.startTime,
            tz: leg.from.tz,
            stop: leg.from.isStop ? leg.from : null,
          ),
        );
      }
      steps.add(
        LineStep._(
          kind: LineStepKind.ride,
          ride: leg,
          starts: leg.startTime,
          tz: leg.from.tz,
          part: to is StationPart ? to.name : null,
        )..ends = leg.to.arrival ?? leg.endTime,
      );
      final after = i + 2 < legs.length ? legs[i + 2] : null;
      // On foot to the end, or to a place the journey stops at.
      final walksOff =
          next != null &&
          !_isRidden(next) &&
          (after == null || !_isRidden(after));
      here = _arrivingBy(
        leg,
        next == null
            ? LineStepKind.finish
            : walksOff
            ? LineStepKind.walk
            : LineStepKind.change,
        toName: toName,
      );
      here._staysSeated =
          next != null &&
          !next.isStreet &&
          !leg.isStreet &&
          !Leg.isBareChange(leg, next);
      steps.add(here);
      continue;
    }
    // Two walks in a row meet at a place the journey stops at.
    if (here.walk != null) {
      here.ends = leg.startTime;
      here = LineStep._(
        kind: LineStepKind.walk,
        name: _clean(leg.fromName) ?? 'Stop',
        starts: leg.startTime,
        tz: leg.from.tz,
        stop: leg.from.isStop ? leg.from : null,
      );
      steps.add(here);
    }
    here
      .._walk = leg
      .._change = changes.where((c) => identical(c.transfer, leg)).firstOrNull;
    if (next != null) continue;
    here.ends = leg.endTime;
    steps.add(_atTheEndOf(leg, here, legs, toName: toName));
  }
  return steps;
}

/// Where the walk [before] leads that [ride] is boarded after, as someone at
/// [here] sees it.
WalkTarget _leadsTo(LineStep here, Leg? before, Leg ride) {
  if (before == null || _isRidden(before)) return const SameStation();
  if (!ride.isOnWheels) {
    return WalkTarget.between(
      before.from,
      ride.from,
      fromName: here.isNamed ? here.name : '',
    );
  }
  final station = rentalStationOf(ride);
  return station == null ? const SameStation() : AnotherStation(station);
}

LineStep _arrivingBy(Leg leg, LineStepKind kind, {String? toName}) {
  final isEnd = kind == LineStepKind.finish;
  final name = leg.isOnWheels ? wheelsEndName(leg) : _clean(leg.toName);
  final left = leg.isOnWheels ? wheelsLeftWords(leg) : null;
  return LineStep._(
    kind: kind,
    name: isEnd
        ? endpointLabel(leg.toName, searched: toName, fallback: 'Destination')
        : name ?? left ?? 'Stop',
    arriving: leg,
    starts: leg.to.arrival ?? leg.endTime,
    tz: leg.to.tz,
    stop: leg.to.isStop ? leg.to : null,
    isNamed: isEnd || name != null,
    note: isEnd || name == null ? null : left,
  );
}

/// The end of the journey after [walk] from [here]. Where that ends at the
/// stop itself, its name stands above already.
LineStep _atTheEndOf(
  Leg walk,
  LineStep here,
  List<Leg> legs, {
  String? toName,
}) {
  final isThere =
      here.kind != LineStepKind.setOff &&
      walk.from.isStop &&
      walk.to.isStop &&
      WalkTarget.between(walk.from, walk.to, fromName: here.name)
          is! AnotherStation;
  return LineStep._(
    kind: LineStepKind.finish,
    name: isThere ? 'Arrive' : destinationLabel(legs, searched: toName),
    arriving: here.arriving,
    starts: walk.endTime,
    tz: walk.to.tz,
    stop: walk.to.isStop ? walk.to : null,
    isNamed: !isThere,
  ).._walk = walk;
}

/// The stretch from one ring to the next, as it is drawn.
class LineStretch {
  const LineStretch({
    required this.there,
    required this.onFoot,
    required this.seconds,
    this.isTight = false,
    this.isGuess = false,
  });

  /// The minutes there are, and those on foot of them.
  final int there;
  final int onFoot;
  final int seconds;

  /// It got shorter than planned, and is only just enough.
  final bool isTight;

  /// See [LineStep.walkIsGuess].
  final bool isGuess;
}

/// A journey as its itinerary draws it: what to do, where it breaks and what
/// carries on from there, and how far the clock is. Everything in it comes from
/// the data and the app's own verdicts; it never says where the rider is.
class JourneyLine {
  JourneyLine(
    this.itinerary, {
    required this.now,
    this.isOver = false,
    this.showsAnyway = false,
    this.takenAnyway,
    WayOn? wayOn,
    this.fromName,
    this.toName,
  }) : ownSteps = lineStepsOf(itinerary, fromName: fromName, toName: toName) {
    if (!isOver) _findBreak();
    if (wayOn != null && isFolded) _goOnWith(wayOn);
  }

  final Itinerary itinerary;
  final DateTime now;
  final String? fromName;
  final String? toName;

  /// The trip has happened: nothing on it can break any more.
  final bool isOver;

  /// The journey breaks, and the rider asked to see the rest all the same.
  final bool showsAnyway;

  /// The ride they asked that of before the one it now breaks at: neither the
  /// change to that nor one before it is a break.
  final String? takenAnyway;

  /// The steps of [itinerary] itself, all of them.
  final List<LineStep> ownSteps;

  /// What there is to do, in the order it is drawn. Where another way carries
  /// on, that stands after the ride this one breaks at, and in the place of the
  /// rest of it.
  List<LineStep> get steps => _steps;
  late List<LineStep> _steps = ownSteps;

  JourneyProgress get progress => JourneyProgress(now);

  late final ToldTracks _tracks = ToldTracks([
    for (final step in steps) (mode: step.trackMode, track: step.track),
  ]);

  /// Whether the track at [step] is told though nobody knows it yet: no longer
  /// once that is behind the rider, or out of their reach.
  bool awaitsTrack(int step) =>
      steps[step].track == null &&
      _tracks.has(steps[step].trackMode) &&
      !isLost(step) &&
      !isOutOfReach(step) &&
      !hasPassed(step);

  /// The first step nobody gets to any more: the ride that doesn't run, or the
  /// one after a change that can't be made; the place that leaves from, where
  /// it is another one.
  int? lostFrom;

  /// The change that can't be made; null where a ride is cancelled.
  LineStep? missed;

  /// The step of [missed]; null where another way leaves before that, and what
  /// lies between is told no more.
  int? get missedAt => missed == null ? null : _indexOf(missed!);
  int? _indexOf(LineStep step) {
    final at = steps.indexWhere((other) => identical(other, step));
    return at < 0 ? null : at;
  }

  /// The ride nobody gets.
  int? get lostRide =>
      lostFrom == null ? null : steps.indexWhere((s) => !s.isPlace, lostFrom!);

  /// The way that carries on, where the journey breaks and one does.
  WayOn? get wayOn => _wayOn;
  WayOn? _wayOn;

  /// Where that starts, a step of [LineStepKind.goOn], and the place it is
  /// taken at.
  int? _goesOnAt;
  int? get goesOnAt => _goesOnAt;
  int? _fork;
  int? get fork => _fork;

  /// The later ride of this journey the way on gets back on: from there it
  /// holds again.
  int? _backAt;
  int? get backAt => _backAt;

  /// The rest is folded, until the rider asks for it.
  bool get isFolded => lostFrom != null && !showsAnyway;

  /// Nobody gets there: it breaks, no other way comes back on to it, and the
  /// rider has not said they go on all the same, or a ride of it doesn't run.
  bool get isOff =>
      lostFrom != null && backAt == null && (!showsAnyway || missed == null);

  LinePart partOf(int step) {
    if (!isFolded || step < lostFrom!) return LinePart.told;
    if (goesOnAt == null || step < goesOnAt!) return LinePart.lost;
    return backAt == null || step < backAt! ? LinePart.wayOn : LinePart.told;
  }

  /// Whether [step] is folded away.
  bool isLost(int step) => partOf(step) == LinePart.lost;

  /// Whether the clock is past the start of [step]. Not on the way that carries
  /// on: the app picked that, and whether the rider takes it nobody knows.
  bool hasPassed(int step) =>
      partOf(step) != LinePart.wayOn && progress.hasPassed(steps[step].starts);

  /// The journey [step] is one of, for what is searched or shown from there.
  Itinerary itineraryAt(int step) {
    final at = goesOnAt;
    final isOwn =
        at == null ||
        step < at ||
        // To the first stop it is this journey's way all the same.
        step == at && wayOn!.isFromFirstStop;
    return isOwn ? itinerary : wayOn!.itinerary;
  }

  /// Whether [step] comes after a ride that doesn't run, on a journey shown all
  /// the same: there to be read, and nobody gets to it.
  bool isOutOfReach(int step) => showsAnyway && isOff && step > lostRide!;

  /// Whether nobody gets to [leg] of this journey any more.
  bool isLegLost(Leg leg) {
    final at = _ownStepOf(leg);
    if (at < 0 || lostFrom == null) return false;
    if (showsAnyway) return isOutOfReach(at);
    final back = _ownBack;
    return at > _ownFork && (back == null || at < back);
  }

  int _ownStepOf(Leg leg) => ownSteps.indexWhere(
    (step) => identical(step.ride, leg) || identical(step.walk, leg),
  );

  /// Of [ownSteps]: the last one the rider still gets to, and where the way on
  /// is back.
  late int _ownFork = (lostFrom ?? ownSteps.length) - 1;
  int? _ownBack;

  /// When the rider is at the place this journey breaks at; null where it
  /// doesn't.
  late final DateTime? breaksAt = lostFrom == null
      ? null
      : (missed ?? ownSteps[_ownLostFrom! - 1]).starts;
  int? _ownLostFrom;

  /// What the place is called it breaks at, where the way on leaves before
  /// that and no ring says so.
  String? get breaksElsewhere {
    if (goesOnAt == null) return null;
    final at = _ownLostFrom! - 1;
    return at == _ownFork ? null : ownSteps[at].name;
  }

  /// Whether the clock is past the change the journey breaks at, once the rider
  /// goes on all the same: they made it, or they would not be on it.
  bool get isBreakBehind =>
      showsAnyway &&
      missed != null &&
      progress.hasPassed(missed!.starts) &&
      progress.hasPassed(steps[lostRide!].starts);

  /// Where the way from [step] can't be made, on a journey shown all the same.
  bool isBreak(int step) =>
      lostFrom != null && showsAnyway && step == lostFrom! - 1;

  /// The next step after [step] on the way there is; null where none follows.
  int? toldAfter(int step) {
    final at = steps.indexed
        .skip(step + 1)
        .where((next) => !isLost(next.$1))
        .firstOrNull;
    return at?.$1;
  }

  /// The ride after [step], unless it is folded away.
  int? rideAfter(int step) {
    for (var i = step + 1; i < steps.length; i++) {
      if (!steps[i].isPlace && !isLost(i)) return i;
    }
    return null;
  }

  /// The service to take next; a bike leaves when the rider does.
  int? get nextRide {
    for (final (i, step) in steps.indexed) {
      if (!step.isService) continue;
      if (isLost(i)) continue;
      // Nobody gets to what comes after one that doesn't run.
      if (step.ride!.cancelled) return null;
      if (step.starts.isAfter(now)) return i;
    }
    return null;
  }

  /// Where a journey on its way opens at: the step before the one the clock is
  /// in. Null before it starts, once it is over, and where that is the first.
  int? get openingStep {
    if (isOver || steps.isEmpty || now.isBefore(steps.first.starts)) {
      return null;
    }
    final behind = [
      for (final (i, step) in steps.indexed)
        if (partOf(i) == LinePart.told &&
            step.kind != LineStepKind.board &&
            !step.starts.isAfter(now))
          i,
    ];
    return behind.length < 2 ? null : behind[behind.length - 2];
  }

  /// Whether the way from [step] leads to another place than the one it is at.
  bool leadsElsewhere(int step) {
    final from = step == fork ? goesOnAt! : step;
    return steps.elementAtOrNull(from + 1)?.kind == LineStepKind.board;
  }

  /// From [step] to the next; null where none follows. Where another way
  /// carries on, the stretch is that one's.
  LineStretch? stretchOf(int step) {
    if (step == fork || isLost(step) || toldAfter(step) == null) return null;
    final here = steps[step];
    final first = _firstChange;
    return LineStretch(
      there: here.spanMinutes,
      onFoot: here.walkMinutes,
      seconds: here.ends.difference(here.starts).inSeconds,
      isTight:
          (here.change?.isAtRisk ?? false) ||
          takenAnyway != null && _isMissedBefore(step) ||
          first?.step == step && first!.state == ChangeState.atRisk ||
          _isTightAtFirstStop(here),
      isGuess: here.walkIsGuess,
    );
  }

  /// Whether the change at [step] is a missed one that [takenAnyway] has.
  bool _isMissedBefore(int step) {
    if (step + 1 == lostFrom) return false;
    final first = _firstChange;
    return (steps[step].change?.isMissed ?? false) ||
        first?.step == step && first!.state == ChangeState.likelyMissed;
  }

  /// Whether the way on from the first stop leaves the rider only just enough.
  bool _isTightAtFirstStop(LineStep step) =>
      step.kind == LineStepKind.goOn &&
      (wayOn?.isFromFirstStop ?? false) &&
      step.ends.difference(step.starts).inSeconds < (step.walk?.duration ?? 0);

  void _findBreak() {
    final broken = PlanBreak.of(itinerary, takenAnyway: {?takenAnyway});
    final cancelled = switch (broken?.cancelled) {
      final ride? => steps.indexWhere((step) => identical(step.ride, ride)),
      null => null,
    };
    final first = _firstChange;
    // The way to the first ride comes before all else, but for a ride that
    // doesn't run: nobody is late for that.
    final missesFirst =
        first?.state == ChangeState.likelyMissed &&
        !_isFirstCaught &&
        (cancelled == null || steps.indexWhere((s) => s.isService) < cancelled);
    if (missesFirst) {
      missed = steps[first!.step];
      lostFrom = first.step + 1;
      if (!showsAnyway) _atFirstStop = _thereAt(missed!);
    } else if (cancelled != null) {
      final isElsewhere = steps[cancelled - 1].kind == LineStepKind.board;
      lostFrom = isElsewhere ? cancelled - 1 : cancelled;
    } else if (broken?.change case final change?) {
      final at = steps.indexWhere(
        (step) =>
            identical(step.walk, change.transfer) ||
            // By bike between two rides: missed where that ends.
            change.transfer.isOnWheels &&
                identical(step.arriving, change.transfer),
      );
      missed = steps[at];
      lostFrom = at + 1;
    }
    _ownLostFrom = lostFrom;
  }

  /// The rider said they get the first service, or a later one, all the same.
  bool get _isFirstCaught {
    final first = steps.where((step) => step.isService).first.ride!;
    return PlanBreak.lastCaught(itinerary, {?takenAnyway}) >=
        itinerary.legs.indexOf(first);
  }

  /// When a rider who set off is at the first stop, where they won't get there
  /// in time for the first ride; null where they do, or say so.
  DateTime? get atFirstStop => _atFirstStop;
  DateTime? _atFirstStop;

  static DateTime _thereAt(LineStep step) => switch (step.walk) {
    final walk? => step.starts.add(Changeover(transfer: walk).walk),
    null => step.starts,
  };

  /// Puts [way] in the place of what is lost. The ride this journey breaks at
  /// keeps its row, right after the place [way] is taken at: it is why.
  void _goOnWith(WayOn way) {
    final own = ownSteps;
    final other = lineStepsOf(
      way.itinerary,
      fromName: fromName,
      toName: toName,
    );
    final legs = way.itinerary.legs;
    // The place the way on leaves in [other], and the first thing after it.
    int at;
    int first;
    if (way.boards case final boards?) {
      first = other.indexWhere((step) => identical(step.ride, legs[boards]));
      if (first < 1) return;
      if (other[first - 1].kind == LineStepKind.board) first--;
      at = first - 1;
    } else {
      at = way.goesOnAfter == null
          ? 0
          : other.indexWhere(
              (step) =>
                  step.isPlace &&
                  identical(step.arriving, legs[way.goesOnAfter!]),
            );
      if (at < 0) return;
      // Where it ends right there, that is all there is left.
      first = math.min(at + 1, other.length - 1);
    }
    final off = way.offLeg == null ? null : itinerary.legs[way.offLeg!];
    var fork = way.isFromFirstStop
        ? lostFrom! - 1
        : off == null
        ? 0
        : own.indexWhere(
            (step) => step.isPlace && identical(step.arriving, off),
          );
    if (fork < 0 || fork >= lostFrom!) return;

    final LineStep goOn;
    if (way.staysOnTo case final leg?) {
      // On the train both take, and off it somewhere else.
      first = at;
      fork = own.indexWhere((step) => identical(step.ride, off));
      goOn = LineStep._(
        kind: LineStepKind.goOn,
        starts: own[fork].starts,
        tz: own[fork].tz,
        arriving: legs[leg],
      ).._staysSeated = true;
    } else {
      // Under way already it is this journey's own way there.
      final from = way.isFromFirstStop ? own[fork] : other[at];
      final knowsWay = way.walk == null;
      goOn = LineStep._(
        kind: LineStepKind.goOn,
        name: own[fork].name,
        stop: own[fork].stop,
        arriving: own[fork].arriving,
        starts: knowsWay ? from.starts : own[fork].starts,
        tz: own[fork].tz,
        onFoot: way.walk,
      );
      if (knowsWay) {
        goOn
          .._walk = from.walk
          .._change = from.change;
      }
    }
    goOn.ends = other[first].starts;

    final lost = [for (var i = lostFrom!; i <= lostRide!; i++) own[i]];
    final trains = {
      for (final step in own.skip(lostRide! + 1))
        if (step.isService) GraphRide.trainOf(step.ride!): step,
    };
    final back = other.indexWhere(
      (step) =>
          step.isService && trains.containsKey(GraphRide.trainOf(step.ride!)),
      first,
    );
    final after = back < 0
        ? own.length
        : own.indexOf(trains[GraphRide.trainOf(other[back].ride!)]!);
    _standIn(
      own.sublist(lostRide! + 1, after),
      other.sublist(first, back < 0 ? null : back),
    );
    _ownFork = fork;
    _ownBack = back < 0 ? null : after;
    _wayOn = way;
    _fork = fork;
    lostFrom = fork + 1;
    _goesOnAt = lostFrom! + lost.length;
    _backAt = back < 0 ? null : _goesOnAt! + 1 + back - first;
    _steps = [
      // From the start, it says when to set off.
      if (fork == 0 && !way.isFromFirstStop)
        other.first
      else
        ...own.take(fork + 1),
      ...lost,
      goOn,
      ...other.skip(first),
    ];
  }

  /// Marks the places both [lost] and [instead] get to, in order.
  static void _standIn(List<LineStep> lost, List<LineStep> instead) {
    var at = 0;
    for (final step in instead) {
      final both = lost.indexWhere((other) => _isSamePlace(other, step), at);
      if (both < 0) continue;
      step._insteadOf = lost[both];
      at = both + 1;
    }
  }

  static bool _isSamePlace(LineStep a, LineStep b) {
    if (!a.isPlace || !b.isPlace) return false;
    final isEnd = a.kind == LineStepKind.finish;
    if (isEnd || b.kind == LineStepKind.finish) return a.kind == b.kind;
    final (one, other) = (a.arriving, b.arriving);
    return one != null &&
        other != null &&
        one.isRide &&
        other.isRide &&
        isOneStation(one.to, other.to);
  }

  /// The place before the first service, once the rider has set off, and
  /// whether the way there still makes it. Before that nothing is lost: they
  /// can leave sooner.
  ///
  /// The planner moves the way to the first service with it, so this only comes
  /// up where the server was asked for the rides alone.
  ({int step, ChangeState state})? get _firstChange {
    if (steps.isEmpty || now.isBefore(steps.first.starts)) return null;
    final ride = steps.indexWhere((step) => step.isService);
    if (ride <= 0 || !steps[ride].ride!.realTime) return null;
    final at = steps[ride - 1].kind == LineStepKind.board ? ride - 2 : ride - 1;
    final step = steps[at];
    // A change of its own is judged as every other.
    if (step.change != null) return null;
    final gap = step.ends.difference(step.starts);
    final walk = step.walk;
    if (walk == null && !step.isOffWheels) return null;
    final way = walk == null ? null : Changeover(transfer: walk);
    return (
      step: at,
      state: gap < (way?.walk ?? Duration.zero)
          ? ChangeState.likelyMissed
          : gap < (way?.needs ?? Duration.zero)
          ? ChangeState.atRisk
          : ChangeState.fine,
    );
  }

  /// Whether a backup could be planned from [step]: a change between two
  /// services that is still to be made.
  bool offersBackup(int step) {
    final here = steps[step];
    final next = rideAfter(step) ?? lostRide;
    return !isOver &&
        here.kind == LineStepKind.change &&
        !here.staysSeated &&
        here.arriving != null &&
        !here.arriving!.isStreet &&
        next != null &&
        steps[next].isService &&
        !isLost(step) &&
        !(hasPassed(step) && progress.hasPassed(here.ends));
  }

  /// The changes "Backup from here" stands at: each one that is still to be
  /// made, whichever other plans leave there, so that it never moves when one is
  /// added. Not where another way carries on: that has taken its place.
  late final Set<int> backups = {
    for (var i = 0; i < steps.length; i++)
      if (i != fork && offersBackup(i)) i,
  };

  /// Whether the ride at [step] is between two on the rider's own bike, which
  /// then has to come along.
  bool takesBike(int step) {
    if (!steps[step].isService) return false;
    bool isBike(LineStep step) => step.ride?.transitMode == TransitMode.bike;
    return steps.take(step).any(isBike) && steps.skip(step + 1).any(isBike);
  }

  /// The step the rider is on the train of [ride] at; null where none is told.
  int? rideLike(Leg ride) => _toldWhere(
    (step) =>
        step.isService &&
        GraphRide.trainOf(step.ride!) == GraphRide.trainOf(ride),
  );

  /// The place the rider gets off [ride] at, for another way to leave there;
  /// null where they get off somewhere else, or it is told no more.
  int? placeAfter(Leg ride) => _toldWhere((step) {
    final arriving = step.arriving;
    return step.isPlace &&
        step.kind != LineStepKind.goOn &&
        arriving != null &&
        arriving.isRide &&
        GraphRide.trainOf(arriving) == GraphRide.trainOf(ride) &&
        getOffTogether(arriving, ride);
  });

  int? _toldWhere(bool Function(LineStep step) test) {
    for (final (i, step) in steps.indexed) {
      if (!isLost(i) && test(step)) return i;
    }
    return null;
  }

  /// The place [leg] starts at, by its index in the journey.
  int placeOfLeg(int leg) {
    final by = itinerary.legs[leg];
    final at = steps.indexWhere(
      (step) => identical(step.ride, by) || identical(step.walk, by),
    );
    return at <= 0 || steps[at].isPlace ? math.max(0, at) : at - 1;
  }
}
