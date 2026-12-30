import 'itinerary.dart';
import 'planner_place.dart';
import 'time_selection.dart';
import '../utils/geo_utils.dart';
import '../utils/itinerary_leg_utils.dart';
import '../utils/leg_zones.dart';
import '../utils/ride_match.dart';
import '../utils/time_utils.dart';
import '../utils/walk_times.dart';

/// Last resort when a journey has no named place anywhere in it — a walk
/// between two coordinates.
String _coordinateLabel(double lat, double lon) => coordLabel(lat, lon);

/// Picks the best available name for one end of a journey: what the user
/// searched for, else the stop they board or leave from, else coordinates.
String _resolveEndpointName({
  required String? searched,
  required String? derived,
  required double lat,
  required double lon,
}) {
  if (!isPlaceholderEndpointName(searched)) return searched!.trim();
  if (!isPlaceholderEndpointName(derived)) return derived!.trim();
  return _coordinateLabel(lat, lon);
}

/// The letter of a trip's main plan.
const String kMainPlanLetter = 'A';

/// A connection kept for later: one the user chose to save, or one
/// `RecentTripsService` kept because it was opened recently. The two are
/// stored apart, so only the first kind is listed as saved.
///
/// It holds two things, and needs both:
///
/// * the **snapshot** — the planner output for the itinerary that was
///   chosen, with the last live times merged in, so the exact departure can
///   be shown again;
/// * the **intent** — where the user was going and when, so the app can
///   re-plan when the snapshot no longer holds (cancelled leg, timetable
///   change, or simply a departure too far out for the real-time feed).
class SavedTrip {
  SavedTrip({
    required this.id,
    required this.fromName,
    required this.fromLat,
    required this.fromLon,
    required this.toName,
    required this.toLat,
    required this.toLon,
    required this.timeSelection,
    required this.departureTime,
    required this.arrivalTime,
    required this.savedAt,
    required this.itineraryJson,
    this.liveUpdatedAt,
    this.label,
    this.fromStopId,
    this.toStopId,
    this.isDirect = false,
    String? group,
    this.letter,
    this.parts = const [],
    this.takenAnyway,
  }) : group = group ?? id;

  final String id;

  /// The trip this connection is a plan of. Connections saved for the same
  /// journey (a backup for a tight change, or options not yet decided
  /// between) share it; a trip saved on its own is a group of one whose
  /// group is its own [id].
  final String group;

  /// The plan's letter within its [group]: A, B, C…, or null while it is
  /// the group's only plan. Letters stay put while plans come and go, so
  /// "Plan C" keeps meaning the same connection; see `TripPlanEdits`.
  final String? letter;

  /// The other ids this connection is known by, of two kinds:
  ///
  /// * of journeys it takes as a part of it: those joined on to it, on from
  ///   where it ended or to where it started, and the plan it was before.
  ///   Each is saved as far as the rider can tell;
  /// * its own, where its snapshot gives another than its [id] (see
  ///   [withRenumberedRides]).
  final List<String> parts;

  /// Whether the journey [id] is saved as this connection, or as a part of
  /// it.
  bool covers(String id) => id == this.id || parts.contains(id);

  /// Whether [journey], which would be saved under [id], is this whole
  /// connection rather than a part of it: the same departure between the
  /// same two places by as many rides, or the same rides from end to end.
  /// The ids alone don't say: they name a station by its platform, or by the
  /// tram stop outside. Nor do the ends: a journey joined to the last
  /// stretch of another may go where it went before.
  bool isWholly(String id, Itinerary journey) =>
      covers(id) &&
      (id == this.id ||
          (_hasOwnEnds(id) &&
              _ridesIn(id).length == ridesOf(itinerary).length) ||
          isSameRun(itinerary, journey));

  /// Whether [id] names this connection's departure between its two places.
  /// Its rides may go by other trip ids there.
  bool _hasOwnEnds(String id) =>
      id.split('#').first == this.id.split('#').first;

  /// The trip id of the ride this connection breaks at that the rider asked to
  /// see it past all the same: they may well be on it. Null until they do, and
  /// no longer meant once it breaks at another.
  final String? takenAnyway;

  /// [takenAnyway] as a set, for where the rides of several plans count: with
  /// the change to it, the rider has made every one before.
  Set<String> get ridesTakenAnyway => {?takenAnyway};

