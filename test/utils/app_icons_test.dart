import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:transportia/constants/mode_looks.dart';
import 'package:transportia/utils/app_icons.dart';
import 'package:transportia/utils/favorite_icons.dart';
import 'package:transportia/utils/icon_catalogue.dart';
import 'package:transportia/utils/place_icons.dart';
import 'package:transportia/utils/transportia_icons.dart';

void main() {
  test('a catalogue name is its glyph', () {
    expect(
      AppIcons.resolve('lucide:train-front'),
      const GlyphIcon(LucideIcons.trainFront),
    );
    expect(AppIcons.lucide('train-front'), 'lucide:train-front');
    expect(AppIcons.isKnown('lucide:train-front'), isTrue);
  });

  test('a name is read out in words', () {
    expect(AppIcons.spokenName('lucide:train-front'), 'Train front');
    expect(AppIcons.spokenName('lucide:house'), 'House');
    expect(AppIcons.spokenName(AppIcons.carKeyName), 'Car key');
    // As released builds wrote them.
    expect(AppIcons.spokenName('mapPin'), 'Map pin');
    expect(AppIcons.spokenName(''), '');
  });

  test('a name is read out in British English', () {
    expect(AppIcons.spokenName('lucide:truck'), 'Lorry');
    expect(AppIcons.spokenName('lucide:elevator'), 'Lift');
    expect(AppIcons.spokenName('lucide:theater'), 'Theatre');
  });

  test('every icon to pick is read out by a plain name of its own', () {
    final saved = {
      for (final icon in iconCatalogue) AppIcons.lucide(icon.name),
      ...favoriteIconSuggestions,
      for (final look in kModeLooks.values) look.iconName,
      AppIcons.carKeyName,
      AppIcons.tramName,
    };
    final spoken = <String, String>{};
    for (final name in saved) {
      final words = AppIcons.spokenName(name);
      expect(words, matches(RegExp(r'^[A-Z][A-Za-z ]+$')), reason: name);
      expect(
        words,
        isNot(contains(RegExp(r'lucide|\bgit\b', caseSensitive: false))),
      );
      expect(spoken[words], isNull, reason: '$name is also "$words"');
      spoken[words] = name;
    }
  });

  test('names favourites were saved with before still resolve', () {
    // Literal names, as released builds wrote them.
    expect(AppIcons.resolve('home'), const GlyphIcon(LucideIcons.house));
    expect(AppIcons.resolve('mapPin'), const GlyphIcon(LucideIcons.mapPin));
    expect(
      AppIcons.resolve('briefcase'),
      const GlyphIcon(LucideIcons.briefcase),
    );
    expect(
      AppIcons.resolve('subway'),
      const GlyphIcon(LucideIcons.trainFrontTunnel),
    );
    expect(AppIcons.resolve('stop'), const GlyphIcon(kUnknownStopIcon));
  });

  test('an old "bus" keeps its meaning, apart from Lucide\'s "bus"', () {
    expect(AppIcons.resolve('bus'), const GlyphIcon(LucideIcons.busFront));
    expect(AppIcons.resolve('coach'), const GlyphIcon(LucideIcons.bus));
    expect(AppIcons.resolve('lucide:bus'), const GlyphIcon(LucideIcons.bus));
  });

  test('old names turn into the namespaced ones on the next save', () {
    expect(AppIcons.canonical('home'), 'lucide:house');
    expect(AppIcons.canonical('bus'), 'lucide:bus-front');
    expect(AppIcons.canonical('lucide:bus'), 'lucide:bus');
    expect(AppIcons.canonical(AppIcons.carKeyName), AppIcons.carKeyName);
  });

  test('the car and key is composed, in a namespace of its own', () {
    expect(AppIcons.resolve(AppIcons.carKeyName), AppIcons.carKey);
    expect(AppIcons.carKeyName, startsWith('transportia:'));
    expect(AppIcons.carKey, isA<BadgedIcon>());
  });

  test('a tram is drawn as a tram under its old name and its new one', () {
    const tram = GlyphIcon(TransportiaIcons.tram);
    expect(AppIcons.resolve('tram'), tram);
    expect(AppIcons.canonical('tram'), 'transportia:tram');
    expect(AppIcons.resolve('transportia:tram'), tram);
    // Picked by hand, Lucide's own stays what was picked.
    expect(
      AppIcons.resolve('lucide:tram-front'),
      const GlyphIcon(LucideIcons.tramFront),
    );
  });

  test('a saved name Lucide renamed or dropped still has its icon', () {
    expect(AppIcons.canonical('lucide:smile'), 'lucide:face-slightly-smiling');
    expect(
      AppIcons.resolve('lucide:smile'),
      const GlyphIcon(LucideIcons.faceSlightlySmiling),
    );
    expect(AppIcons.isKnown('lucide:square-parking'), isTrue);
    expect(
      AppIcons.resolve('lucide:rail-symbol'),
      const GlyphIcon(LucideIcons.trainFront),
    );
    expect(
      AppIcons.resolve('lucide:square-arrow-down'),
      const GlyphIcon(LucideIcons.trainFrontTunnel),
    );
  });

  test('an unknown or empty name falls back to the map pin', () {
    expect(AppIcons.resolve('no-such-icon'), AppIcons.fallback);
    expect(AppIcons.resolve('lucide:no-such-icon'), AppIcons.fallback);
    expect(AppIcons.resolve('transportia:nothing'), AppIcons.fallback);
    expect(AppIcons.resolve(''), AppIcons.fallback);
    expect(AppIcons.isKnown('no-such-icon'), isFalse);
    expect(AppIcons.resolve(AppIcons.fallbackName), AppIcons.fallback);
  });
}
