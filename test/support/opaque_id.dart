import 'dart:convert';
import 'dart:typed_data';

import 'package:transportia/models/transitous/itinerary_id.dart';

/// An id as the server writes it (MOTIS's `itinerary_id.proto`), for the
/// journeys no capture has. [legExtra] is put on the end of every leg and
/// [extra] on the end of the id, both as raw protobuf.
String opaqueId(
  List<LegId> legs, {
  List<int> legExtra = const [],
  List<int> extra = const [],
}) => base64.encode([
  for (final leg in legs) ...protoBytes(1, [..._leg(leg), ...legExtra]),
  ...extra,
]);

/// One leg of [opaqueId]: on foot or on wheels, or a ride with a [tripId].
LegId idLeg(String mode, Duration takes, {String tripId = ''}) {
  final start = DateTime.utc(2026, 12, 31, 10);
  return LegId(
    displayName: tripId.isEmpty ? '' : 'S7',
    tripId: tripId,
    fromId: '',
    fromLat: 52.5219,
    fromLon: 13.4132,
    toId: '',
    toLat: 52.5163,
    toLon: 13.3777,
    scheduledStart: start,
    scheduledEnd: start.add(takes),
    mode: mode,
    scheduled: true,
  );
}

LegId idRide() =>
    idLeg('SUBURBAN', const Duration(minutes: 20), tripId: 'a trip');

List<int> protoBytes(int field, List<int> value) => [
  ..._varint(field << 3 | 2),
  ..._varint(value.length),
  ...value,
];

List<int> protoInt(int field, int value) => [
  ..._varint(field << 3),
  ..._varint(value),
];

List<int> _double(int field, double value) => [
  ..._varint(field << 3 | 1),
  ...(ByteData(8)..setFloat64(0, value, Endian.little)).buffer.asUint8List(),
];

/// The server leaves out what is empty.
List<int> _text(int field, String value) =>
    value.isEmpty ? const [] : protoBytes(field, utf8.encode(value));

List<int> _leg(LegId leg) => [
  ..._text(1, leg.displayName),
  ..._text(2, leg.tripId),
  ..._text(3, leg.fromId),
  ..._double(4, leg.fromLat),
  ..._double(5, leg.fromLon),
  ..._text(6, leg.toId),
  ..._double(7, leg.toLat),
  ..._double(8, leg.toLon),
  ...protoInt(9, leg.scheduledStart.millisecondsSinceEpoch ~/ 1000),
  ...protoInt(10, leg.scheduledEnd.millisecondsSinceEpoch ~/ 1000),
  ..._text(11, leg.mode),
  if (leg.scheduled) ...protoInt(12, 1),
  if (leg.fromLevel case final level?) ..._double(13, level),
  if (leg.toLevel case final level?) ..._double(14, level),
];

List<int> _varint(int value) => [
  for (; value >= 0x80; value >>= 7) value & 0x7f | 0x80,
  value,
];
