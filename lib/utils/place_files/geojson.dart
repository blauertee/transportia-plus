import 'dart:convert';
import 'dart:typed_data';

import 'pin.dart';

/// [pins] as a GeoJSON FeatureCollection of Points, Transportia+'s fields
/// among each one's properties under a `transportia:` prefix.
Uint8List encodeGeoJson(List<Pin> pins, {required String title}) {
  final collection = {
    'type': 'FeatureCollection',
    'name': title,
    'features': [
      for (final pin in pins)
        {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [pin.lon, pin.lat],
          },
          'properties': {
            'name': ?pin.name,
            for (final MapEntry(:key, :value) in pin.fields.entries)
              '$kPinPrefix:$key': value,
          },
        },
    ],
  };
  return utf8.encode(const JsonEncoder.withIndent('  ').convert(collection));
}

/// The Points of [json]: a FeatureCollection, one Feature, or a bare
/// geometry. Lines and areas are left out.
List<Pin> decodeGeoJson(Object? json) {
  if (json is! Map) throw const FormatException('Not a GeoJSON object');
  return switch (json['type']) {
    'FeatureCollection' => [
      for (final feature in _list(json['features']))
        if (feature is Map) ?_pinOf(feature['geometry'], feature['properties']),
    ],
    'Feature' => [?_pinOf(json['geometry'], json['properties'])],
    'Point' => [?_pinOf(json, null)],
    _ => throw const FormatException('Not a GeoJSON object'),
  };
}

Pin? _pinOf(Object? geometry, Object? properties) {
  if (geometry is! Map || geometry['type'] != 'Point') return null;
  final coordinates = geometry['coordinates'];
  if (coordinates is! List || coordinates.length < 2) return null;
  final [lon, lat, ...] = coordinates;
  if (lon is! num || lat is! num) return null;
  if (!Pin.isOnEarth(lat.toDouble(), lon.toDouble())) return null;

  final props = properties is Map ? properties : const {};
  final fields = <String, String>{};
  for (final MapEntry(:key, :value) in props.entries) {
    if (key is! String || !key.startsWith('$kPinPrefix:')) continue;
    if (value is String) fields[key.substring(kPinPrefix.length + 1)] = value;
  }
  return Pin(
    name: _nameIn(props),
    lat: lat.toDouble(),
    lon: lon.toDouble(),
    fields: fields,
  );
}

/// What [properties] call their pin. Google Takeout names a starred place
/// within its `location`, and older exports of it under `Title`.
String? _nameIn(Map<Object?, Object?> properties) {
  final location = properties['location'];
  return _text(properties['name']) ??
      _text(properties['title']) ??
      _text(properties['label']) ??
      _text(location is Map ? location['name'] : null) ??
      _text(properties['Title']);
}

List<Object?> _list(Object? value) => value is List ? value : const [];

/// [value] when it is text worth showing as a name.
String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;
