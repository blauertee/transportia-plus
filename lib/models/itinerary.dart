import 'transitous/alert.dart';
import 'transitous/enums.dart';
import 'transitous/json.dart';
import 'transitous/leg_details.dart';
import 'transitous/place.dart';
import 'transitous/rental.dart';
import 'transitous/step_instruction.dart';
import '../utils/duration_formatter.dart';
import '../utils/app_log.dart';
import '../utils/leg_zones.dart';

export 'transitous/alert.dart' show Alert;
export 'transitous/enums.dart';
export 'transitous/leg_details.dart' show Category, TicketUrls;
export 'transitous/place.dart' show TransitPlace;
export 'transitous/rental.dart' show Rental, RentalVehicleType;
export 'transitous/step_instruction.dart' show StepInstruction;

/// Modes the traveller covers under their own power or in their own vehicle,
/// as opposed to riding a service.
///
/// The mode alone does not settle it: `ODM` is also what MOTIS calls a
/// timetabled demand-responsive bus (GTFS route type 715), which has a trip,
/// stops and a line like any other ride. [Leg.isStreet] tells them apart.
const Set<String> kStreetModes = {
  'WALK',
  'BIKE',
  'CAR',
  'CAR_PARKING',
  'CAR_DROPOFF',
  'RENTAL',
  'ODM',
};

/// A stop a leg passes through without the rider boarding or alighting.
///
/// MOTIS returns the same `Place` object here as for leg endpoints, so this is
/// an alias rather than a separate model.
typedef IntermediateStop = TransitPlace;

class FareInfo {
  final double amount;
  final String currency;

  FareInfo({required this.amount, required this.currency});

  factory FareInfo.fromJson(Map<String, dynamic> json) {
    return FareInfo(
      amount: json['amount']?.toDouble() ?? 0.0,
      currency: json['currency'] ?? '',
    );
  }
}

class TicketProduct {
  final String name;
  final double amount;
  final String currency;
  final String? fareMediaName;
  final String? fareMediaType;

  TicketProduct({
    required this.name,
    required this.amount,
    required this.currency,
    this.fareMediaName,
    this.fareMediaType,
  });

  factory TicketProduct.fromJson(Map<String, dynamic> json) {
    final media = json['media'];
    final Map<String, dynamic> mediaMap = media is Map<String, dynamic>
        ? media
        : {};
    return TicketProduct(
      name: json['name'] ?? '',
      amount: json['amount']?.toDouble() ?? 0.0,
      currency: json['currency'] ?? '',
      fareMediaName: mediaMap['fareMediaName'],
      fareMediaType: mediaMap['fareMediaType'],
    );
  }
}

class FareOption {
  final List<TicketProduct> products;

  FareOption({required this.products});

  factory FareOption.fromJson(List<dynamic> json) {
    return FareOption(
      products: json
          .whereType<Map<String, dynamic>>()
          .map((p) => TicketProduct.fromJson(p))
          .toList(),
    );
  }
}

class RouteBadge {
  final String name;
  final String? routeColor;
  final String? routeTextColor;

  RouteBadge({required this.name, this.routeColor, this.routeTextColor});
}

class FareLegInfo {
  final List<RouteBadge> routeBadges;
  final List<FareOption> options;

  /// A deep link straight to buying this fare, when the agency exposes one
  /// (GTFS `ticketUrls`). Preferred to [fareUrl] wherever both exist.
  final String? ticketUrl;

  /// The agency's general fare-information page (GTFS `agencyFareUrl`), shown
  /// only when there is no more specific [ticketUrl].
  final String? fareUrl;

  FareLegInfo({
    required this.routeBadges,
    required this.options,
    this.ticketUrl,
    this.fareUrl,
  });

  String get _optionsKey => options
      .map(
        (o) => o.products
            .map(
              (p) =>
                  '${p.name}|${p.amount}|${p.currency}|${p.fareMediaName}|${p.fareMediaType}',
            )
            .join(','),
      )
      .join(';');
}

class EncodedPolyline {
  final String points;
  final int precision;
  final int length;

  EncodedPolyline({
    required this.points,
    required this.precision,
    required this.length,
  });

  factory EncodedPolyline.fromJson(Map<String, dynamic> json) {
    return EncodedPolyline(
      points: json['points'] ?? '',
      precision: json['precision'] ?? 5,
      length: json['length'] ?? 0,
    );
  }
}

class Itinerary {
  final int duration;
  final DateTime startTime;
  final DateTime endTime;
  final int transfers;

  /// Opaque handle identifying this exact itinerary, used to refresh it in a
  /// single request via `/refresh-itinerary`.
  ///
  /// Runs to roughly 1.3 KB, which is why the refresh call uses POST. Null for
  /// itineraries parsed from a snapshot saved before the app started reading
  /// this field.
  final String? id;
  final List<Leg> legs;
  final bool isDirect;
  final FareInfo? fare;
  final List<FareLegInfo> ticketInfo;

