import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../file_too_large.dart';
import 'pin.dart';

const String _kKmlNamespace = 'http://www.opengis.net/kml/2.2';

/// The name of the KML inside a KMZ that Google Earth opens first.
const String _kKmzMainFile = 'doc.kml';

/// [pins] as a KML document: one Placemark each, Transportia+'s fields in
/// its ExtendedData.
Uint8List encodeKml(List<Pin> pins, {required String title}) {
  final builder = XmlBuilder()
    ..processing('xml', 'version="1.0" encoding="UTF-8"');
  builder.element(
    'kml',
    namespaces: {_kKmlNamespace: null},
    nest: () {
      builder.element(
        'Document',
        nest: () {
          builder.element('name', nest: title);
          for (final pin in pins) {
            _placemark(builder, pin);
          }
        },
      );
    },
  );
  return utf8.encode(builder.buildDocument().toXmlString(pretty: true));
}

void _placemark(XmlBuilder builder, Pin pin) {
  builder.element(
    'Placemark',
    nest: () {
      if (pin.name case final name?) builder.element('name', nest: name);
      if (pin.fields.isNotEmpty) {
        builder.element(
          'ExtendedData',
          nest: () {
            for (final MapEntry(:key, :value) in pin.fields.entries) {
              builder.element(
                'Data',
                attributes: {'name': '$kPinPrefix:$key'},
                nest: () => builder.element('value', nest: value),
              );
            }
          },
        );
      }
      builder.element(
        'Point',
        nest: () =>
            builder.element('coordinates', nest: '${pin.lon},${pin.lat}'),
      );
    },
  );
}

/// [kml] zipped the way Google Earth writes a KMZ.
Uint8List encodeKmz(Uint8List kml) => ZipEncoder().encodeBytes(
  Archive()..add(ArchiveFile.bytes(_kKmzMainFile, kml)),
);

/// Every KML inside a KMZ. CoMaps and Organic Maps export several lists as
/// one KML each, and a `doc.kml` that only links to them. Throws
/// [FileTooLarge] when they unpack to more than a KML picked on its own may
/// hold.
List<Uint8List> unzipKmz(Uint8List kmz) {
  final kmls = ZipDecoder().decodeBytes(kmz).files.where(_isKml).toList();
  if (kmls.isEmpty) throw const FormatException('No KML in the KMZ');
  // The sizes the zip declares, which unpacking then never goes past; a
  // negative one would lift that limit.
  final unpackedBytes = kmls.fold(0, (sum, file) => sum + file.size);
  if (kmls.any((file) => file.size < 0) ||
      unpackedBytes > FileTooLarge.limitBytes) {
    throw const FileTooLarge();
  }
  return [for (final file in kmls) file.content];
}

/// Hidden files are left out: macOS zips a `._doc.kml` beside a `doc.kml`,
/// which is no KML.
bool _isKml(ArchiveFile file) {
  final name = file.name.split('/').last.toLowerCase();
  return file.isFile && name.endsWith('.kml') && !name.startsWith('.');
}

/// Every Placemark in [document] with a Point, wherever its folders put
/// it. Lines, areas and tracks have none and are left out.
List<Pin> decodeKml(XmlDocument document) => [
  for (final placemark in document.descendantElements.where(
    (element) => element.localName == 'Placemark',
  ))
    ?_pinOf(placemark),
];

Pin? _pinOf(XmlElement placemark) {
  final point = placemark.descendantElements
      .where((element) => element.localName == 'Point')
      .firstOrNull;
  final coordinates = point?.descendantElements
      .where((element) => element.localName == 'coordinates')
      .firstOrNull
      ?.innerText
      .trim();
  if (coordinates == null || coordinates.isEmpty) return null;
  // "lon,lat[,alt]"; a Point has one, so anything after whitespace is not
  // this one's.
  final parts = coordinates.split(RegExp(r'\s+')).first.split(',');
  if (parts.length < 2) return null;
  final lon = double.tryParse(parts[0]);
  final lat = double.tryParse(parts[1]);
  if (lat == null || lon == null || !Pin.isOnEarth(lat, lon)) return null;

  return Pin(
    name: _child(placemark, 'name')?.innerText,
    lat: lat,
    lon: lon,
    fields: _fieldsOf(placemark),
  );
}

/// Transportia+'s fields among the Placemark's ExtendedData.
Map<String, String> _fieldsOf(XmlElement placemark) {
  final fields = <String, String>{};
  final data = _child(placemark, 'ExtendedData')?.childElements ?? [];
  for (final entry in data.where((element) => element.localName == 'Data')) {
    final name = entry.getAttribute('name');
    if (name == null || !name.startsWith('$kPinPrefix:')) continue;
    final value = _child(entry, 'value')?.innerText;
    if (value != null) fields[name.substring(kPinPrefix.length + 1)] = value;
  }
  return fields;
}

XmlElement? _child(XmlElement parent, String localName) => parent.childElements
    .where((element) => element.localName == localName)
    .firstOrNull;
