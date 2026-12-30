import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import 'journey_graph.dart' show GraphRide, everyChangeFits;
import 'one_train.dart' show getOffTogether, getOnTogether, isOneTrain;
import 'reported_time.dart';
import 'time_utils.dart' show PlaceTime;
import 'trip_ways.dart';

/// What goes with a plan taken out of its trip, and what stays.
///
/// A plan shares trains with the others, and between two of those, before the
/// first and after the last it either goes as another plan does or has a part of
/// its own. Its own parts are what is lost with it: every way through the rest
/// stays, as what is shared goes with every way to it and on from it
/// ([TripWays]).
///
/// With one such part, or none, the plan can simply go. With several the rider
/// may want one of them gone and the others kept, so they are asked
/// ([PlanRemoval.asks]).

/// Rides beside the line that stays, and the plan they belong to.
class SideWay {
  const SideWay({
    required this.letter,
    required this.rides,
    this.walkMinutes = 0,
    this.from,
    this.to,
    this.arrives,
    this.later,
  });

  final String letter;

  /// In the order taken. Empty for a part of a plan that only walks.
  final List<Leg> rides;

  /// How long that walk is.
  final int walkMinutes;

  /// Where it leaves the line and is back on it, or starts and ends, where that
  /// is not the place the line has there.
  final String? from;
  final String? to;

  /// When it gets there, for one that goes on to the end.
  final PlaceTime? arrives;

  /// How much later than the line that is; null where they end apart.
  final Duration? later;
}

/// A part of a plan that no other plan of its trip has.
class OwnPart {
  const OwnPart(this.way, this.left);

  final SideWay way;

  /// The plan without this part: the same journey with that stretch as another
  /// plan has it. Null where no such journey works, or where the part is only a
  /// walk, which is not taken away by itself.
  final TripWay? left;

  bool get canGo => left != null;
}

/// A stretch of a trip between two places where its plans part or meet.
class TripSection {
  const TripSection({
    required this.from,
    required this.to,
    required this.stays,
    this.walkMinutes,
    this.alsoStays = const [],
    this.own,
  });

  final String from;
  final String to;

  /// What is ridden here once the plan is gone.
  final List<Leg> stays;

  /// How long the walk is that stays instead of a ride; null where the way that
  /// stays rides, or doesn't come here at all: it starts later, or ends before.
  final int? walkMinutes;

  /// What further plans ride here instead.
  final List<SideWay> alsoStays;

  /// What only the plan has here; null where it goes as another does.
  final OwnPart? own;
}

/// See the top of this file.
class PlanRemoval {
  PlanRemoval._(this.plan, this.sections, this.arrives);

  /// Taking [plan] out of [plans], the plans of its trip in their order.
  factory PlanRemoval.of(List<SavedTrip> plans, SavedTrip plan) {
    final ways = TripWays(plans).all;
    TripWay wayOf(SavedTrip plan) =>
        ways.firstWhere((way) => way.plan?.id == plan.id);
    final own = wayOf(plan);
    final others = [
      for (final other in plans)
        if (other.id != plan.id) wayOf(other),
    ];
    final cutter = _Cutter(own, others, ways);
    return PlanRemoval._(plan, cutter.sections(), cutter.arrives);
  }

  final SavedTrip plan;

  /// The whole trip in order; empty where the plan shares no train.
  final List<TripSection> sections;

  /// When the way that stays gets to the end of the last section; null where it
  /// doesn't go there.
  final ReportedTime? arrives;

  late final List<OwnPart> parts = [
    for (final section in sections) ?section.own,
  ];

  /// Whether more than one part would go with it: the rider may want only one
  /// of them gone.
  bool get asks => parts.length > 1;
}