  /// The raw API object this itinerary was parsed from, kept so the
  /// itinerary can be persisted and re-parsed without hand-written
  /// serializers for the whole model tree. Null for itineraries that were
  /// not built from an API response.
  ///
  /// It says what [legs] say: [withLegs] puts each leg's own JSON in, so a
  /// saved trip that stores it after a real-time refresh reopens on the live
  /// times rather than on the plan. Null when any leg has no JSON to give.
  final Map<String, dynamic>? sourceJson;

  /// Where [sourceJson] keeps [plannedStartTime] once a refresh has moved
  /// [startTime]. The app's own key, not the planner's; it is stored with
  /// saved trips, so it keeps this name.
  static const String _plannedStartKey = 'plannedStartTime';

  Itinerary({
    required this.duration,
    required this.startTime,
    required this.endTime,
    required this.transfers,
    required this.legs,
    this.id,
    this.isDirect = false,
    this.fare,
    this.ticketInfo = const [],
    this.sourceJson,
  });

  bool get hasTicketInfo => ticketInfo.isNotEmpty;

  /// The time zones of where it starts and ends, which [startTime] and
  /// [endTime] are shown in.
  String? get startTz => legs.firstOrNull?.from.tz;
  String? get endTz => legs.lastOrNull?.to.tz;

  /// When the planner first said this connection leaves, however a refresh
  /// has moved [startTime] since. Part of what makes it the same
  /// connection, so a delay does not turn a saved trip into another one.
  DateTime get plannedStartTime =>
      asDateTime(sourceJson?[_plannedStartKey]) ?? startTime;

  /// This journey, known to have been planned to leave [at] however live data
  /// has moved [startTime]: what one asked of the planner on the day, or put
  /// together from legs with live times, doesn't say of itself.
  Itinerary plannedToLeave(DateTime at) {
    final json = sourceJson;
    if (json == null || at.isAtSameMomentAs(plannedStartTime)) return this;
    return Itinerary(
      duration: duration,
      startTime: startTime,
      endTime: endTime,
      transfers: transfers,
      legs: legs,
      id: id,
      isDirect: isDirect,
      fare: fare,
      ticketInfo: ticketInfo,
      sourceJson: {...json, _plannedStartKey: at.toUtc().toIso8601String()},
    );
  }

  /// Whether any leg's times came from the real-time feed, at planning or at
  /// a later refresh.
  bool get hasLiveTimes => legs.any((leg) => leg.realTime);

  /// Whether any leg is a ride on a scheduled service. Walking, cycling and
  /// shared vehicles carry no trip id.
  bool get hasTransit => legs.any((leg) => leg.isRide);

  /// The street legs before the first ride: the way to the first station, on
  /// foot, by bike or on a shared vehicle (a walk to it, the ride, a walk on).
  ///
  /// This is the stretch the planner calls the pre-transit offset, and which a
  /// refresh has to find again. Empty when the journey starts on a ride or has
  /// none at all.
  ///
  /// Told apart by mode rather than trip id: a ride a refresh could not find
  /// again comes back without its trip id, and is still a ride.
  List<Leg> get firstMileLegs {
    final firstRide = legs.indexWhere((leg) => !leg.isStreet);
    return firstRide <= 0 ? const [] : legs.sublist(0, firstRide);
  }

  /// The street legs after the last ride, as [firstMileLegs] at the other end.
  List<Leg> get lastMileLegs {
    final lastRide = legs.lastIndexWhere((leg) => !leg.isStreet);
    if (lastRide < 0 || lastRide == legs.length - 1) return const [];
    return legs.sublist(lastRide + 1);
  }

  /// Everything from the first ride to the last: the rides and the changes
  /// between them.
  List<Leg> get rideLegs =>
      legs.sublist(firstMileLegs.length, legs.length - lastMileLegs.length);

  /// Whether two rides follow each other here with no walk between: a change
  /// the planner has not worked out, as in a journey joined in the app.
  /// MOTIS reads it as staying seated, and the map has no walk to draw.
  bool get hasBareChange {
    for (var i = 1; i < legs.length; i++) {
      if (Leg.isBareChange(legs[i - 1], legs[i])) return true;
    }
    return false;
  }

  /// Returns a copy of this itinerary with [newLegs] substituted in,
  /// recomputing the fields derived from the leg list (e.g. after a
  /// real-time refresh updates individual legs).
  ///
  /// With [id], the planner's id for the journey [newLegs] make, which the
  /// snapshot keeps too; otherwise this one's.
  Itinerary withLegs(List<Leg> newLegs, {String? id}) {
    if (newLegs.isEmpty) return this;
    // Rides, not everything that is not a walk: a bike or a shared scooter
    // to the station is no change of vehicle.
    final transitLegCount = newLegs.where((l) => !l.isStreet).length;
    final duration = newLegs.last.endTime
        .difference(newLegs.first.startTime)
        .inSeconds;
    final transfers = transitLegCount > 0 ? transitLegCount - 1 : 0;
    return Itinerary(
      duration: duration,
      startTime: newLegs.first.startTime,
      endTime: newLegs.last.endTime,
      transfers: transfers,
      legs: newLegs,
      id: id ?? this.id,
      isDirect: isDirect,
      fare: fare,
      ticketInfo: ticketInfo,
      sourceJson: _snapshotWith(newLegs, duration, transfers, id: id),
    );
  }

