import '../models/itinerary.dart';
import '../models/saved_trip.dart';
import '../models/trip_group.dart';
import 'geo_utils.dart';
import 'journey_bars.dart' show barNamesOf;
import 'journey_graph.dart' show GraphRide;
import 'leg_helper.dart' show getTransitModeName;
import 'one_train.dart';
import 'station_names.dart';
import 'time_utils.dart';
import 'trip_plan_summary.dart' show kSameStartMeters;

/// What the plans of a trip are called, beside their letters: by the
/// longest ride only that plan has, with its planned departure, as it stands
/// on the platform's sign ("ICE 597 09:27").
///
/// Worked out from the timetable alone, so a delay or a cancellation never
/// renames a plan. A plan added or taken away can, since it may take the
/// same ride; the letter is what stays.

/// A ride taking less of its trip than this says little about it: a minute
/// on the metro of a 16-hour trip, or two on a tram of a 90-minute one. The
/// S-Bahn to the long-distance train, 7 to 10 minutes of two or three hours,
/// still tells two plans apart.
const double kTellingShareOfTrip = 1 / 30;

/// A plan's name.
class PlanName {
  const PlanName._(this.text, this.rides);

  /// "ICE 597 09:27", or "S5 + RE50" for two rides.
  final String text;

  /// The rides it names, in the order taken. Empty when it is named by where it
  /// goes.
  final List<Leg> rides;

  /// The ride whose name doesn't tell what it is, for an icon beside it: "4", or
  /// the "D" of the RER. Null for "ICE 597", and for two rides.
  Leg? get unclearRide {
    final ride = rides.singleOrNull;
    return ride != null && _bareLine.hasMatch(_nameOf(ride)) ? ride : null;
  }

  /// [text] in words alone, where no icon stands beside it: "Tram 4 09:12".
  String get inWords => switch (unclearRide) {
    final ride? => '${getTransitModeName(ride.mode)} $text',
    null => text,
  };

  static final RegExp _bareLine = RegExp(r'^(\d+[A-Za-z]?|[A-Za-z])$');

  @override
  String toString() => text;
}

/// The names of a trip's [plans], in their order, each another; null for
/// the only plan of a trip.
///
/// The first of these that says it:
///
/// * its longest ride no other plan takes, with its planned departure;
/// * where that is a very short one ([kTellingShareOfTrip]), its two longest
///   rides, if no other plan takes both;
/// * where no ride is its own, the two rides, the longest together, that no
///   other plan takes both of ("S5 + RE50"), with their times where another
///   takes later ones of the same lines;
/// * for a plan whose rides are all part of another's, what it does on the
///   street where that one rides on: a ride and the longest walk no other plan
///   takes both of ("S5 + walk"); before that, where it goes ("to Leipzig
///   Hbf") when that is somewhere else than every other plan does;
/// * failing all, its longest ride, though others take it too.
List<PlanName?> planNames(List<Itinerary> plans) {
  if (plans.length < 2) return [for (final _ in plans) null];
  final all = _namedOf(plans);
  final names = [
    for (final plan in all)
      _telling(plan, [
        for (final other in all)
          if (!identical(other, plan)) other,
      ]),
  ];
  // Two plans may both be the S5 and then some walk, each another one.
  final taken = <String>{};
  final own = [
    for (final name in names)
      name != null && taken.add(name.text) ? name : null,
  ];
  return [for (final (i, name) in own.indexed) name ?? _anyLeft(all[i], taken)];
}

/// What [plan] is called among the others of its trip [group]; null for the
/// only plan of a trip.
PlanName? nameInTrip(TripGroup group, SavedTrip plan) => planNames([
  for (final it in group.plans) it.itinerary,
])[group.plans.indexWhere((it) => it.id == plan.id)];

/// What [way], which nobody saved, is called beside a trip's [plans], whose
/// own names it doesn't change.
PlanName nameOfWay(Itinerary way, {required List<Itinerary> beside}) {
  final [named, ...others] = _namedOf([way, ...beside]);
  return _telling(named, others) ??
      _anyLeft(named, {for (final name in planNames(beside)) ?name?.text});
}

/// What the [rides] of a part of a plan are called: "RE1 08:10", or "U5 + M41".
PlanName nameOfRides(List<Leg> rides) =>
    _named(rides, timed: rides.length == 1);

/// [plans] to be named beside each other, a train all of them take being one
/// whatever its trip ids, and also once one of those is cancelled.
List<_Named> _namedOf(List<Itinerary> plans) => [
  for (final plan in withOneIdPerTrain(plans, evenCancelled: true))
    _Named(plan),
];

/// A plan's rides, the longest first, and what they are called.
class _Named {
  _Named(this.plan)
    : rides = [
        for (final leg in plan.legs)
          if (leg.isRide) leg,
      ];

  final Itinerary plan;

  /// In the order taken.
  final List<Leg> rides;

  late final List<Leg> longestFirst = _sortedBy(rides, _length);
  late final Set<String> _trains = {
    for (final ride in rides) GraphRide.trainOf(ride),
  };
  late final Set<String> _names = {for (final ride in rides) _nameOf(ride)};
  late final Set<String> _timedNames = {
    for (final ride in rides) timedNameOf(ride),
  };

  /// Whether it takes [ride], or one that has the same name and time, which
  /// would not tell the two apart.
  bool takes(Leg ride) =>
      _trains.contains(GraphRide.trainOf(ride)) ||
      _timedNames.contains(timedNameOf(ride));

  bool isTold(List<Leg> rides, {required bool timed}) => rides.every(
    (ride) => timed
        ? _timedNames.contains(timedNameOf(ride))
        : _names.contains(_nameOf(ride)),
  );
}