/// [part]'s plan with [journey] in its place, which is [OwnPart.left] as it is
/// kept: the journeys joined on to it that it still takes stay a part of it.
SavedTrip planWithout(OwnPart part, SavedTrip plan, Itinerary journey) {
  final way = part.left!;
  SavedTrip saved([List<String> parts = const []]) => SavedTrip.fromItinerary(
    itinerary: journey,
    fromName: way.parts.first.plan?.fromName ?? plan.fromName,
    toName: way.parts.last.plan?.toName ?? plan.toName,
    timeSelection: plan.timeSelection,
    parts: parts,
  );
  final alone = saved();
  final still = [
    for (final id in plan.parts)
      if (alone.ridesNamed(id) != null) id,
  ];
  final trip = still.isEmpty ? alone : saved(still);
  final caught = plan.itinerary.legs
      .where((leg) => leg.isRide && leg.tripId == plan.takenAnyway)
      .firstOrNull;
  if (caught == null) return trip;
  final own = way.rides.where((ride) => isOneTrain(ride, caught)).firstOrNull;
  return own == null ? trip : trip.takingAnyway(nameOfRide(own));
}

/// Between two rides of a plan that others take too, by their places among its
/// rides: [before] the first of them is null, [after] the last.
class _Gap {
  const _Gap(this.before, this.after, this.rides);
  final int? before;
  final int? after;

  /// What the plan rides in between, which no other does.
  final List<Leg> rides;

  bool get isFirst => before == null;
  bool get isLast => after == null;
}

class _Cutter {
  _Cutter(this.own, this.others, this.ways);

  final TripWay own;
  final List<TripWay> others;
  final List<TripWay> ways;

  late final List<Leg> rides = own.rides;

  /// When the way that stays is at the end of the last of [sections].
  ReportedTime? arrives;

  static String _trainOf(Leg ride) => GraphRide.trainOf(ride);

  /// The same train, for a stretch both are on it.
  static bool _isTogether(Leg a, Leg b) =>
      _trainOf(a) == _trainOf(b) &&
      a.startTime.isBefore(b.endTime) &&
      b.startTime.isBefore(a.endTime);

  /// The trains of [rides] in order, one that goes on under two legs once.
  static List<String> _trainsOf(Iterable<Leg> rides) {
    final trains = <String>[];
    for (final ride in rides) {
      if (trains.lastOrNull != _trainOf(ride)) trains.add(_trainOf(ride));
    }
    return trains;
  }

  List<TripSection> sections() {
    final shared = [
      for (final (i, ride) in rides.indexed)
        if (others.any((way) => way.rides.any((it) => _isTogether(it, ride))))
          i,
    ];
    if (shared.isEmpty) return const [];
    final gaps = [
      for (var i = 0; i <= shared.length; i++)
        _gap(
          i == 0 ? null : shared[i - 1],
          i == shared.length ? null : shared[i],
        ),
    ];
    final left = {
      for (final gap in gaps)
        if (_isOwn(gap)) gap: _without(gap),
    };
    arrives = _reported(own);
    final sections = <TripSection>[];
    // The shared rides since the last part of its own, with nothing between.
    var together = <Leg>[];
    var from = own.itinerary.legs.isEmpty ? '' : _startOf(own);
    void closeTogether(String to) {
      if (together.isEmpty) return;
      sections.add(TripSection(from: from, to: to, stays: together));
      together = [];
    }

    for (final gap in gaps) {
      if (left.containsKey(gap)) {
        final kept = left[gap];
        final way = kept?.way;
        final comesBy = way != null && !_missesOut(gap, kept!);
        final leaves = gap.isFirst && !comesBy
            ? _startOf(own)
            : _placeBefore(gap, way);
        closeTogether(leaves);
        from = gap.isLast && !comesBy ? _endOf(own) : _placeAfter(gap, way);
        if (gap.isLast) arrives = comesBy ? _reported(way) : null;
        final rides = kept?.extras ?? const <Leg>[];
        sections.add(
          TripSection(
            from: leaves,
            to: from,
            stays: rides,
            walkMinutes: comesBy && rides.isEmpty ? _walkIn(way, gap) : null,
            alsoStays: kept == null ? const [] : _further(gap, kept),
            own: OwnPart(
              _sideOf(gap, way, comesBy: comesBy),
              gap.rides.isEmpty ? null : way,
            ),
          ),
        );
      }
      if (gap.after case final next?) {
        // Boarded where the way that stays does, after a part of its own.
        final kept = left[gap]?.way;
        together.add(
          together.isEmpty && kept != null
              ? _legLike(kept, rides[next])
              : rides[next],
        );
      }
    }
    closeTogether(_endOf(own));
    return sections;
  }