  /// [sourceJson] with [newLegs] in place of its own, and the times and
  /// count of changes that follow from them. Fares, ticketing and the
  /// refresh handle stay as planned, as they do on the model.
  Map<String, dynamic>? _snapshotWith(
    List<Leg> newLegs,
    int duration,
    int transfers, {
    String? id,
  }) {
    final json = sourceJson;
    if (json == null) return null;
    final legsJson = <Map<String, dynamic>>[];
    for (final leg in newLegs) {
      final legJson = leg.sourceJson;
      // A leg built in code has nothing to store, and a snapshot without it
      // would not be this itinerary.
      if (legJson == null) return null;
      legsJson.add(legJson);
    }
    return {
      ...json,
      _plannedStartKey: json[_plannedStartKey] ?? json['startTime'],
      'id': ?id ?? json['id'],
      'duration': duration,
      'startTime': legsJson.first['startTime'],
      'endTime': legsJson.last['endTime'],
      'transfers': transfers,
      'legs': legsJson,
    };
  }

  double get walkingDistance {
    double totalDistance = 0.0;
    for (final leg in legs) {
      if (leg.mode == 'WALK' && leg.distance != null) {
        totalDistance += leg.distance!;
      }
    }
    return totalDistance;
  }

  /// Rule-of-thumb energy cost of walking a kilometre, for an average adult
  /// at an average pace. A real figure would need the traveller's weight and
  /// stride, which the app does not ask for.
  static const double _caloriesPerWalkedKilometre = 50;

  int get calories {
    final walkingKm = walkingDistance / kMetresPerKilometre;
    return (walkingKm * _caloriesPerWalkedKilometre).round();
  }

  factory Itinerary.fromJson(
    Map<String, dynamic> json, {
    bool isDirect = false,
  }) {
    final legsJson = json['legs'] as List;
    final legs = [
      for (final (i, zones) in zonesOfLegs(legsJson).indexed)
        Leg.fromJson(legsJson[i], zones: zones),
    ];

    FareInfo? fare;
    var ticketInfo = <FareLegInfo>[];
    if (json['fareTransfers'] != null &&
        (json['fareTransfers'] as List).isNotEmpty) {
      final fareTransfer = (json['fareTransfers'] as List).first;
      if (fareTransfer['transferProducts'] != null &&
          (fareTransfer['transferProducts'] as List).isNotEmpty) {
        fare = FareInfo.fromJson(
          (fareTransfer['transferProducts'] as List).first,
        );
      }

      try {
        final routeBadgesByFareLeg = <String, List<RouteBadge>>{};
        // A leg's own ticketing deep link is preferred to its agency's
        // general fare page. Both are keyed like the badges above, so they
        // land on the same fare leg below.
        final ticketUrlByFareLeg = <String, String>{};
        final fareUrlByFareLeg = <String, String>{};
        for (final leg in legs) {
          if (leg.fareTransferIndex == null ||
              leg.effectiveFareLegIndex == null) {
            continue;
          }
          final key = '${leg.fareTransferIndex}:${leg.effectiveFareLegIndex}';
          final ticketUrl = leg.ticketUrls?.web;
          if (ticketUrl != null && ticketUrl.isNotEmpty) {
            ticketUrlByFareLeg.putIfAbsent(key, () => ticketUrl);
          }
          final fareUrl = leg.agencyFareUrl;
          if (fareUrl != null && fareUrl.isNotEmpty) {
            fareUrlByFareLeg.putIfAbsent(key, () => fareUrl);
          }

          final name = leg.routeShortName ?? leg.displayName;
          if (name == null || name.isEmpty) continue;
          final badges = routeBadgesByFareLeg.putIfAbsent(key, () => []);
          if (!badges.any((b) => b.name == name)) {
            badges.add(
              RouteBadge(
                name: name,
                routeColor: leg.routeColor,
                routeTextColor: leg.routeTextColor,
              ),
            );
          }
        }

        final rawTicketInfo = <FareLegInfo>[];
        final transfers = json['fareTransfers'] as List;
        for (var t = 0; t < transfers.length; t++) {
          final legProducts = transfers[t]['effectiveFareLegProducts'];
          if (legProducts is! List) continue;
          for (var i = 0; i < legProducts.length; i++) {
            final legOptions = legProducts[i];
            if (legOptions is! List) continue;
            final options = legOptions
                .whereType<List<dynamic>>()
                .map((o) => FareOption.fromJson(o))
                .where((o) => o.products.isNotEmpty)
                .toList();
            if (options.isEmpty) continue;
            final key = '$t:$i';
            rawTicketInfo.add(
              FareLegInfo(
                routeBadges: routeBadgesByFareLeg[key] ?? const [],
                options: options,
                ticketUrl: ticketUrlByFareLeg[key],
                fareUrl: fareUrlByFareLeg[key],
              ),
            );
          }
        }

        // Merge fare legs that share identical ticket options.
        final mergedByKey = <String, FareLegInfo>{};
        final order = <String>[];
        for (final entry in rawTicketInfo) {
          final key = entry._optionsKey;
          final existing = mergedByKey[key];
          if (existing == null) {
            mergedByKey[key] = entry;
            order.add(key);
          } else {
            final combinedBadges = [...existing.routeBadges];
            for (final badge in entry.routeBadges) {
              if (!combinedBadges.any((b) => b.name == badge.name)) {
                combinedBadges.add(badge);
              }
            }
            mergedByKey[key] = FareLegInfo(
              routeBadges: combinedBadges,
              options: existing.options,
              ticketUrl: existing.ticketUrl ?? entry.ticketUrl,
              fareUrl: existing.fareUrl ?? entry.fareUrl,
            );
          }
        }
        ticketInfo = order.map((key) => mergedByKey[key]!).toList();
      } catch (e, stackTrace) {
        AppLog.error(
          'Itinerary',
          'Error parsing ticket info',
          error: e,
          stackTrace: stackTrace,
        );
      }
    }

    return Itinerary(
      duration: asInt(json['duration']) ?? 0,
      startTime: DateTime.parse(json['startTime']),
      endTime: DateTime.parse(json['endTime']),
      transfers: asInt(json['transfers']) ?? 0,
      legs: legs,
      id: asString(json['id']),
      isDirect: isDirect,
      fare: fare,
      ticketInfo: ticketInfo,
      sourceJson: json,
    );
  }
}

