import 'dart:convert';
import 'dart:typed_data';

import '../itinerary.dart' show Itinerary, Leg;
import 'json.dart';

/// Structured identifier for one leg, as `/refresh-itinerary` expects in a
/// POST body.
///
/// It pins the leg by its schedule and endpoints rather than by an opaque
/// handle, which is what lets the server re-find the same service after a
/// real-time update.
class LegId {
  const LegId({
    required this.displayName,
    required this.tripId,
    required this.fromId,
    required this.fromLat,
    required this.fromLon,
    required this.toId,
    required this.toLat,
    required this.toLon,
    required this.scheduledStart,
    required this.scheduledEnd,
    required this.mode,
    required this.scheduled,
    this.fromLevel,
    this.toLevel,
  });

  final String displayName;
  final String tripId;
  final String fromId;
  final double fromLat;
  final double fromLon;
  final double? fromLevel;
  final String toId;
  final double toLat;
  final double toLon;
  final double? toLevel;

  /// Scheduled departure, sent as a Unix timestamp in seconds.
  final DateTime scheduledStart;

  /// Scheduled arrival, sent as a Unix timestamp in seconds.
  final DateTime scheduledEnd;

  final String mode;
  final bool scheduled;

  /// Whether this is a ride by a timetable. The server tells by the same.
  bool get isRide => tripId.isNotEmpty;

  Duration get takes => scheduledEnd.difference(scheduledStart);

  /// Builds the identifier for [leg].
  ///
  /// Falls back to the leg's real times when it carries no scheduled ones,
  /// which is the case for street legs.
  factory LegId.fromLeg(Leg leg) => LegId(
    displayName: leg.displayName ?? '',
    tripId: leg.tripId ?? '',
    fromId: leg.from.stopId ?? '',
    fromLat: leg.from.lat,
    fromLon: leg.from.lon,
    fromLevel: leg.from.level,
    toId: leg.to.stopId ?? '',
    toLat: leg.to.lat,
    toLon: leg.to.lon,
    toLevel: leg.to.level,
    scheduledStart: leg.scheduledStartTime ?? leg.startTime,
    scheduledEnd: leg.scheduledEndTime ?? leg.endTime,
    mode: leg.mode,
    scheduled: leg.scheduled,
  );

  factory LegId.fromJson(Map<String, dynamic> json) => LegId(
    displayName: asString(json['displayName']) ?? '',
    tripId: asString(json['tripId']) ?? '',
    fromId: asString(json['fromId']) ?? '',
    fromLat: asDouble(json['fromLat']) ?? 0.0,
    fromLon: asDouble(json['fromLon']) ?? 0.0,
    fromLevel: asDouble(json['fromLevel']),
    toId: asString(json['toId']) ?? '',
    toLat: asDouble(json['toLat']) ?? 0.0,
    toLon: asDouble(json['toLon']) ?? 0.0,
    toLevel: asDouble(json['toLevel']),
    scheduledStart: _fromUnix(json['schedStart']),
    scheduledEnd: _fromUnix(json['schedEnd']),
    mode: asString(json['mode']) ?? 'WALK',
    scheduled: asBool(json['scheduled']) ?? true,
  );

  /// Reads the leg out of an opaque id. The server leaves out what is empty,
  /// but a leg without a mode or a time says nothing the app could use.
  factory LegId._fromProto(Uint8List bytes) {
    final fields = _ProtoFields.read(bytes);
    final mode = fields.text(11);
    if (mode.isEmpty) throw const FormatException('leg without a mode');
    return LegId(
      displayName: fields.text(1),
      tripId: fields.text(2),
      fromId: fields.text(3),
      fromLat: fields.number(4) ?? 0.0,
      fromLon: fields.number(5) ?? 0.0,
      toId: fields.text(6),
      toLat: fields.number(7) ?? 0.0,
      toLon: fields.number(8) ?? 0.0,
      scheduledStart: fields.time(9),
      scheduledEnd: fields.time(10),
      mode: mode,
      scheduled: fields.integer(12) != 0,
      fromLevel: fields.number(13),
      toLevel: fields.number(14),
    );
  }

  Map<String, dynamic> toJson() => {
    'displayName': displayName,
    'tripId': tripId,
    'fromId': fromId,
    'fromLat': fromLat,
    'fromLon': fromLon,
    if (fromLevel != null) 'fromLevel': fromLevel,
    'toId': toId,
    'toLat': toLat,
    'toLon': toLon,
    if (toLevel != null) 'toLevel': toLevel,
    'schedStart': scheduledStart.millisecondsSinceEpoch ~/ 1000,
    'schedEnd': scheduledEnd.millisecondsSinceEpoch ~/ 1000,
    'mode': mode,
    'scheduled': scheduled,
  };

