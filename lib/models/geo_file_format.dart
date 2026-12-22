/// The map file formats saved places can be exported to and imported from.
///
/// Each one carries every place as a pin with its name and position; the
/// alias, icon and stop id ride along in fields other apps ignore, so a file
/// made by Transportia+ comes back whole.
enum GeoFileFormat {
  kmz(
    label: 'KMZ',
    extension: 'kmz',
    mimeType: 'application/vnd.google-earth.kmz',
    apps: 'Google Earth, Google My Maps, Organic Maps',
  ),
  kml(
    label: 'KML',
    extension: 'kml',
    mimeType: 'application/vnd.google-earth.kml+xml',
    apps: 'The same as KMZ, unzipped',
  ),
  gpx(
    label: 'GPX',
    extension: 'gpx',
    mimeType: 'application/gpx+xml',
    apps: 'OsmAnd, Komoot, Garmin devices',
  ),
  geoJson(
    label: 'GeoJSON',
    extension: 'geojson',
    mimeType: 'application/geo+json',
    apps: 'uMap, QGIS, websites',
  );

  const GeoFileFormat({
    required this.label,
    required this.extension,
    required this.mimeType,
    required this.apps,
  });

  final String label;

  /// The file name's ending, without the dot.
  final String extension;

  /// What the file is said to be when handed to another app.
  final String mimeType;

  /// Where riders are likely to take a file of this kind.
  final String apps;

  /// What an import accepts: "KMZ, KML, GPX or GeoJSON".
  static String get importable {
    final labels = values.map((format) => format.label).toList();
    return '${labels.take(labels.length - 1).join(', ')} or ${labels.last}';
  }
}