/// One train that several rides are on under trip ids of their own, as the
/// journeys shown together know it: by the id of the first of them. See
/// `withOneIdPerTrain`.
class KnownTrain {
  const KnownTrain(this.tripId, this.stops);

  final String tripId;

  /// Where it calls, as far as those rides say, each stop as the first of them
  /// names it.
  final List<TransitPlace> stops;
}

class Leg {
  /// Travel mode as returned by the API. Kept as a string because the app
  /// compares it against feed-specific values in several places; use
  /// [transitMode] for the typed form.
  final String mode;

  /// Where the leg starts and ends. MOTIS returns a full `Place` here, so
  /// times, tracks, alerts and flex windows all live on these.
  final TransitPlace from;
  final TransitPlace to;

  final DateTime startTime;
  final DateTime endTime;
  final DateTime? scheduledStartTime;
  final DateTime? scheduledEndTime;
  final int duration;
  final double? distance;

  /// True when this leg is backed by real-time data.
  final bool realTime;

  /// True when the leg exists in the published schedule, as opposed to being
  /// an added or unscheduled service.
  final bool scheduled;

  final String? routeShortName;
  final String? routeLongName;
  final String? displayName;
  final String? headsign;
  final String? routeId;
  final String? routeUrl;
  final String? routeColor;
  final String? routeTextColor;
  final int? routeType;

  /// GTFS direction the trip runs in, used to tell the two ends of a line
  /// apart.
  final String? directionId;

  final String? agencyName;
  final String? agencyUrl;
  final String? agencyFareUrl;
  final String? agencyId;
  final String? tripId;
  final String? tripShortName;

  /// First and last stop of the whole trip, which usually extend beyond this
  /// leg. Useful for showing where a service starts and terminates.
  final TransitPlace? tripFrom;
  final TransitPlace? tripTo;

  /// Vehicle category, e.g. `IC` / `InterCity`. NeTEx datasets only.
  final Category? category;

  /// Dataset the leg came from, for attribution.
  final String? source;

  final bool cancelled;
  final List<IntermediateStop> intermediateStops;
  final List<Alert> alerts;
  final EncodedPolyline? legGeometry;

  /// Turn-by-turn instructions for street legs, when detailed legs are
  /// requested.
  final List<StepInstruction> steps;

  /// Vehicle-sharing details, set on `RENTAL` legs.
  final Rental? rental;

  /// Connections that could stand in for this ride, when leg alternatives
  /// are requested: each one leaves after the ride before it arrives and
  /// arrives before the ride after it leaves.
  ///
  /// Each is a short journey of its own — normally a footpath, a ride and a
  /// footpath — because the replacement may leave from another platform or
  /// stop. Empty on street legs, and on every leg of an interlined chain but
  /// the first.
  final List<List<Leg>> alternatives;

  final bool interlineWithPreviousLeg;
  final int? fareTransferIndex;
  final int? effectiveFareLegIndex;

  /// Set when the trip repeats on a looped calendar; the value is the date the
  /// loop started, meaning the times are extrapolated rather than published.
  final DateTime? loopedCalendarSince;

  final bool? bikesAllowed;
  final WheelchairAccessibility? wheelchairAccessible;

  /// Whether boarding requires a reservation.
  final Reservation? reservation;

  final TicketUrls? ticketUrls;

  /// The train this ride is on as the journeys it is shown with know it, where
  /// they ride it under another trip id: see `withOneIdPerTrain`. In memory
  /// only. [tripId] stays the one the planner knows the ride by.
  final KnownTrain? knownAs;

  /// The raw API object this leg was parsed from, patched along with the
  /// leg by [withRealTimeFrom] and [sliceBetween] so it always says what the
  /// leg says. [Itinerary.withLegs] builds its snapshot from these. Null for
  /// legs built in code.
  final Map<String, dynamic>? sourceJson;