  /// Whether [kept] starts after [gap], or ends before it: it has nothing there.
  bool _missesOut(_Gap gap, _Without kept) =>
      kept.extras.isEmpty &&
      (gap.isFirst && !kept.way.startsWith(own) ||
          gap.isLast && !kept.way.endsWith(own));

  _Gap _gap(int? before, int? after) => _Gap(
    before,
    after,
    rides.sublist(before == null ? 0 : before + 1, after ?? rides.length),
  );

  /// Whether nobody else goes from the one shared ride to the next as [own] does
  /// at [gap].
  bool _isOwn(_Gap gap) =>
      gap.rides.isNotEmpty || !others.any((way) => _goesSo(way, gap));

  bool _goesSo(TripWay way, _Gap gap) {
    final before = gap.before == null ? null : rides[gap.before!];
    final after = gap.after == null ? null : rides[gap.after!];
    final there = way.rides;
    if (there.isEmpty) return false;
    bool leavesAlike(Leg ride) =>
        _isTogether(ride, before!) && getOffTogether(ride, before);
    bool boardsAlike(Leg ride) =>
        _isTogether(ride, after!) && getOnTogether(ride, after);
    if (before == null) {
      return way.startsWith(own) && boardsAlike(there.first);
    }
    if (after == null) return way.endsWith(own) && leavesAlike(there.last);
    if (_trainOf(before) == _trainOf(after)) return true;
    return there.indexed.any(
      (ride) =>
          leavesAlike(ride.$2) &&
          ride.$1 + 1 < there.length &&
          boardsAlike(there[ride.$1 + 1]),
    );
  }

  /// [own] with [gap] gone as the first other plan has it that gets to the same
  /// places, or else the first that has it at all.
  _Without? _without(_Gap gap) {
    final possible = _possible(gap);
    for (final other in others) {
      if (_asIn(other, gap, possible) case final found?
          when _goesAsOwn(found.way)) {
        return found;
      }
    }
    for (final other in others) {
      if (_asIn(other, gap, possible) case final found?) return found;
    }
    return possible.firstOrNull;
  }

  bool _goesAsOwn(TripWay way) => way.startsWith(own) && way.endsWith(own);

  /// Every way that is [own] up to [gap] and from there on, with something else
  /// in between.
  List<_Without> _possible(_Gap gap) {
    final before = _trainsOf(
      rides.take(gap.before == null ? 0 : gap.before! + 1),
    );
    final after = _trainsOf(
      gap.after == null ? const [] : rides.skip(gap.after!),
    );
    final gone = {for (final ride in gap.rides) _trainOf(ride)};
    final found = <_Without>[];
    for (final way in ways) {
      if (identical(way, own)) continue;
      if (!gap.isFirst && !way.startsWith(own)) continue;
      if (!gap.isLast && !way.endsWith(own)) continue;
      final trains = _trainsOf(way.rides);
      final between = trains.length - before.length - after.length;
      if (between < 0) continue;
      final isOwnBefore = before.indexed.every((it) => trains[it.$1] == it.$2);
      final isOwnAfter = after.indexed.every(
        (it) => trains[before.length + between + it.$1] == it.$2,
      );
      if (!isOwnBefore || !isOwnAfter) continue;
      final extra = trains.skip(before.length).take(between).toSet();
      if (extra.any(gone.contains)) continue;
      if (!everyChangeFits(way.itinerary)) continue;
      found.add(
        _Without(way, [
          for (final ride in way.rides)
            if (extra.contains(_trainOf(ride))) ride,
        ]),
      );
    }
    return found;
  }

  /// The one of [possible] that goes at [gap] as [other] does.
  _Without? _asIn(TripWay other, _Gap gap, List<_Without> possible) {
    final trains = {for (final ride in other.rides) _trainOf(ride)};
    return possible
        .where(
          (it) =>
              it.extras.every((ride) => trains.contains(_trainOf(ride))) &&
              (!gap.isFirst || it.way.startsWith(other)) &&
              (!gap.isLast || it.way.endsWith(other)),
        )
        .firstOrNull;
  }