  /// The rides of this connection that [id] names, where it takes them one
  /// after the other. Null where it doesn't, or can't be told by their ids:
  /// [id] may name them as they were before they were renumbered.
  List<Leg>? ridesNamed(String id) {
    final named = _ridesIn(id);
    final rides = ridesOf(itinerary);
    if (named.isEmpty) return null;
    final names = [
      [for (final ride in rides) ride.tripId!],
      // The same rides by the ids they had when saved.
      for (final own in [this.id, ...parts])
        if (_hasOwnEnds(own)) _ridesIn(own),
    ];
    for (final own in names) {
      if (own.length != rides.length) continue;
      for (var at = 0; at + named.length <= own.length; at++) {
        if (named.indexed.every((ride) => own[at + ride.$1] == ride.$2)) {
          return rides.sublist(at, at + named.length);
        }
      }
    }
    return null;
  }

  /// The trip ids [id] names; none for a walk.
  static List<String> _ridesIn(String id) {
    final hash = id.indexOf('#');
    if (hash < 0) return const [];
    final rides = id.substring(hash + 1);
    return rides == _walk ? const [] : rides.split('#');
  }

  /// Plan A, or a trip with no other plans: the one the card shows first
  /// and the calendar holds.
  bool get isMainPlan => letter == null || letter == kMainPlanLetter;

  /// The rider's name for the trip. Kept the same on every plan of a group.
  final String? label;

  final String fromName;
  final double fromLat;
  final double fromLon;

  /// The stop the journey was searched from; null where that was a point
  /// on the street (an address, a pin, My Location), even when the
  /// journey goes on to board somewhere: searched again, it starts from
  /// that point and not from the stop. See [stopIdsOf].
  final String? fromStopId;

  final String toName;
  final double toLat;
  final double toLon;

  /// The stop the journey was searched to, as [fromStopId].
  final String? toStopId;

  /// Where the journey starts, as the planner is asked for it again.
  PlannerPlace get start => PlannerPlace.of(fromStopId, fromLat, fromLon);

  /// Where it ends, as [start].
  PlannerPlace get end => PlannerPlace.of(toStopId, toLat, toLon);

  /// The stops a journey of [legs] was searched from and to.
  ///
  /// The planner names its query's own ends on the outermost legs: a stop
  /// it was given by id with that id, a point with none ("START", "END").
  /// So the ends are stops exactly when those places carry an id; the
  /// first stop boarded at is another place.
  static ({String? from, String? to}) stopIdsOf(List<Leg> legs) {
    String? idOf(String? id) => id == null || id.isEmpty ? null : id;
    return (
      from: idOf(legs.firstOrNull?.fromStopId),
      to: idOf(legs.lastOrNull?.toStopId),
    );
  }

  /// What the user searched for. Used to re-plan when the snapshot dies.
  final TimeSelection timeSelection;

  /// Denormalised from the snapshot so lists can sort and group without
  /// parsing every stored itinerary.
  final DateTime departureTime;
  final DateTime arrivalTime;

  /// The time zones of where it starts and ends, which [departureTime] and
  /// [arrivalTime] are shown in. Read from the snapshot, which has them for
  /// every place, and like those times without parsing all of it.
  String? get departureTz => _zones.from;
  String? get arrivalTz => _zones.to;

  late final LegZones _zones = () {
    final legs = itineraryJson['legs'];
    final zones = legs is List ? zonesOfLegs(legs) : const <LegZones>[];
    return (from: zones.firstOrNull?.from, to: zones.lastOrNull?.to);
  }();

  final DateTime savedAt;
  final bool isDirect;

  /// The planner's output, straight from `Itinerary.sourceJson`.
  ///
  /// Replaced when a live check comes back with the same connection, by the
  /// same JSON with the live times merged in, so reopening the app shows the
  /// times the operator last reported rather than the plan it was saved
  /// under.
  final Map<String, dynamic> itineraryJson;

  /// When [itineraryJson] last picked up real-time data. Null while the trip
  /// has only ever been the plan.
  final DateTime? liveUpdatedAt;

  Itinerary? _itinerary;

  /// The stored connection. Parsed on first access and cached, since list
  /// views only need [departureTime] and the names.
  ///
  /// A walk stored by a refresh that left it behind its ride is put right.
  Itinerary get itinerary => _itinerary ??= withWalksAfterRides(
    Itinerary.fromJson(itineraryJson, isDirect: isDirect),
  );