  Leg({
    required this.mode,
    required this.from,
    required this.to,
    required this.startTime,
    required this.endTime,
    required this.duration,
    this.scheduledStartTime,
    this.scheduledEndTime,
    this.distance,
    this.realTime = false,
    this.scheduled = true,
    this.routeShortName,
    this.routeLongName,
    this.displayName,
    this.headsign,
    this.routeId,
    this.routeUrl,
    this.routeColor,
    this.routeTextColor,
    this.routeType,
    this.directionId,
    this.agencyName,
    this.agencyUrl,
    this.agencyFareUrl,
    this.agencyId,
    this.tripId,
    this.tripShortName,
    this.tripFrom,
    this.tripTo,
    this.category,
    this.source,
    this.cancelled = false,
    this.intermediateStops = const [],
    this.alerts = const [],
    this.legGeometry,
    this.steps = const [],
    this.rental,
    this.alternatives = const [],
    this.interlineWithPreviousLeg = false,
    this.fareTransferIndex,
    this.effectiveFareLegIndex,
    this.loopedCalendarSince,
    this.bikesAllowed,
    this.wheelchairAccessible,
    this.reservation,
    this.ticketUrls,
    this.knownAs,
    this.sourceJson,
  });

  /// Typed form of [mode]; null when the server sends a mode this build does
  /// not know.
  TransitMode? get transitMode => TransitMode.fromWire(mode);

  /// A ride on a scheduled service, which is what carries a trip id. Street
  /// legs and shared vehicles have none.
  bool get isRide => tripId?.isNotEmpty ?? false;

  /// Covered on foot, by bike, by car, on a shared vehicle or in an on-demand
  /// taxi: a street mode with no trip to ride. A timetabled on-demand bus is
  /// `ODM` too, but its trip id makes it a ride.
  bool get isStreet => kStreetModes.contains(mode) && !isRide;

  /// Ridden or driven, and not by a timetable: the rider's own bike, a car, or
  /// a shared vehicle. It leaves when the rider does.
  bool get isOnWheels => isStreet && transitMode != TransitMode.walk;

  /// Whether [after] follows [before] as a change with no walk between: two
  /// rides on different trips. One trip in two legs, or a vehicle that
  /// carries on as another trip ([interlineWithPreviousLeg]), is staying
  /// seated.
  static bool isBareChange(Leg before, Leg after) {
    if (before.isStreet || after.isStreet) return false;
    if (after.interlineWithPreviousLeg) return false;
    return before.tripId == null || before.tripId != after.tripId;
  }

  /// A timetabled ride that only runs when booked ahead, such as a German
  /// Rufbus or Anruf-Sammel-Taxi. MOTIS sends no booking rules for these, so
  /// the mode is all there is to go on.
  bool get runsOnDemand => isRide && transitMode == TransitMode.odm;

  String get fromName => from.name;
  String get toName => to.name;
  double get fromLat => from.lat;
  double get fromLon => from.lon;
  double get toLat => to.lat;
  double get toLon => to.lon;
  String? get fromStopId => from.stopId;
  String? get toStopId => to.stopId;
  String? get fromTrack => from.track;
  String? get toTrack => to.track;
  String? get fromScheduledTrack => from.scheduledTrack;
  String? get toScheduledTrack => to.scheduledTrack;

  /// This leg as planned, but no longer possible.
  Leg withCancelled() => withRealTimeFrom(this, cancelled: true);

  /// This street leg, [by] later (or sooner). [gotIn] is when the ride before
  /// it gets in, which its first place says too.
  Leg movedBy(Duration by, {DateTime? gotIn}) {
    final json = sourceJson;
    final reached = to.arrival?.add(by);
    if (json == null) {
      return withRealTimeFrom(
        Leg(
          mode: mode,
          from: TransitPlace(
            name: from.name,
            lat: from.lat,
            lon: from.lon,
            tz: from.tz,
            arrival: gotIn,
          ),
          to: TransitPlace(
            name: to.name,
            lat: to.lat,
            lon: to.lon,
            tz: to.tz,
            arrival: reached,
          ),
          startTime: startTime.add(by),
          endTime: endTime.add(by),
          duration: duration,
          realTime: realTime,
          scheduled: scheduled,
        ),
        cancelled: cancelled,
      );
    }
    String written(DateTime at) => at.toUtc().toIso8601String();
    Map<String, dynamic> place(String key, DateTime? arrival) => {
      ...?asMap(json[key]),
      if (arrival != null) 'arrival': written(arrival),
    };
    return Leg.fromJson(
      {
        ...json,
        'startTime': written(startTime.add(by)),
        'endTime': written(endTime.add(by)),
        'from': place('from', gotIn),
        'to': place('to', reached),
      },
      zones: (from: from.tz, to: to.tz),
    );
  }

  /// Returns a copy of this leg with the real-time fields (times, delay,
  /// cancellation, track, intermediate stops, alerts) refreshed from
  /// [fresh], while keeping itinerary-specific context (fare indices,
  /// geometry) from this leg. [cancelled] overrides the fresh leg's own.
  ///
  /// The trip id comes from [fresh] when it has one: a ride the server
  /// found again after its timetable was renumbered is only reachable by
  /// its new id. See `utils/trip_repair.dart`.
  Leg withRealTimeFrom(Leg fresh, {bool? cancelled}) =>
      _with(fresh, cancelled: cancelled, knownAs: knownAs);

