/// A station name short enough for one column or one line: "S Südkreuz Bhf
/// (Berlin)" becomes "Südkreuz", "S+U Berlin Hauptbahnhof" "Berlin Hbf".
///
/// A "City, Stop" name keeps the stop alone, unless the stop is only the
/// station itself: "Leipzig, Hauptbahnhof" is "Leipzig Hbf", not "Hbf".
String shortStationName(String name) {
  var short = name
      .replaceFirst(RegExp(r'^(S\+U|S|U)\s+'), '')
      .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
      .replaceAll(RegExp(r'\s+(Bhf|Bahnhof)$'), '')
      .replaceAll('Hauptbahnhof', 'Hbf');
  if (short.contains(', ')) {
    final parts = short.split(', ');
    final stop = parts.last.trim();
    short = _stationOnly.hasMatch(stop)
        ? '${parts[parts.length - 2].trim()} $stop'
        : stop;
  }
  return short.trim();
}

/// A stop name that says only "the station", with no place in it.
final RegExp _stationOnly = RegExp(r'^(Hbf|Bf|Bhf|Bahnhof)$');