  /// Whether this connection has got in by [now]. A plan of a trip is only
  /// done once every plan is: see [TripGroup.isPastAt].
  bool isPastAt(DateTime now) => arrivalTime.isBefore(now);

  String get displayLabel =>
      label?.trim().isNotEmpty == true ? label!.trim() : defaultLabel;

  String get defaultLabel =>
      '$fromName → $toName · '
      '${formatRelativeDay(departureTime, tz: departureTz)} '
      '${formatTime(departureTime, tz: departureTz)}';

  /// Identity of a saved connection: the same departure, on the same rides,
  /// between the same two points. Re-saving one replaces it rather than
  /// piling up duplicates.
  ///
  /// Every ride counts, not just the first: a journey replanned on from one
  /// of its rides leaves at the same time on the same first train, and is
  /// still another journey.
  /// Four decimals is ~10 m: the same street corner counts as the same
  /// endpoint, so re-saving a trip planned from a slightly different tap
  /// replaces it rather than piling up near-identical rows.
  static const int _identityDecimals = 4;

  static String buildId({
    required Itinerary itinerary,
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
  }) {
    final from = coordKey(fromLat, fromLon, decimals: _identityDecimals);
    final to = coordKey(toLat, toLon, decimals: _identityDecimals);
    // The departure as first planned: a delay moves the times, not the
    // connection.
    final departure = itinerary.plannedStartTime.toUtc().toIso8601String();
    return '$from>$to@$departure#${_rides(itinerary.legs.map((leg) => leg.tripId))}';
  }

  /// The end of the id of a journey without rides.
  static const String _walk = 'walk';

  /// The trips ridden, in order, as the end of an id; [_walk] for none.
  static String _rides(Iterable<String?> tripIds) {
    final rides = [
      for (final tripId in tripIds)
        if (tripId != null && tripId.isNotEmpty) tripId,
    ];
    return rides.isEmpty ? _walk : rides.join('#');
  }

  /// [stored] as [buildId] makes it now, from the snapshot's legs.
  ///
  /// Ids stored before every ride counted end on the first ride's trip
  /// alone. Read back unchanged, a saved journey would no longer match
  /// itself and could be saved twice; with only one ride there is nothing
  /// to change.
  ///
  /// An id naming every ride stays as it is, even where the snapshot's
  /// trip ids have changed since: those rides were renumbered (see
  /// [withRenumberedRides]), and the trip is still known by its id.
  static String _currentId(String stored, Map<String, dynamic> itinerary) {
    final hash = stored.indexOf('#');
    if (hash < 0) return stored;
    final tripIds = _tripIdsOf(itinerary);
    if (tripIds == null) return stored;
    final named = stored.substring(hash + 1).split('#').length;
    if (named >= tripIds.length) return stored;
    return _withRides(stored, tripIds);
  }

  /// The trip ids [itinerary] rides, in order; null when it has no legs.
  static List<String>? _tripIdsOf(Map<String, dynamic> itinerary) {
    final legs = itinerary['legs'];
    if (legs is! List) return null;
    return [
      for (final leg in legs)
        if (leg is Map && leg['tripId'] is String) leg['tripId'] as String,
    ];
  }

  /// [id] with its rides named [tripIds] instead.
  static String _withRides(String id, Iterable<String?> tripIds) {
    final hash = id.indexOf('#');
    if (hash < 0) return id;
    return '${id.substring(0, hash)}#${_rides(tripIds)}';
  }

  /// The id [itinerary] would be saved under, or null when it can't be.
  static String? idOf(Itinerary itinerary) {
    try {
      return SavedTrip.fromItinerary(itinerary: itinerary).id;
    } on ArgumentError {
      return null;
    }
  }

