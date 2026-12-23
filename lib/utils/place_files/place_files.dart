import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../../models/geo_file_format.dart';
import '../../services/favorites_service.dart';
import '../file_too_large.dart';
import 'geojson.dart';
import 'gpx.dart';
import 'kml.dart';
import 'pin.dart';

/// What the exported file calls itself, where an app shows a title.
const String _kTitle = 'Transportia+ saved places';

/// A file that is not a map file this app reads, or is one but broken.
class UnreadablePlaceFile implements Exception {
  const UnreadablePlaceFile(this.cause);

  final Object cause;

  @override
  String toString() => 'UnreadablePlaceFile: $cause';
}

/// The name an export of [format] is saved under on [day].
String placeFileName(GeoFileFormat format, DateTime day) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'transportia-places-${day.year}-${two(day.month)}-${two(day.day)}'
      '.${format.extension}';
}

/// [places] as a file of [format].
Uint8List encodePlaces(List<FavoritePlace> places, GeoFileFormat format) {
  final pins = places.map(Pin.of).toList();
  return switch (format) {
    GeoFileFormat.kmz => encodeKmz(encodeKml(pins, title: _kTitle)),
    GeoFileFormat.kml => encodeKml(pins, title: _kTitle),
    GeoFileFormat.gpx => encodeGpx(pins, title: _kTitle),
    GeoFileFormat.geoJson => encodeGeoJson(pins, title: _kTitle),
  };
}

/// Which format [bytes] are in, from what they hold rather than the file's
/// name: a phone's file picker does not always keep it. Null for none of
/// them.
GeoFileFormat? sniffPlaceFile(Uint8List bytes) {
  if (_isZip(bytes)) return GeoFileFormat.kmz;
  final text = _text(bytes).trimLeft();
  if (text.startsWith('{')) return GeoFileFormat.geoJson;
  if (!text.startsWith('<')) return null;
  // The root element's name, after any declaration and comments.
  final root = RegExp(r'<([A-Za-z_][\w.\-]*:)?(kml|gpx)\b').firstMatch(text);
  return switch (root?.group(2)) {
    'kml' => GeoFileFormat.kml,
    'gpx' => GeoFileFormat.gpx,
    _ => null,
  };
}

/// The places [bytes] hold, one per pin, each under a new id.
///
/// Throws [UnreadablePlaceFile] when the file is none of the formats or
/// cannot be read as the one it is. A readable file without pins gives an
/// empty list. Throws [FileTooLarge] for a KMZ that unpacks past the limit.
List<FavoritePlace> decodePlaces(Uint8List bytes, {required DateTime now}) {
  final format = sniffPlaceFile(bytes);
  if (format == null) {
    throw const UnreadablePlaceFile('not a KMZ, KML, GPX or GeoJSON file');
  }
  final List<Pin> pins;
  try {
    pins = switch (format) {
      GeoFileFormat.kmz => [
        for (final kml in unzipKmz(bytes))
          ...decodeKml(XmlDocument.parse(_text(kml))),
      ],
      GeoFileFormat.kml => decodeKml(XmlDocument.parse(_text(bytes))),
      GeoFileFormat.gpx => decodeGpx(XmlDocument.parse(_text(bytes))),
      GeoFileFormat.geoJson => decodeGeoJson(jsonDecode(_text(bytes))),
    };
  } on FormatException catch (e) {
    throw UnreadablePlaceFile(e);
  } on XmlException catch (e) {
    throw UnreadablePlaceFile(e);
  }
  return [
    for (final (i, pin) in pins.indexed)
      pin.toPlace(id: 'fav_import_${now.microsecondsSinceEpoch}_$i', now: now),
  ];
}

/// A zip archive starts with "PK\x03\x04".
bool _isZip(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x50 &&
    bytes[1] == 0x4B &&
    bytes[2] == 0x03 &&
    bytes[3] == 0x04;

/// [bytes] as text, without the byte order mark some editors write.
String _text(Uint8List bytes) {
  final text = utf8.decode(bytes, allowMalformed: true);
  return text.startsWith('﻿') ? text.substring(1) : text;
}