  /// This ride with the live times of [copy], the same stretch of the same
  /// train under another trip id. Its own id, stops and planned times stay.
  Leg withTimesOfCopy(Leg copy) => _with(copy, isCopy: true, knownAs: knownAs);

  /// This ride, known as [train] among the journeys it is shown with.
  Leg onTrain(KnownTrain? train) => _with(this, knownAs: train);

  Leg _with(
    Leg fresh, {
    required KnownTrain? knownAs,
    bool? cancelled,
    bool isCopy = false,
  }) {
    T? planned<T>(T? own, T? given) => isCopy ? own ?? given : given ?? own;
    final isCancelled = cancelled ?? fresh.cancelled;
    final takesStops = fresh.intermediateStops.isNotEmpty;
    // A ride a refresh could not find again comes back as a stand-in
    // without its trip id, whose only alert is the server's error text.
    final takesAlerts =
        fresh.alerts.isNotEmpty && (fresh.isRide || !fresh.cancelled);
    final takesAlternatives = fresh.alternatives.isNotEmpty;
    return Leg(
      mode: mode,
      from: from.mergeRealTime(fresh.from),
      to: to.mergeRealTime(fresh.to),
      startTime: fresh.startTime,
      endTime: fresh.endTime,
      scheduledStartTime: planned(scheduledStartTime, fresh.scheduledStartTime),
      scheduledEndTime: planned(scheduledEndTime, fresh.scheduledEndTime),
      duration: fresh.duration,
      distance: distance,
      realTime: fresh.realTime,
      scheduled: fresh.scheduled,
      routeShortName: routeShortName,
      routeLongName: routeLongName,
      displayName: displayName,
      headsign: headsign,
      routeId: routeId,
      routeUrl: routeUrl,
      routeColor: routeColor,
      routeTextColor: routeTextColor,
      routeType: routeType,
      directionId: directionId,
      agencyName: agencyName,
      agencyUrl: agencyUrl,
      agencyFareUrl: agencyFareUrl,
      agencyId: agencyId,
      tripId: fresh.isRide && !isCopy ? fresh.tripId : tripId,
      tripShortName: tripShortName,
      tripFrom: planned(tripFrom, fresh.tripFrom),
      tripTo: planned(tripTo, fresh.tripTo),
      category: category,
      source: source,
      cancelled: isCancelled,
      intermediateStops: takesStops
          ? fresh.intermediateStops
          : intermediateStops,
      alerts: takesAlerts ? fresh.alerts : alerts,
      legGeometry: legGeometry,
      steps: steps,
      rental: rental,
      alternatives: takesAlternatives ? fresh.alternatives : alternatives,
      interlineWithPreviousLeg: interlineWithPreviousLeg,
      fareTransferIndex: fareTransferIndex,
      effectiveFareLegIndex: effectiveFareLegIndex,
      loopedCalendarSince: fresh.loopedCalendarSince ?? loopedCalendarSince,
      bikesAllowed: bikesAllowed,
      wheelchairAccessible: wheelchairAccessible,
      reservation: reservation,
      ticketUrls: ticketUrls,
      knownAs: knownAs,
      sourceJson: _realTimeJsonFrom(
        fresh,
        isCopy: isCopy,
        cancelled: isCancelled,
        takesStops: takesStops,
        takesAlerts: takesAlerts,
        takesAlternatives: takesAlternatives,
      ),
    );
  }

  /// Fields [withRealTimeFrom] takes from the fresh leg as they are.
  static const List<String> _liveKeys = [
    'startTime',
    'endTime',
    'duration',
    'realTime',
    'scheduled',
  ];

  /// Fields [withRealTimeFrom] takes from the fresh leg when it has them, and
  /// [withTimesOfCopy] only where this one has none.
  static const List<String> _liveWhenGivenKeys = [
    'scheduledStartTime',
    'scheduledEndTime',
    'tripFrom',
    'tripTo',
    'loopedCalendarSince',
  ];

  /// [sourceJson] as [withRealTimeFrom] changes the leg, making the choices
  /// it made. Null when either leg has no JSON.
  Map<String, dynamic>? _realTimeJsonFrom(
    Leg fresh, {
    required bool isCopy,
    required bool cancelled,
    required bool takesStops,
    required bool takesAlerts,
    required bool takesAlternatives,
  }) {
    final planned = sourceJson;
    final live = fresh.sourceJson;
    if (planned == null || live == null) return null;
    Map<String, dynamic> place(String key) => TransitPlace.mergeRealTimeJson(
      asMap(planned[key]) ?? const {},
      asMap(live[key]) ?? const {},
    );
    Object? pick(String key, {required bool fromFresh}) =>
        fromFresh ? live[key] : planned[key];
    return withoutNulls({
      ...planned,
      'from': place('from'),
      'to': place('to'),
      for (final key in _liveKeys) key: live[key],
      for (final key in _liveWhenGivenKeys)
        key: isCopy ? planned[key] ?? live[key] : live[key] ?? planned[key],
      if (fresh.isRide && !isCopy) 'tripId': fresh.tripId,
      'cancelled': cancelled,
      'intermediateStops': pick('intermediateStops', fromFresh: takesStops),
      'alerts': pick('alerts', fromFresh: takesAlerts),
      'alternatives': pick('alternatives', fromFresh: takesAlternatives),
    });
  }