  /// Builds a saved trip from a chosen [itinerary].
  ///
  /// The itinerary must have come from the API — [Itinerary.sourceJson] is
  /// what gets persisted, so an itinerary assembled in code cannot be saved.
  ///
  /// [fromName] and [toName] are the places the user searched for, when
  /// there were any. Each falls back to the stop the traveller boards or
  /// leaves from, and finally to coordinates.
  ///
  /// The fallback matters as much as the preference. The planner names the
  /// query's own endpoints "START" and "END" whenever they were plain
  /// coordinates, so the outermost leg names are frequently useless — see
  /// [resolveOriginName]. And an origin of "My Location" means nothing when
  /// the trip is reopened from somewhere else, whereas the boarding stop
  /// still does.
  factory SavedTrip.fromItinerary({
    required Itinerary itinerary,
    String? fromName,
    double? fromLat,
    double? fromLon,
    String? toName,
    double? toLat,
    double? toLon,
    TimeSelection? timeSelection,
    String? label,
    DateTime? savedAt,
    List<String> parts = const [],
  }) {
    final json = itinerary.sourceJson;
    if (json == null) {
      throw ArgumentError(
        'Only itineraries parsed from the planner can be saved.',
      );
    }

    // Read back out of the snapshot rather than off the in-memory
    // itinerary, so what is saved is what reopening it will show.
    final snapshot = Itinerary.fromJson(json, isDirect: itinerary.isDirect);
    final firstLeg = snapshot.legs.firstOrNull;
    final lastLeg = snapshot.legs.lastOrNull;

    if (firstLeg == null || lastLeg == null) {
      throw ArgumentError('An itinerary without legs cannot be saved.');
    }

    final resolvedFromLat = fromLat ?? firstLeg.fromLat;
    final resolvedFromLon = fromLon ?? firstLeg.fromLon;
    final resolvedToLat = toLat ?? lastLeg.toLat;
    final resolvedToLon = toLon ?? lastLeg.toLon;
    final stops = stopIdsOf(snapshot.legs);

    return SavedTrip(
      id: buildId(
        itinerary: snapshot,
        fromLat: resolvedFromLat,
        fromLon: resolvedFromLon,
        toLat: resolvedToLat,
        toLon: resolvedToLon,
      ),
      label: label,
      fromName: _resolveEndpointName(
        searched: fromName,
        derived: resolveOriginName(snapshot.legs),
        lat: resolvedFromLat,
        lon: resolvedFromLon,
      ),
      fromLat: resolvedFromLat,
      fromLon: resolvedFromLon,
      fromStopId: stops.from,
      toName: _resolveEndpointName(
        searched: toName,
        derived: resolveDestinationName(snapshot.legs),
        lat: resolvedToLat,
        lon: resolvedToLon,
      ),
      toLat: resolvedToLat,
      toLon: resolvedToLon,
      toStopId: stops.to,
      timeSelection:
          timeSelection ??
          TimeSelection(dateTime: snapshot.startTime, isArriveBy: false),
      departureTime: snapshot.startTime,
      arrivalTime: snapshot.endTime,
      savedAt: savedAt ?? DateTime.now(),
      isDirect: itinerary.isDirect,
      itineraryJson: json,
      parts: parts,
    );
  }

  /// Returns a copy carrying [label] as the user-set name. Pass null to
  /// clear it and fall back to [defaultLabel].
  ///
  /// Deliberately not a general `copyWith`: the label is the only mutable
  /// part of a saved trip, and a nullable `copyWith` parameter cannot tell
  /// "leave it alone" from "clear it".
  SavedTrip withLabel(String? label) {
    return SavedTrip(
      id: id,
      label: label,
      fromName: fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: fromStopId,
      toName: toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: toStopId,
      timeSelection: timeSelection,
      departureTime: departureTime,
      arrivalTime: arrivalTime,
      savedAt: savedAt,
      isDirect: isDirect,
      itineraryJson: itineraryJson,
      liveUpdatedAt: liveUpdatedAt,
      group: group,
      letter: letter,
      parts: parts,
      takenAnyway: takenAnyway,
    );
  }

  /// Whether the start, or the end, has no name but its coordinates: a walk
  /// from My Location, or a point nothing was found at.
  bool get startIsNameless => fromName == _coordinateLabel(fromLat, fromLon);
  bool get endIsNameless => toName == _coordinateLabel(toLat, toLon);

  /// The same connection with its ends called [from] and [to]; null leaves one
  /// as it is.
  SavedTrip withEndNames({String? from, String? to}) {
    if (from == null && to == null) return this;
    return SavedTrip(
      id: id,
      label: label,
      fromName: from ?? fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: fromStopId,
      toName: to ?? toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: toStopId,
      timeSelection: timeSelection,
      departureTime: departureTime,
      arrivalTime: arrivalTime,
      savedAt: savedAt,
      isDirect: isDirect,
      itineraryJson: itineraryJson,
      liveUpdatedAt: liveUpdatedAt,
      group: group,
      letter: letter,
      parts: parts,
      takenAnyway: takenAnyway,
    );
  }