  static DateTime _fromUnix(Object? value) =>
      DateTime.fromMillisecondsSinceEpoch(
        (asInt(value) ?? 0) * 1000,
        isUtc: true,
      );
}

/// Structured identifier for a whole itinerary.
///
/// This is what the POST form of `/refresh-itinerary` takes. The opaque
/// [Itinerary.id] string is a different encoding of the same thing and only
/// works with the GET form — the server rejects it in a POST body with
/// `value is not an object`.
class ItineraryId {
  const ItineraryId({required this.legs});

  final List<LegId> legs;

  factory ItineraryId.fromItinerary(Itinerary itinerary) =>
      ItineraryId(legs: itinerary.legs.map(LegId.fromLeg).toList());

  factory ItineraryId.fromJson(Map<String, dynamic> json) =>
      ItineraryId(legs: asList(json['legs'], LegId.fromJson));

  /// Reads the opaque [Itinerary.id], or null when it can't be.
  ///
  /// It is base64 of a protobuf message, MOTIS's `itinerary_id.proto`, with
  /// the same fields as the structured form. What a newer server adds is
  /// skipped. That format is the server's own business, though, so an id the
  /// app can't read may still be a good one: send it as it is.
  static ItineraryId? tryDecode(String opaque) {
    try {
      final bytes = base64.decode(base64.normalize(opaque));
      final legs = [
        for (final leg in _ProtoFields.read(bytes).messages(1))
          LegId._fromProto(leg),
      ];
      return legs.isEmpty ? null : ItineraryId(legs: legs);
    } on FormatException {
      return null;
    }
  }

  /// The way to the first ride, which the server takes as one leg however
  /// many it answers with. Null when the journey starts with a ride, or has
  /// none.
  LegId? get firstMile => _hasRide && !legs.first.isRide ? legs.first : null;

  /// The way from the last ride, as [firstMile] at the other end.
  LegId? get lastMile => _hasRide && !legs.last.isRide ? legs.last : null;

  bool get _hasRide => legs.any((leg) => leg.isRide);

  Map<String, dynamic> toJson() => {
    'legs': [for (final leg in legs) leg.toJson()],
  };
}

/// The fields of one protobuf message by their number, each with every value
/// it was given. Anything not as expected throws a [FormatException].
class _ProtoFields {
  const _ProtoFields._(this._values);

  static const int _varintType = 0;
  static const int _fixed64Type = 1;
  static const int _bytesType = 2;
  static const int _fixed32Type = 5;

  /// A 64-bit number takes no more than ten bytes of seven bits.
  static const int _maxVarintBytes = 10;

  /// The end of the year 9999: past any timetable, and well within what a
  /// [DateTime] can hold.
  static const int _maxUnixSeconds = 253402300799;

  final Map<int, List<Object>> _values;

  factory _ProtoFields.read(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final values = <int, List<Object>>{};
    var at = 0;

    int skip(int length) {
      if (length < 0 || length > bytes.length - at) {
        throw const FormatException('cut off');
      }
      final start = at;
      at += length;
      return start;
    }

    int varint() {
      var value = 0;
      for (var i = 0; i < _maxVarintBytes; i++) {
        final byte = bytes[skip(1)];
        value |= (byte & 0x7f) << (7 * i);
        if (byte < 0x80) return value;
      }
      throw const FormatException('endless number');
    }

    while (at < bytes.length) {
      final tag = varint();
      final Object value;
      switch (tag & 7) {
        case _varintType:
          value = varint();
        case _fixed64Type:
          value = data.getFloat64(skip(8), Endian.little);
        case _bytesType:
          final length = varint();
          final start = skip(length);
          value = Uint8List.sublistView(bytes, start, start + length);
        case _fixed32Type:
          value = data.getFloat32(skip(4), Endian.little);
        default:
          throw const FormatException('unknown kind of field');
      }
      (values[tag >> 3] ??= []).add(value);
    }
    return _ProtoFields._(values);
  }

  /// Every value of [field], which all have to be of the kind asked for.
  List<T> _all<T extends Object>(int field) => [
    for (final value in _values[field] ?? const <Object>[])
      value is T ? value : throw FormatException('field $field is no $T'),
  ];

  List<Uint8List> messages(int field) => _all<Uint8List>(field);

  String text(int field) => switch (_all<Uint8List>(field)) {
    [..., final last] => utf8.decode(last),
    _ => '',
  };

  double? number(int field) => _all<double>(field).lastOrNull;

  int integer(int field) => _all<int>(field).lastOrNull ?? 0;

  /// A Unix timestamp in seconds.
  DateTime time(int field) {
    final seconds = integer(field);
    if (seconds <= 0 || seconds > _maxUnixSeconds) {
      throw FormatException('field $field is no time');
    }
    return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
  }
}
