import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_600.dart';

import 'icon_catalogue.dart';
import 'place_icons.dart';
import 'transportia_icons.dart';

/// An icon the app saves by name: a favourite's, a quick-access section's.
///
/// Usually one glyph. A few the app composes itself, where Lucide has no
/// single glyph for the idea.
sealed class AppIcon {
  const AppIcon();
}

final class GlyphIcon extends AppIcon {
  const GlyphIcon(this.data);

  final IconData data;

  @override
  bool operator ==(Object other) => other is GlyphIcon && other.data == data;

  @override
  int get hashCode => data.hashCode;
}

/// A glyph with a smaller one at its lower right: a car with a key is a car
/// you borrow.
///
/// [badge] should be a heavier weight of its glyph: drawn at about half
/// size, a regular one would come out with half the stroke of [base].
final class BadgedIcon extends AppIcon {
  const BadgedIcon(this.base, this.badge);

  final IconData base;
  final IconData badge;

  @override
  bool operator ==(Object other) =>
      other is BadgedIcon && other.base == base && other.badge == badge;

  @override
  int get hashCode => Object.hash(base, badge);
}

/// Turns saved icon names into icons.
///
/// Every name saved from now on has a namespace: `lucide:train-front` for a
/// catalogue icon, `transportia:car-key` for one the app composes or draws.
/// Favourites saved before the catalogue used bare names of their own, and
/// one of them, `bus`, means a different glyph than Lucide's `bus`; the
/// namespace is what keeps those apart, so nothing stored needs rewriting.
abstract final class AppIcons {
  static const String _lucidePrefix = 'lucide:';
  static const String _ownPrefix = 'transportia:';

  /// The saved name of the Lucide icon called [name].
  static String lucide(String name) => '$_lucidePrefix$name';

  /// A shared car or moped.
  static const String carKeyName = '${_ownPrefix}car-key';
  static const AppIcon carKey = BadgedIcon(
    LucideIcons.car,
    LucideIcons600.keyRound,
  );

  /// What a name nothing knows resolves to.
  static const String fallbackName = '${_lucidePrefix}map-pin';
  static const AppIcon fallback = GlyphIcon(LucideIcons.mapPin);

  /// Lucide's tram is a suburban train to this app; see `kModeLooks`.
  static const String tramName = '${_ownPrefix}tram';

  static const Map<String, AppIcon> _own = {
    carKeyName: carKey,
    tramName: GlyphIcon(TransportiaIcons.tram),
  };

  /// The names favourites were saved with before the catalogue, and the name
  /// each stands for.
  static const Map<String, String> _legacyNames = {
    'mapPin': '${_lucidePrefix}map-pin',
    'home': '${_lucidePrefix}house',
    'briefcase': '${_lucidePrefix}briefcase',
    'school': '${_lucidePrefix}school',
    'shoppingBag': '${_lucidePrefix}shopping-bag',
    'coffee': '${_lucidePrefix}coffee',
    'utensils': '${_lucidePrefix}utensils',
    'dumbbell': '${_lucidePrefix}dumbbell',
    'heart': '${_lucidePrefix}heart',
    'star': '${_lucidePrefix}star',
    'music': '${_lucidePrefix}music',
    'plane': '${_lucidePrefix}plane',
    'train': '${_lucidePrefix}train-front',
    'subway': '${_lucidePrefix}train-front-tunnel',
    'tram': tramName,
    'ferry': '${_lucidePrefix}ship',
    'cableCar': '${_lucidePrefix}cable-car',
    // Not Lucide's `bus`, which is the side view a coach is drawn with.
    'bus': '${_lucidePrefix}bus-front',
    'coach': '${_lucidePrefix}bus',
    'stop': '${_lucidePrefix}signpost',
  };

