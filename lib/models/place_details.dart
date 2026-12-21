/// An OpenStreetMap element, as MOTIS names where a place came from.
///
/// MOTIS gives a place the id `node/[578429141]`, `way/[60541581]` or
/// `relation/[…]`; Nominatim looks the same element up as `N578429141`.
class OsmRef {
  const OsmRef(this.type, this.id);

  /// `N`, `W` or `R`, as Nominatim's `osm_ids` wants it.
  final String type;
  final int id;

  static final RegExp _motisId = RegExp(r'^(node|way|relation)/\[(\d+)\]$');

  static const Map<String, String> _types = {
    'node': 'N',
    'way': 'W',
    'relation': 'R',
  };

  /// Null for anything else: a stop's feed id, an address MOTIS invented.
  static OsmRef? parse(String motisId) {
    final match = _motisId.firstMatch(motisId.trim());
    if (match == null) return null;
    final id = int.tryParse(match.group(2)!);
    if (id == null) return null;
    return OsmRef(_types[match.group(1)]!, id);
  }

  /// The element a feature of the map's vector tiles stands for.
  ///
  /// OpenMapTiles numbers each feature `osm_id * 10 + kind`, with kind 1 a
  /// node, 2 a way and 3 a relation: `16619270281` is node 1661927028. The
  /// map hands the id over as a number or, from Android, as its digits.
  /// Null for anything else.
  static OsmRef? fromTileId(Object? tileId) {
    final value = switch (tileId) {
      final int n => n,
      final num n when n == n.truncateToDouble() => n.toInt(),
      final String s => int.tryParse(s),
      _ => null,
    };
    if (value == null || value <= 0) return null;
    final type = _tileKinds[value % _kTileKindBase];
    if (type == null) return null;
    final id = value ~/ _kTileKindBase;
    if (id == 0) return null;
    return OsmRef(type, id);
  }

  /// The last decimal digit of a tile feature's id says what kind of
  /// element it is.
  static const int _kTileKindBase = 10;

  static const Map<int, String> _tileKinds = {1: 'N', 2: 'W', 3: 'R'};

  /// The id Nominatim's lookup takes.
  String get lookupId => '$type$id';

  /// The id MOTIS gives the same element, `node/[578429141]`: what the
  /// geocoder calls a place it found there.
  String get motisId {
    final kind = _types.entries.firstWhere((e) => e.value == type).key;
    return '$kind/[$id]';
  }

  @override
  bool operator ==(Object other) =>
      other is OsmRef && other.type == type && other.id == id;

  @override
  int get hashCode => Object.hash(type, id);
}

/// What OpenStreetMap knows about a place beyond its name: the facts a
/// details sheet shows. Each is null when the map does not say.
class PlaceDetails {
  const PlaceDetails({
    this.street,
    this.locality,
    this.openingHours,
    this.phone,
    this.website,
    this.wheelchair,
    this.level,
  });

  /// "Schönhauser Allee 10-11".
  final String? street;

  /// "10119 Berlin".
  final String? locality;

  /// In OSM's own syntax, e.g. `Mo-Sa 07:00-23:30`.
  final String? openingHours;

  final String? phone;
  final String? website;

  /// `yes`, `limited` or `no`.
  final String? wheelchair;

  /// The floor, e.g. `0` or `2`.
  final String? level;

  bool get isEmpty =>
      street == null &&
      locality == null &&
      openingHours == null &&
      phone == null &&
      website == null &&
      wheelchair == null &&
      level == null;

  /// One result of Nominatim's `/lookup` with `addressdetails` and
  /// `extratags`.
  ///
  /// Mappers write the same fact under more than one key; the plain key
  /// wins over its `contact:` form, as OSM's wiki recommends the plain one.
  factory PlaceDetails.fromNominatim(Map<String, dynamic> json) {
    final address = json['address'];
    final tags = json['extratags'];
    String? pick(Object? map, List<String> keys) {
      if (map is! Map) return null;
      for (final key in keys) {
        final value = map[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
      return null;
    }

    String? join(List<String?> parts) {
      final present = [
        for (final p in parts)
          if (p != null) p,
      ];
      return present.isEmpty ? null : present.join(' ');
    }

    final road = pick(address, const ['road', 'pedestrian', 'footway']);
    return PlaceDetails(
      street: road == null
          ? null
          : join([
              road,
              pick(address, const ['house_number']),
            ]),
      locality: join([
        pick(address, const ['postcode']),
        pick(address, const ['city', 'town', 'village', 'municipality']),
      ]),
      openingHours: pick(tags, const ['opening_hours']),
      phone: pick(tags, const ['phone', 'contact:phone']),
      website: pick(tags, const ['website', 'contact:website', 'url']),
      wheelchair: pick(tags, const ['wheelchair']),
      level: pick(tags, const ['level']),
    );
  }
}
