import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Screens no test link opens, and how a test gets to them instead.
const Map<String, String> _kReachedOtherwise = {
  'SharedTripScreen': 'its own trip link opens it',
  'LocationSearchScreen': 'search?view=form with an end left out opens it',
  'SearchCardScreen': 'needs a trip being taken further: from its itinerary',
  'ViaStopsScreen': 'edits the search it is opened from: one tap from it',
  'MapPlacePickerScreen': 'answers the search it is opened from',
  'ImportPlacesScreen': 'needs a file picked on settings/geo-data',
  'RequestDetailScreen': 'one tap from settings/advanced/request-log',
  'IconPickerScreen': 'answers the dialog it is opened from',
};

void main() {
  test('every screen can be opened by a test link, or says why not', () {
    final screen = RegExp(r'class (\w+)[^{]*?\bwith Screen<');
    final screens = {
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in screen.allMatches(file.readAsStringSync()))
            match.group(1)!,
    };
    expect(screens, contains('AppearanceScreen'));

    final links = [
      for (final name in ['test_screens', 'test_link_runner'])
        File('lib/test_links/$name.dart').readAsStringSync(),
    ].join();
    final opened = {
      for (final name in screens)
        if (RegExp('\\b$name\\b').hasMatch(links)) name,
    };

    expect(
      screens.difference({...opened, ..._kReachedOtherwise.keys}),
      isEmpty,
      reason: 'Add these to kTestScreens in lib/test_links/test_screens.dart',
    );
    expect(
      _kReachedOtherwise.keys.toSet().difference(screens.difference(opened)),
      isEmpty,
      reason: 'These are gone or have a link now',
    );
  });
}