  /// The same connection as a plan of [group], lettered [letter] (null for
  /// a trip with no other plans).
  SavedTrip asPlan({required String group, required String? letter}) {
    return SavedTrip(
      id: id,
      label: label,
      fromName: fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: fromStopId,
      toName: toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: toStopId,
      timeSelection: timeSelection,
      departureTime: departureTime,
      arrivalTime: arrivalTime,
      savedAt: savedAt,
      isDirect: isDirect,
      itineraryJson: itineraryJson,
      liveUpdatedAt: liveUpdatedAt,
      group: group,
      letter: letter,
      parts: parts,
      takenAnyway: takenAnyway,
    );
  }

  /// The same connection, shown past [ride] although that is likely missed or
  /// cancelled; null folds the rest again. See [takenAnyway].
  SavedTrip takingAnyway(String? ride) {
    return SavedTrip(
      id: id,
      label: label,
      fromName: fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: fromStopId,
      toName: toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: toStopId,
      timeSelection: timeSelection,
      departureTime: departureTime,
      arrivalTime: arrivalTime,
      savedAt: savedAt,
      isDirect: isDirect,
      itineraryJson: itineraryJson,
      liveUpdatedAt: liveUpdatedAt,
      group: group,
      letter: letter,
      parts: parts,
      takenAnyway: ride,
    );
  }

  /// The same trip carrying newer real-time data.
  ///
  /// Everything identifying the connection is kept — only the snapshot and
  /// the stamp move. The caller decides whether a refresh is *the same*
  /// connection; a different one is not an update to this trip.
  ///
  /// Returns this trip untouched when [refreshed] has no JSON to store.
  /// Stamping it fresh over the old snapshot would claim times the trip does
  /// not actually carry.
  ///
  /// [at] is when they were asked for; null where nothing new was, and the
  /// stamp stays.
  SavedTrip withLiveItinerary(Itinerary refreshed, {required DateTime? at}) {
    final json = refreshed.sourceJson;
    if (json == null) return this;

    return SavedTrip(
      id: id,
      label: label,
      fromName: fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: fromStopId,
      toName: toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: toStopId,
      timeSelection: timeSelection,
      departureTime: refreshed.startTime,
      arrivalTime: refreshed.endTime,
      savedAt: savedAt,
      isDirect: isDirect,
      itineraryJson: json,
      liveUpdatedAt: at ?? liveUpdatedAt,
      group: group,
      letter: letter,
      parts: parts,
      takenAnyway: takenAnyway,
    );
  }

