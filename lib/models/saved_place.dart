import '../utils/geo_utils.dart';
import '../utils/same_place.dart';
import 'transitous/enums.dart';
import 'transitous/json.dart';

class SavedPlace {
  const SavedPlace({
    required this.name,
    required this.type,
    required this.lat,
    required this.lon,
    required this.importance,
    this.stopId,
    this.city,
    this.countryCode,
    this.modes = const [],
    this.tz,
  });

  static const int keyPrecision = 5;
  static const int defaultImportance = 15;

  final String name;
  final String type;
  final double lat;
  final double lon;
  final int importance;

  /// The feed's id for this stop, when the place was saved from one. Null for
  /// anywhere that is not a stop, and for stops saved before it was recorded.
  ///
  /// Deliberately not part of [key]: the key must keep matching entries stored
  /// without it, so re-picking a stop backfills the id rather than duplicating
  /// the row.
  final String? stopId;

  final String? city;
  final String? countryCode;

  /// What serves this stop, so a list can show a train station as one.
  ///
  /// Empty for anywhere that is not a stop, and for stops saved before it was
  /// recorded; like [stopId], not part of [key].
  final List<TransitMode> modes;

  /// Its IANA time zone, which a time picked for it counts in. Null for places
  /// saved before it was recorded, and those that came without one: a time for
  /// them is by the phone's clock.
  final String? tz;

  String get key => buildKey(type: type, lat: lat, lon: lon);

  /// Whether a pick of this [type], [name] and position is this place again.
  ///
  /// The same [key], or for a shop, a school or the like the same name close
  /// by: the map's tiles and the geocoder give one building centres metres
  /// apart, so a tap on it and a search for it never share a key. A stop or
  /// an address needs the key: stops of one name side by side are different
  /// platforms with boards of their own.
  bool isPickOf({
    required String type,
    required String name,
    required double lat,
    required double lon,
  }) {
    if (key == buildKey(type: type, lat: lat, lon: lon)) return true;
    if (!_isPlace(this.type) || !_isPlace(type)) return false;
    return isSameNamedPlace(
      (name: this.name, lat: this.lat, lon: this.lon),
      (name: name, lat: lat, lon: lon),
    );
  }

  static bool _isPlace(String type) =>
      LocationType.fromWire(type.trim().toUpperCase()) == LocationType.place;

  SavedPlace copyWith({
    String? name,
    String? type,
    double? lat,
    double? lon,
    int? importance,
    String? stopId,
    String? city,
    String? countryCode,
    List<TransitMode>? modes,
    String? tz,
  }) {
    return SavedPlace(
      name: name ?? this.name,
      type: type ?? this.type,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      importance: importance ?? this.importance,
      stopId: stopId ?? this.stopId,
      city: city ?? this.city,
      countryCode: countryCode ?? this.countryCode,
      modes: modes ?? this.modes,
      tz: tz ?? this.tz,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'type': type,
      'lat': lat,
      'lon': lon,
      'importance': importance,
      'stopId': stopId,
      'city': city,
      'countryCode': countryCode,
      'modes': [for (final mode in modes) mode.wireName],
      'tz': ?tz,
    };
  }

  static SavedPlace? fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String?;
    final type = json['type'] as String?;
    final lat = (json['lat'] as num?)?.toDouble();
    final lon = (json['lon'] as num?)?.toDouble();
    final importance =
        (json['importance'] as num?)?.toInt() ?? SavedPlace.defaultImportance;
    final stopId = json['stopId'] as String?;
    final city = json['city'] as String?;
    final countryCode =
        (json['countryCode'] as String?) ?? (json['country'] as String?);
    final rawModes = json['modes'];
    // A mode this build does not know is dropped rather than failing the
    // place: the icon falls back, the recent stays.
    final modes = [
      if (rawModes is List)
        for (final raw in rawModes) ?TransitMode.fromWire(raw),
    ];
    if (name == null || name.trim().isEmpty) return null;
    if (type == null || type.trim().isEmpty) return null;
    if (lat == null || lon == null) return null;
    return SavedPlace(
      name: name,
      type: type,
      lat: lat,
      lon: lon,
      importance: importance,
      stopId: stopId,
      city: city,
      countryCode: countryCode,
      modes: modes,
      tz: asString(json['tz']),
    );
  }

  static String buildKey({
    required String type,
    required double lat,
    required double lon,
  }) {
    final normalizedType = type.trim().toLowerCase();
    return '$normalizedType|'
        '${coordKey(lat, lon, decimals: keyPrecision, separator: '|')}';
  }
}
