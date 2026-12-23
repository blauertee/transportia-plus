import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:transportia/constants/mode_looks.dart';
import 'package:transportia/models/transit_mode_group.dart';
import 'package:transportia/models/transitous/enums.dart';
import 'package:transportia/utils/app_icons.dart';
import 'package:transportia/utils/leg_helper.dart';

const _debugModes = {
  TransitMode.debugBusRoute,
  TransitMode.debugRailwayRoute,
  TransitMode.debugFerryRoute,
};

void main() {
  test('every mode a rider can meet has a look', () {
    expect(
      kModeLooks.keys.toSet(),
      TransitMode.values.toSet().difference(_debugModes),
    );
    expect(lookOf(TransitMode.debugBusRoute), lookOf(TransitMode.other));
  });

  test('an icon is saved under a name that brings it back', () {
    for (final MapEntry(key: mode, value: look) in kModeLooks.entries) {
      expect(AppIcons.isKnown(look.iconName), isTrue, reason: '$mode');
      expect(
        AppIcons.resolve(look.iconName),
        GlyphIcon(look.icon),
        reason: '$mode',
      );
    }
  });

  test('an upstream alias looks like the mode it stands for', () {
    for (final mode in kModeLooks.keys) {
      expect(
        lookOf(mode),
        lookOf(TransitModeGroup.canonical(mode)),
        reason: '$mode',
      );
    }
  });

  test('the kinds of train can be told apart', () {
    final kinds = {
      for (final mode in [
        TransitMode.longDistance,
        TransitMode.regionalRail,
        TransitMode.suburban,
        TransitMode.subway,
        TransitMode.tram,
      ])
        lookOf(mode).icon,
    };
    expect(kinds, hasLength(5));
    for (final mode in [TransitMode.highspeedRail, TransitMode.nightRail]) {
      expect(lookOf(mode).icon, lookOf(TransitMode.longDistance).icon);
    }
  });

  test('a leg is looked up as the server spells it', () {
    expect(getLegIcon('HIGHSPEED_RAIL'), LucideIcons.trainHighSpeed);
    expect(getTransitModeName('REGIONAL_FAST_RAIL'), 'Regional rail');
    expect(getLegIcon('HOVERCRAFT'), LucideIcons.circleQuestionMark);
    expect(getTransitModeName('HOVERCRAFT'), 'HOVERCRAFT');
    expect(getLegIcon(''), LucideIcons.circleQuestionMark);
  });

  test('modes get their icon nowhere else', () {
    // The ones that only ever mean a mode. A second mapping is how the
    // search card and the journeys came to disagree.
    final modeIcon = RegExp(
      r'LucideIcons\.(trainFront|trainFrontTunnel|trainHighSpeed|tramFront|'
      r'bus|busFront|ship|cableCar)\b',
    );
    const allowed = {
      'lib/constants/mode_looks.dart',
      // Saved names, which must resolve whatever the modes look like.
      'lib/utils/app_icons.dart',
      'lib/utils/icon_catalogue.g.dart',
    };
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !allowed.contains(file.path) &&
            modeIcon.hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(offenders, isEmpty);
  });
}