/// The name only [plan] can have: no plan of [others] takes the rides it
/// says, even by the words alone. Null when there is none.
PlanName? _telling(_Named plan, List<_Named> others) {
  PlanName? only(List<Leg> rides, {required bool timed}) =>
      others.any((other) => other.isTold(rides, timed: timed))
      ? null
      : _named(rides, timed: timed);

  final own = plan.longestFirst
      .where((ride) => !others.any((other) => other.takes(ride)))
      .firstOrNull;
  if (own != null) {
    final longest = _inOrder(plan, plan.longestFirst.take(2));
    final says = _length(own) >= _tripLength(plan) * kTellingShareOfTrip;
    if (!says && longest.length == 2) {
      if (only(longest, timed: false) case final name?) return name;
    }
    return _named([own], timed: true);
  }
  final pairs = _sortedBy([
    for (final (i, first) in plan.rides.indexed)
      for (final second in plan.rides.skip(i + 1)) [first, second],
  ], (pair) => _length(pair.first) + _length(pair.last));
  for (final timed in [false, true]) {
    for (final pair in pairs) {
      if (only(pair, timed: timed) case final name?) return name;
    }
  }
  return _byTheRest(plan, others);
}

/// What only [plan] does besides riding, for one whose rides, and pairs of them,
/// [others] take too. Null when that tells it from none of them.
PlanName? _byTheRest(_Named plan, List<_Named> others) {
  final legs = plan.plan.legs;
  bool isNear(TransitPlace a, TransitPlace b, double metres) =>
      coordinateDistanceInMeters(a.lat, a.lon, b.lat, b.lon) <= metres;
  bool isOnly(TransitPlace Function(Itinerary) of) => others.every(
    (other) => !isNear(of(plan.plan), of(other.plan), kSameStartMeters),
  );
  if (isOnly((journey) => journey.legs.last.to)) {
    return PlanName._('to ${shortStationName(legs.last.to.name)}', const []);
  }
  if (isOnly((journey) => journey.legs.first.from)) {
    return PlanName._(
      'from ${shortStationName(legs.first.from.name)}',
      const [],
    );
  }

  bool goes(_Named other, Leg way) => other.plan.legs.any(
    (leg) =>
        leg.isStreet &&
        leg.transitMode == way.transitMode &&
        isNear(leg.from, way.from, _kSameSpotMetres) &&
        isNear(leg.to, way.to, _kSameSpotMetres),
  );
  final ways = _sortedBy([
    for (final leg in legs)
      if (leg.isStreet) leg,
  ], (leg) => Duration(seconds: leg.duration));
  for (final way in ways) {
    for (final ride in plan.longestFirst) {
      final isTold = others.any(
        (other) => goes(other, way) && other.isTold([ride], timed: false),
      );
      if (isTold) continue;
      final by = getTransitModeName(way.mode).toLowerCase();
      return PlanName._('${_nameOf(ride)} + $by', [ride]);
    }
  }
  return null;
}

/// Two plans walk the same way when it starts and ends this near each other:
/// platforms and stops of one station are further apart than two addresses.
const double _kSameSpotMetres = 150;

/// A name for [plan] where nothing tells it from the others: the first not
/// [taken], which it is added to.
PlanName _anyLeft(_Named plan, Set<String> taken) {
  final legs = plan.plan.legs;
  final candidates = [
    for (final ride in plan.longestFirst) _named([ride], timed: true),
    if (plan.rides.isEmpty)
      PlanName._(
        '${getTransitModeName(legs.first.mode)} ${_leaves(legs.first)}',
        [legs.first],
      ),
  ];
  final free = candidates.where((name) => taken.add(name.text)).firstOrNull;
  if (free != null) return free;
  var number = 2;
  while (!taken.add('${candidates.first.text} ($number)')) {
    number++;
  }
  return PlanName._('${candidates.first.text} ($number)', const []);
}

PlanName _named(List<Leg> rides, {required bool timed}) =>
    PlanName._(rides.map(timed ? timedNameOf : _nameOf).join(' + '), rides);

/// Without the train number some feeds put in brackets behind it.
String _nameOf(Leg ride) =>
    barNamesOf(ride).firstOrNull ?? getTransitModeName(ride.mode);

/// "ICE 597 09:27": [ride] by its planned departure, as on the platform's sign.
String timedNameOf(Leg ride) => '${_nameOf(ride)} ${_leaves(ride)}';

String _leaves(Leg leg) =>
    formatTime(leg.scheduledStartTime ?? leg.startTime, tz: leg.from.tz);

/// How long [ride] is timetabled to take.
Duration _length(Leg ride) => (ride.scheduledEndTime ?? ride.endTime)
    .difference(ride.scheduledStartTime ?? ride.startTime);

/// How long [plan] is timetabled to take, from its first ride to its last.
Duration _tripLength(_Named plan) =>
    (plan.rides.last.scheduledEndTime ?? plan.rides.last.endTime).difference(
      plan.rides.first.scheduledStartTime ?? plan.rides.first.startTime,
    );

List<Leg> _inOrder(_Named plan, Iterable<Leg> rides) {
  final some = rides.toSet();
  return plan.rides.where(some.contains).toList();
}

/// [items], those of the greatest [by] first, otherwise in order.
List<T> _sortedBy<T>(List<T> items, Duration Function(T) by) => [
  for (final (_, item)
      in [...items.indexed]..sort((a, b) {
        final order = by(b.$2).compareTo(by(a.$2));
        return order != 0 ? order : a.$1.compareTo(b.$1);
      }))
    item,
];