  /// Catalogue names that were saved and now mean another icon, beside the
  /// ones Lucide renamed.
  static const Map<String, String> _replaced = {
    // Never offered by the picker: only subway stops were saved with it.
    '${_lucidePrefix}square-arrow-down': '${_lucidePrefix}train-front-tunnel',
    // Lucide dropped it.
    '${_lucidePrefix}rail-symbol': '${_lucidePrefix}train-front',
  };

  /// Glyphs a saved name can point to that the picker does not offer: what
  /// a mode is drawn as, and what older favourites were saved with.
  static const Map<String, IconData> _unlisted = {
    'map-pin': LucideIcons.mapPin,
    'house': LucideIcons.house,
    'briefcase': LucideIcons.briefcase,
    'school': LucideIcons.school,
    'shopping-bag': LucideIcons.shoppingBag,
    'coffee': LucideIcons.coffee,
    'utensils': LucideIcons.utensils,
    'dumbbell': LucideIcons.dumbbell,
    'heart': LucideIcons.heart,
    'star': LucideIcons.star,
    'music': LucideIcons.music,
    'plane': LucideIcons.plane,
    'train-front': LucideIcons.trainFront,
    'tram-front': LucideIcons.tramFront,
    'ship': LucideIcons.ship,
    'cable-car': LucideIcons.cableCar,
    'bus-front': LucideIcons.busFront,
    'bus': LucideIcons.bus,
    'network': LucideIcons.network,
    'circle': LucideIcons.circle,
    'signpost': kUnknownStopIcon,
  };

  /// What [spokenName] calls the catalogue icons whose own name is American or
  /// says little about the picture.
  static const Map<String, String> _spokenNames = {
    'can-soda': 'Drinks can',
    'candy': 'Sweet',
    'candy-off': 'Sweet off',
    'cookie': 'Biscuit',
    'cup-soda': 'Cup with a straw',
    'donut': 'Doughnut',
    'elevator': 'Lift',
    'faucet': 'Tap',
    'flower-2': 'Flower on a stem',
    'git-commit-horizontal': 'Stop on a horizontal line',
    'git-commit-vertical': 'Stop on a vertical line',
    'hand-truck': 'Sack truck',
    'navigation-2': 'Navigation arrow up',
    'navigation-2-off': 'Navigation arrow up off',
    'popsicle': 'Ice lolly',
    'store': 'Shop',
    'theater': 'Theatre',
    'truck': 'Lorry',
    'truck-electric': 'Electric lorry',
  };

  /// The name [name] is saved as from now on: an older favourite's bare
  /// name turns into its namespaced one, and one Lucide has since renamed
  /// into the new one; any other stays as it is.
  static String canonical(String name) {
    if (!name.contains(':')) return _legacyNames[name] ?? name;
    final replacement = _replaced[name];
    if (replacement != null) return replacement;
    if (!name.startsWith(_lucidePrefix)) return name;
    final renamed = renamedIcon(name.substring(_lucidePrefix.length));
    return renamed == null ? name : lucide(renamed);
  }

  /// [name] in words, for a screen reader: 'Train front' for
  /// `lucide:train-front`.
  static String spokenName(String name) {
    final own = canonical(name).split(':').last;
    final given = _spokenNames[own];
    if (given != null) return given;
    final words = own.replaceAll('-', ' ');
    if (words.isEmpty) return words;
    return '${words[0].toUpperCase()}${words.substring(1)}';
  }

  static AppIcon resolve(String name) => _lookUp(canonical(name)) ?? fallback;

  /// Whether [name] resolves to something other than the fallback.
  static bool isKnown(String name) => _lookUp(canonical(name)) != null;

  static AppIcon? _lookUp(String key) {
    if (key.startsWith(_lucidePrefix)) {
      final name = key.substring(_lucidePrefix.length);
      return _glyph(catalogueIcon(name)?.icon ?? _unlisted[name]);
    }
    return _own[key];
  }

  static AppIcon? _glyph(IconData? data) =>
      data == null ? null : GlyphIcon(data);
}
