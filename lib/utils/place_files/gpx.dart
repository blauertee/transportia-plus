import 'dart:convert';
import 'dart:typed_data';

import 'package:xml/xml.dart';

import 'pin.dart';

const String _kGpxNamespace = 'http://www.topografix.com/GPX/1/1';

/// [pins] as GPX waypoints, Transportia+'s fields in each one's
/// extensions.
Uint8List encodeGpx(List<Pin> pins, {required String title}) {
  final builder = XmlBuilder()
    ..processing('xml', 'version="1.0" encoding="UTF-8"');
  builder.element(
    'gpx',
    namespaces: {_kGpxNamespace: null, kPinNamespace: kPinPrefix},
    attributes: {'version': '1.1', 'creator': 'Transportia+'},
    nest: () {
      builder.element(
        'metadata',
        nest: () => builder.element('name', nest: title),
      );
      for (final pin in pins) {
        _waypoint(builder, pin);
      }
    },
  );
  return utf8.encode(builder.buildDocument().toXmlString(pretty: true));
}

void _waypoint(XmlBuilder builder, Pin pin) {
  builder.element(
    'wpt',
    attributes: {'lat': '${pin.lat}', 'lon': '${pin.lon}'},
    nest: () {
      if (pin.name case final name?) builder.element('name', nest: name);
      if (pin.fields.isEmpty) return;
      builder.element(
        'extensions',
        nest: () {
          for (final MapEntry(:key, :value) in pin.fields.entries) {
            builder.element(key, namespace: kPinNamespace, nest: value);
          }
        },
      );
    },
  );
}

/// The waypoints of [document]. Routes and tracks are lines and are left
/// out, even though their points look alike.
List<Pin> decodeGpx(XmlDocument document) {
  final root = document.rootElement;
  return [
    for (final waypoint in root.childElements.where(
      (element) => element.localName == 'wpt',
    ))
      ?_pinOf(waypoint),
  ];
}

Pin? _pinOf(XmlElement waypoint) {
  final lat = double.tryParse(waypoint.getAttribute('lat') ?? '');
  final lon = double.tryParse(waypoint.getAttribute('lon') ?? '');
  if (lat == null || lon == null || !Pin.isOnEarth(lat, lon)) return null;
  final name = waypoint.childElements
      .where((element) => element.localName == 'name')
      .firstOrNull
      ?.innerText;
  return Pin(name: name, lat: lat, lon: lon, fields: _fieldsOf(waypoint));
}

/// Transportia+'s fields among the waypoint's extensions, known by their
/// namespace whatever prefix the file gave it.
Map<String, String> _fieldsOf(XmlElement waypoint) {
  final extensions = waypoint.childElements
      .where((element) => element.localName == 'extensions')
      .firstOrNull;
  if (extensions == null) return const {};
  return {
    for (final field in extensions.childElements)
      if (field.namespaceUri == kPinNamespace) field.localName: field.innerText,
  };
}