  /// The part of this leg that [from] → [to] actually travels.
  ///
  /// `/trip` answers with the service end to end — the S7 from Ahrensfelde to
  /// Potsdam — whatever slice of it a journey uses. Taken whole it put every
  /// station on the line into an expanded leg, and moved the leg's own
  /// departure to the start of the line.
  ///
  /// Returns this leg untouched when either endpoint is not on it. A wrong
  /// slice is worse than an unsliced one: the times would then belong to
  /// somewhere the traveller never goes.
  Leg sliceBetween(TransitPlace from, TransitPlace to) {
    final sequence = [this.from, ...intermediateStops, this.to];

    final start = sequence.indexWhere((place) => _samePlace(place, from));
    if (start < 0) return this;

    // Searched backwards: a line that calls at a stop twice — a loop, or a
    // service that reverses — should give the later visit, or the slice
    // would end before it began.
    var end = -1;
    for (var i = sequence.length - 1; i > start; i--) {
      if (_samePlace(sequence[i], to)) {
        end = i;
        break;
      }
    }
    if (end < 0) return this;
    if (start == 0 && end == sequence.length - 1) return this;

    final origin = sequence[start];
    final destination = sequence[end];
    final departs = origin.timeAtStop ?? startTime;
    final arrives = destination.timeAtTerminus ?? endTime;

    return Leg(
      mode: mode,
      from: origin,
      to: destination,
      startTime: departs,
      endTime: arrives,
      scheduledStartTime: origin.scheduledDeparture ?? scheduledStartTime,
      scheduledEndTime: destination.scheduledArrival ?? scheduledEndTime,
      duration: arrives.difference(departs).inSeconds,
      distance: distance,
      realTime: realTime,
      scheduled: scheduled,
      routeShortName: routeShortName,
      routeLongName: routeLongName,
      displayName: displayName,
      headsign: headsign,
      routeId: routeId,
      routeUrl: routeUrl,
      routeColor: routeColor,
      routeTextColor: routeTextColor,
      routeType: routeType,
      directionId: directionId,
      agencyName: agencyName,
      agencyUrl: agencyUrl,
      agencyFareUrl: agencyFareUrl,
      agencyId: agencyId,
      tripId: tripId,
      tripShortName: tripShortName,
      // The whole service either side of the slice, which is exactly what
      // these two are for.
      tripFrom: tripFrom ?? sequence.first,
      tripTo: tripTo ?? sequence.last,
      category: category,
      source: source,
      cancelled: cancelled,
      intermediateStops: sequence.sublist(start + 1, end),
      alerts: alerts,
      legGeometry: legGeometry,
      steps: steps,
      rental: rental,
      alternatives: alternatives,
      interlineWithPreviousLeg: interlineWithPreviousLeg,
      fareTransferIndex: fareTransferIndex,
      effectiveFareLegIndex: effectiveFareLegIndex,
      loopedCalendarSince: loopedCalendarSince,
      bikesAllowed: bikesAllowed,
      wheelchairAccessible: wheelchairAccessible,
      reservation: reservation,
      ticketUrls: ticketUrls,
      knownAs: knownAs,
      sourceJson: _slicedJson(start, end, departs: departs, arrives: arrives),
    );
  }

  /// [sourceJson] cut down as [sliceBetween] cuts the leg, from [start] to
  /// [end] in the leg's stops end to end. Null when there is no JSON, or
  /// when its stops do not line up with the parsed ones.
  Map<String, dynamic>? _slicedJson(
    int start,
    int end, {
    required DateTime departs,
    required DateTime arrives,
  }) {
    final json = sourceJson;
    if (json == null) return null;
    final stops = json['intermediateStops'];
    final stopsJson = stops is List ? stops : const [];
    // The parser skips a stop it cannot read, which would shift every
    // index after it.
    if (stopsJson.length != intermediateStops.length) return null;
    final sequence = [json['from'], ...stopsJson, json['to']];
    final origin = asMap(sequence[start]) ?? const {};
    final destination = asMap(sequence[end]) ?? const {};
    return withoutNulls({
      ...json,
      'from': sequence[start],
      'to': sequence[end],
      'startTime': departs.toUtc().toIso8601String(),
      'endTime': arrives.toUtc().toIso8601String(),
      'scheduledStartTime':
          origin['scheduledDeparture'] ?? json['scheduledStartTime'],
      'scheduledEndTime':
          destination['scheduledArrival'] ?? json['scheduledEndTime'],
      'duration': arrives.difference(departs).inSeconds,
      'tripFrom': json['tripFrom'] ?? sequence.first,
      'tripTo': json['tripTo'] ?? sequence.last,
      'intermediateStops': sequence.sublist(start + 1, end),
    });
  }