  /// How other plans than the one [kept] is from go at [gap], each once.
  List<SideWay> _further(_Gap gap, _Without kept) {
    final possible = _possible(gap);
    final known = {_trainsOf(kept.extras).join(' ')};
    return [
      for (final other in others)
        if (_asIn(other, gap, possible) case final found?)
          if (found.extras.isNotEmpty &&
              known.add(_trainsOf(found.extras).join(' ')))
            SideWay(
              letter: other.plan!.letter ?? '',
              rides: found.extras,
              arrives: gap.isLast ? _arrivalOf(found.way) : null,
              later: gap.isLast ? _later(found.way, kept.way) : null,
            ),
    ];
  }

  SideWay _sideOf(_Gap gap, TripWay? kept, {required bool comesBy}) => SideWay(
    letter: own.plan!.letter ?? '',
    rides: gap.rides,
    walkMinutes: gap.rides.isEmpty ? _walkIn(own, gap) : 0,
    from: comesBy ? _fromElsewhere(gap, kept!) : null,
    to: comesBy ? _toElsewhere(gap, kept!) : null,
    arrives: gap.isLast ? _arrivalOf(own) : null,
    later: gap.isLast && kept != null ? _later(own, kept) : null,
  );

  /// How long [way] walks at [gap].
  int _walkIn(TripWay way, _Gap gap) {
    final legs = way.itinerary.legs;
    int at(int ride) => legs.indexOf(_legLike(way, rides[ride]));
    final walks = legs
        .sublist(
          gap.isFirst ? 0 : at(gap.before!) + 1,
          gap.isLast ? legs.length : at(gap.after!),
        )
        .where((leg) => !leg.isRide);
    return walks
        .fold(
          Duration.zero,
          (sum, leg) => sum + leg.endTime.difference(leg.startTime),
        )
        .inMinutes;
  }

  String? _fromElsewhere(_Gap gap, TripWay kept) {
    if (gap.before case final before?) {
      final ride = rides[before];
      return getOffTogether(ride, _legLike(kept, ride)) ? null : ride.toName;
    }
    return kept.startsWith(own) ? null : _startOf(own);
  }

  String? _toElsewhere(_Gap gap, TripWay kept) {
    if (gap.after case final after?) {
      final ride = rides[after];
      return getOnTogether(ride, _legLike(kept, ride)) ? null : ride.fromName;
    }
    return kept.endsWith(own) ? null : _endOf(own);
  }

  static PlaceTime _arrivalOf(TripWay way) =>
      (at: way.itinerary.endTime, tz: way.itinerary.endTz);

  /// The same as the last train has it, with a walk after that as late as the
  /// train.
  static ReportedTime _reported(TripWay way) {
    final (:at, :tz) = _arrivalOf(way);
    final ride = way.rides.last;
    final late = ride.endTime.difference(ride.scheduledEndTime ?? ride.endTime);
    return ReportedTime.from(
      at,
      at.subtract(late),
      isLive: ride.realTime,
      tz: tz,
    )!;
  }

  static Duration? _later(TripWay way, TripWay kept) => way.endsWith(kept)
      ? way.itinerary.endTime.difference(kept.itinerary.endTime)
      : null;

  /// [ride] as [way] takes that train.
  static Leg _legLike(TripWay way, Leg ride) => way.rides.firstWhere(
    (it) => _trainOf(it) == _trainOf(ride),
    orElse: () => ride,
  );

  String _placeBefore(_Gap gap, TripWay? kept) => switch (gap.before) {
    final before? =>
      kept == null
          ? rides[before].toName
          : _legLike(kept, rides[before]).toName,
    null => _startOf(kept ?? own),
  };

  String _placeAfter(_Gap gap, TripWay? kept) => switch (gap.after) {
    final after? =>
      kept == null
          ? rides[after].fromName
          : _legLike(kept, rides[after]).fromName,
    null => _endOf(kept ?? own),
  };

  /// Where a way starts and ends, as the rider searched for it.
  static String _startOf(TripWay way) =>
      way.parts.first.plan?.fromName ?? way.itinerary.legs.first.fromName;
  static String _endOf(TripWay way) =>
      way.parts.last.plan?.toName ?? way.itinerary.legs.last.toName;
}

/// A way without one part, and what it rides there instead.
class _Without {
  const _Without(this.way, this.extras);
  final TripWay way;
  final List<Leg> extras;
}
