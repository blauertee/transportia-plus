import 'station_names.dart';

/// PROTOTYPE, not used by any screen yet: what a walk from the stop [from]
/// to the stop [to] is said to lead to, on a line that has just named [from].
///
/// Null where a rider calls both the same station ("S+U Berlin
/// Hauptbahnhof" to itself, "Offenburg" to "Offenburg Bahnhof"): naming it
/// again says nothing, the platforms do. Where the feed names another part of
/// the station, that is what matters: "Tram/Bus" from "Leipzig Hbf" to
/// "Leipzig, Hauptbahnhof (Tram/Bus)". Any other stop goes by its name.
String? walkTarget(String from, String to) {
  if (shortStationName(from) != shortStationName(to)) return stopInWords(to);
  final part = _part(to);
  if (part != null && part != _part(from)) return part;
  // One town's two coach stops: "Paris (Bercy Seine)", "Paris (Gallieni)".
  final here = _bracketed(from);
  final there = _bracketed(to);
  return here != null && there != null && here != there ? to : null;
}

/// [name] within a sentence: without the town in its brackets, which a walk
/// never leaves ("U Strausberger Platz (Berlin)"). Kept whole where hardly
/// anything would be left ("Paris (Bercy Seine)").
String stopInWords(String name) {
  final bare = name.replaceFirst(_brackets, '').trim();
  return bare.contains(' ') ? bare : name;
}

final RegExp _brackets = RegExp(r'\s*\(([^)]*)\)\s*$');

/// The bracketed end of [name] where it says which part of a station it is,
/// not which town the station is in ("Alexanderplatz (Berlin)").
String? _part(String name) {
  final bracketed = _bracketed(name);
  return bracketed != null && _stationPart.hasMatch(bracketed)
      ? bracketed
      : null;
}

String? _bracketed(String name) => _brackets.firstMatch(name)?.group(1);

final RegExp _stationPart = RegExp(
  r'\b(tram|bus|zob|stadtbahn|u-bahn|s-bahn|fernbus|tief|oben|unten)\b',
  caseSensitive: false,
);