  /// Whether two places are the same station.
  ///
  /// A stop id may name a platform (`…:900170004:2:52`) where the other side
  /// names the station (`…:900170004`), so the parent counts as an id too.
  /// Names decide it when no id matches, which is what makes two platforms of
  /// one station meet.
  static bool _samePlace(TransitPlace a, TransitPlace b) {
    Set<String> keys(TransitPlace p) => {
      for (final key in [p.stopId, p.parentId])
        if (key != null && key.isNotEmpty) key,
    };

    final aKeys = keys(a);
    final bKeys = keys(b);
    if (aKeys.intersection(bKeys).isNotEmpty) return true;
    return a.name.isNotEmpty && a.name == b.name;
  }

  /// `alternatives` is a list of leg lists, one per stand-in connection.
  static List<List<Leg>> _alternativesFromJson(Object? value) {
    if (value is! List) return const [];
    return List.unmodifiable([
      for (final alternative in value)
        if (alternative is List) asList(alternative, Leg.fromJson),
    ]);
  }

  /// [zones] are those of its ends, for a leg of a journey: a place that
  /// names none has them from the one next to it, see [zonesOfLegs].
  factory Leg.fromJson(Map<String, dynamic> json, {LegZones? zones}) {
    try {
      final legGeometry = asMap(json['legGeometry']);
      final tripFrom = asMap(json['tripFrom']);
      final tripTo = asMap(json['tripTo']);
      final category = asMap(json['category']);
      final rental = asMap(json['rental']);
      final ticketUrls = asMap(json['ticketUrls']);
      final ends = zones ?? zonesOfLegs([json]).single;

      return Leg(
        mode: asString(json['mode']) ?? 'WALK',
        from: TransitPlace.fromJson(
          asMap(json['from']) ?? const {},
          near: ends.from,
        ),
        to: TransitPlace.fromJson(asMap(json['to']) ?? const {}, near: ends.to),
        startTime: DateTime.parse(json['startTime']),
        endTime: DateTime.parse(json['endTime']),
        scheduledStartTime: asDateTime(json['scheduledStartTime']),
        scheduledEndTime: asDateTime(json['scheduledEndTime']),
        duration: asInt(json['duration']) ?? 0,
        distance: asDouble(json['distance']),
        realTime: asBool(json['realTime']) ?? false,
        scheduled: asBool(json['scheduled']) ?? true,
        routeShortName: asString(json['routeShortName']),
        routeLongName: asString(json['routeLongName']),
        displayName: asString(json['displayName']),
        headsign: asString(json['headsign']),
        routeId: asString(json['routeId']),
        routeUrl: asString(json['routeUrl']),
        routeColor: asString(json['routeColor']),
        routeTextColor: asString(json['routeTextColor']),
        routeType: asInt(json['routeType']),
        directionId: asString(json['directionId']),
        agencyName: asString(json['agencyName']),
        agencyUrl: asString(json['agencyUrl']),
        agencyFareUrl: asString(json['agencyFareUrl']),
        agencyId: asString(json['agencyId']),
        tripId: asString(json['tripId']),
        tripShortName: asString(json['tripShortName']),
        tripFrom: tripFrom == null ? null : TransitPlace.fromJson(tripFrom),
        tripTo: tripTo == null ? null : TransitPlace.fromJson(tripTo),
        category: category == null ? null : Category.fromJson(category),
        source: asString(json['source']),
        cancelled: asBool(json['cancelled']) ?? false,
        intermediateStops: asList(
          json['intermediateStops'],
          (stop) => TransitPlace.fromJson(stop, near: ends.from),
        ),
        alerts: asList(json['alerts'], Alert.fromJson),
        legGeometry: legGeometry == null || legGeometry.isEmpty
            ? null
            : EncodedPolyline.fromJson(legGeometry),
        steps: asList(json['steps'], StepInstruction.fromJson),
        rental: rental == null ? null : Rental.fromJson(rental),
        alternatives: _alternativesFromJson(json['alternatives']),
        interlineWithPreviousLeg:
            asBool(json['interlineWithPreviousLeg']) ?? false,
        fareTransferIndex: asInt(json['fareTransferIndex']),
        effectiveFareLegIndex: asInt(json['effectiveFareLegIndex']),
        loopedCalendarSince: asDateTime(json['loopedCalendarSince']),
        bikesAllowed: asBool(json['bikesAllowed']),
        wheelchairAccessible: WheelchairAccessibility.fromWire(
          json['wheelchairAccessible'],
        ),
        reservation: Reservation.fromWire(json['reservation']),
        ticketUrls: ticketUrls == null ? null : TicketUrls.fromJson(ticketUrls),
        sourceJson: json,
      );
    } catch (e, stackTrace) {
      AppLog.error(
        'Itinerary',
        'Error parsing Leg',
        error: e,
        stackTrace: stackTrace,
      );
      // Field names only: the values hold stop names and coordinates.
      AppLog.debug('Itinerary', 'Leg fields: ${json.keys.join(', ')}');
      rethrow;
    }
  }
}