  /// This connection with the rides the server knows by another trip id
  /// now (old id to new, see `utils/trip_repair.dart`) under their new
  /// ones, so it can be refreshed and looked into again.
  ///
  /// It keeps its [id]: its group, its other plans and the calendar know it
  /// by that. It covers the id it would be saved under now, so the same
  /// connection found in a search shows as saved rather than saved twice.
  SavedTrip withRenumberedRides(Map<String, String> renumbered) {
    final legs = itineraryJson['legs'];
    if (renumbered.isEmpty || legs is! List) return this;
    var repaired = false;
    Object? repair(Object? leg) {
      if (leg is! Map<String, dynamic>) return leg;
      final newId = renumbered[leg['tripId']];
      if (newId == null) return leg;
      repaired = true;
      return {...leg, 'tripId': newId};
    }

    final json = {...itineraryJson, 'legs': legs.map(repair).toList()};
    final asNow = idOf(Itinerary.fromJson(json, isDirect: isDirect));
    final covered = asNow == null || covers(asNow) ? parts : [...parts, asNow];
    if (!repaired && identical(covered, parts)) return this;

    return SavedTrip(
      id: id,
      label: label,
      fromName: fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: fromStopId,
      toName: toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: toStopId,
      timeSelection: timeSelection,
      departureTime: departureTime,
      arrivalTime: arrivalTime,
      savedAt: savedAt,
      isDirect: isDirect,
      itineraryJson: repaired ? json : itineraryJson,
      liveUpdatedAt: liveUpdatedAt,
      group: group,
      letter: letter,
      parts: covered,
      takenAnyway: renumbered[takenAnyway] ?? takenAnyway,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'group': group,
    if (letter != null) 'letter': letter,
    if (label != null) 'label': label,
    'fromName': fromName,
    'fromLat': fromLat,
    'fromLon': fromLon,
    if (fromStopId != null) 'fromStopId': fromStopId,
    'toName': toName,
    'toLat': toLat,
    'toLon': toLon,
    if (toStopId != null) 'toStopId': toStopId,
    'timeSelection': timeSelection.toJson(),
    'departureTime': departureTime.toIso8601String(),
    'arrivalTime': arrivalTime.toIso8601String(),
    'savedAt': savedAt.toIso8601String(),
    'isDirect': isDirect,
    'itinerary': itineraryJson,
    if (liveUpdatedAt != null)
      'liveUpdatedAt': liveUpdatedAt!.toIso8601String(),
    if (parts.isNotEmpty) 'parts': parts,
    if (takenAnyway != null) 'takenAnyway': takenAnyway,
  };

  factory SavedTrip.fromJson(Map<String, dynamic> json) {
    final fromLat = (json['fromLat'] as num).toDouble();
    final fromLon = (json['fromLon'] as num).toDouble();
    final toLat = (json['toLat'] as num).toDouble();
    final toLon = (json['toLon'] as num).toDouble();
    final itineraryJson = json['itinerary'] as Map<String, dynamic>;
    final isDirect = json['isDirect'] as bool? ?? false;

    var fromName = json['fromName'] as String;
    var toName = json['toName'] as String;

    // Trips stored before endpoint names were resolved properly kept the
    // planner's "START"/"END" placeholders. Repair them from the snapshot
    // on read, so an existing list heals itself instead of needing every
    // trip saved again. Only broken entries pay the parse.
    if (isPlaceholderEndpointName(fromName) ||
        isPlaceholderEndpointName(toName)) {
      final legs = Itinerary.fromJson(itineraryJson, isDirect: isDirect).legs;
      fromName = _resolveEndpointName(
        searched: fromName,
        derived: resolveOriginName(legs),
        lat: fromLat,
        lon: fromLon,
      );
      toName = _resolveEndpointName(
        searched: toName,
        derived: resolveDestinationName(legs),
        lat: toLat,
        lon: toLon,
      );
    }

    final storedId = json['id'] as String;
    final id = _currentId(storedId, itineraryJson);
    final storedGroup = json['group'] as String?;
    return SavedTrip(
      id: id,
      // A trip founds its group under its own id, so a group that is the
      // stored id follows the id when it is read back in today's form, as
      // the calendar's keys did. Trips stored before 1.0.5 have no group;
      // the migration adds it, and one that missed it is a group of one.
      group: storedGroup == null || storedGroup == storedId ? id : storedGroup,
      letter: json['letter'] as String?,
      label: json['label'] as String?,
      fromName: fromName,
      fromLat: fromLat,
      fromLon: fromLon,
      fromStopId: json['fromStopId'] as String?,
      toName: toName,
      toLat: toLat,
      toLon: toLon,
      toStopId: json['toStopId'] as String?,
      timeSelection: TimeSelection.fromJson(
        json['timeSelection'] as Map<String, dynamic>,
      ),
      departureTime: DateTime.parse(json['departureTime'] as String),
      arrivalTime: DateTime.parse(json['arrivalTime'] as String),
      savedAt: DateTime.parse(json['savedAt'] as String),
      isDirect: isDirect,
      itineraryJson: itineraryJson,
      liveUpdatedAt: switch (json['liveUpdatedAt']) {
        final String at => DateTime.tryParse(at),
        _ => null,
      },
      // Absent before journeys could be joined on to a saved one: none.
      parts: switch (json['parts']) {
        final List<dynamic> ids => [...ids.whereType<String>()],
        _ => const [],
      },
      // Absent until the rider asks for it.
      takenAnyway: switch (json['takenAnyway']) {
        final String ride => ride,
        _ => null,
      },
    );
  }
}

/// What [ride] is known by, whatever its place in a journey: a refresh may put
/// the legs another way. See [SavedTrip.takenAnyway].
String nameOfRide(Leg ride) => ride.tripId ?? ride.displayName ?? ride.mode;
