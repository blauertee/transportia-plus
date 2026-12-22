import '../../services/favorites_service.dart';
import '../app_icons.dart';

/// Where Transportia+'s own fields live in a file: a namespace in XML, a
/// prefix on GeoJSON property names. Other apps leave both alone.
const String kPinNamespace = 'https://github.com/blauertee/transportia-plus';

/// The prefix for those fields, in XML and GeoJSON alike.
const String kPinPrefix = 'transportia';

/// One point in a map file: what every app reads, a name and a position,
/// and the fields only Transportia+ reads.
class Pin {
  const Pin({
    required this.name,
    required this.lat,
    required this.lon,
    this.fields = const {},
  });

  /// A saved place as a pin, named as the rider sees it.
  factory Pin.of(FavoritePlace place) => Pin(
    name: place.displayName,
    lat: place.lat,
    lon: place.lon,
    fields: {
      if (place.hasAlias) PinField.name: place.name,
      if (place.label case final label?) PinField.label: label,
      PinField.type: place.type,
      if (place.stopId case final stopId?) PinField.stopId: stopId,
      PinField.icon: place.iconName,
      PinField.addedAt: place.addedAt.toUtc().toIso8601String(),
    },
  );

  /// Null when the file gave the pin none.
  final String? name;
  final double lat;
  final double lon;

  /// Transportia+'s own fields, by [PinField] name.
  final Map<String, String> fields;

  /// Whether [lat] and [lon] are a place on Earth: files carry typos, and
  /// some apps write 0,0 for "unknown".
  static bool isOnEarth(double lat, double lon) =>
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      !(lat == 0 && lon == 0);

  /// The place this pin would be saved as, under [id].
  ///
  /// The name is what the file called it; a pin from Transportia+ also
  /// brings back the searched name behind an alias, its icon and its stop.
  FavoritePlace toPlace({required String id, required DateTime now}) {
    final shown = name?.trim();
    final searched = fields[PinField.name]?.trim();
    final label = fields[PinField.label]?.trim();
    final icon = fields[PinField.icon];
    return FavoritePlace(
      id: id,
      name: _firstFilled([searched, shown]) ?? _kUnnamed,
      label: _firstFilled([label]),
      lat: lat,
      lon: lon,
      type: _firstFilled([fields[PinField.type]]) ?? 'PLACE',
      stopId: _firstFilled([fields[PinField.stopId]]),
      iconName: icon != null && AppIcons.isKnown(icon)
          ? icon
          : FavoritePlace.defaultIconName,
      addedAt: DateTime.tryParse(fields[PinField.addedAt] ?? '') ?? now,
    );
  }

  static String? _firstFilled(List<String?> values) {
    for (final value in values) {
      if (value != null && value.trim().isNotEmpty) return value.trim();
    }
    return null;
  }
}

/// The name a pin is saved under when its file gave it none.
const String _kUnnamed = 'Unnamed pin';

/// The names of the fields a [Pin] carries for Transportia+.
abstract final class PinField {
  /// The searched name, when the pin is named by an alias.
  static const String name = 'name';
  static const String label = 'label';
  static const String type = 'type';
  static const String stopId = 'stopId';
  static const String icon = 'icon';
  static const String addedAt = 'addedAt';

  static const List<String> all = [name, label, type, stopId, icon, addedAt];
}
