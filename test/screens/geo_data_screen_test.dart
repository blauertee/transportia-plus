import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oktoast/oktoast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/screens/geo_data_screen.dart';
import 'package:transportia/screens/import_places_screen.dart';
import 'package:transportia/services/favorites_service.dart';
import 'package:transportia/services/file_exchange.dart';
import 'package:transportia/utils/file_too_large.dart';
import 'package:transportia/utils/place_files/place_files.dart';

import '../support/fake_file_exchange.dart';

FavoritePlace _place(String id, String name, double lat, double lon) =>
    FavoritePlace(
      id: id,
      name: name,
      lat: lat,
      lon: lon,
      addedAt: DateTime.utc(2026, 1, 1),
    );

final _hauptbahnhof = _place('hbf', 'Berlin Hauptbahnhof', 52.525, 13.369);

/// A file from another app: Hauptbahnhof again, and two places not saved.
final _sights = PickedFile(
  name: 'Berlin sights.kml',
  bytes: utf8.encode('''
<kml xmlns="http://www.opengis.net/kml/2.2"><Document>
<Placemark><name>Hauptbahnhof</name><Point><coordinates>13.36902,52.52503</coordinates></Point></Placemark>
<Placemark><name>Fernsehturm</name><Point><coordinates>13.4094,52.5208</coordinates></Point></Placemark>
<Placemark><name>Alexanderplatz</name><Point><coordinates>13.4132,52.5219</coordinates></Point></Placemark>
</Document></kml>'''),
);

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: OKToast(child: CupertinoApp(home: screen)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

/// Lets a toast run out, so no timer outlives the test.
Future<void> _outlastToast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(days: 2));
}

void main() {
  late FakeFileExchange files;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    FavoritesService.favoritesListenable.value = const [];
    files = FakeFileExchange();
  });

  group('export', () {
    testWidgets('hands every saved place to the share sheet in the format '
        'picked', (tester) async {
      await FavoritesService.saveFavorite(_hauptbahnhof);
      await FavoritesService.saveFavorite(
        _place('alex', 'Alexanderplatz', 52.5219, 13.4132),
      );
      await _pump(tester, GeoDataScreen(files: files));

      expect(find.text('2 places saved'), findsOne);
      await _tap(tester, 'Export places');
      expect(find.text('Export as'), findsOne);
      await _tap(tester, 'GPX');

      final file = files.shared.single;
      expect(file.fileName, startsWith('transportia-places-'));
      expect(file.fileName, endsWith('.gpx'));
      expect(file.mimeType, 'application/gpx+xml');
      final back = decodePlaces(file.bytes, now: DateTime.utc(2026));
      expect(back.map((place) => place.name), [
        'Alexanderplatz',
        'Berlin Hauptbahnhof',
      ]);
    });

    testWidgets('backing out of the format sheet shares nothing', (
      tester,
    ) async {
      await FavoritesService.saveFavorite(_hauptbahnhof);
      await _pump(tester, GeoDataScreen(files: files));

      expect(
        find.text('Your saved place, then share or save the file'),
        findsOne,
      );
      await _tap(tester, 'Export places');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(files.shared, isEmpty);
    });

    testWidgets('is not offered with nothing saved', (tester) async {
      await _pump(tester, GeoDataScreen(files: files));

      expect(find.text('No saved places yet'), findsOne);
      await tester.tap(find.text('Export places'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text('Export as'), findsNothing);
      expect(files.shared, isEmpty);
    });
  });

  group('import', () {
    testWidgets('offers the pins not saved yet, and adds the ones kept', (
      tester,
    ) async {
      await FavoritesService.saveFavorite(_hauptbahnhof);
      files.next = _sights;
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');

      expect(find.byType(ImportPlacesScreen), findsOne);
      expect(find.text('Berlin sights.kml'), findsOne);
      expect(find.text('3 pins · 1 already saved'), findsOne);
      expect(find.text('Already saved'), findsOne);
      expect(find.text('Add 2 places'), findsOne);

      // Already saved: shown, never offered.
      await tester.tap(find.text('Hauptbahnhof'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Add 2 places'), findsOne);

      await _tap(tester, 'Fernsehturm');
      expect(find.text('Add 1 place'), findsOne);
      await _tap(tester, 'Add 1 place');

      expect(find.byType(ImportPlacesScreen), findsNothing);
      expect(find.text('Added 1 place'), findsOne);
      final saved = await FavoritesService.getFavorites();
      expect(saved.map((place) => place.name), [
        'Alexanderplatz',
        'Berlin Hauptbahnhof',
      ]);
      expect(find.text('2 places saved'), findsOne);
      await _outlastToast(tester);
    });

    testWidgets('with nothing ticked adds nothing', (tester) async {
      files.next = _sights;
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');
      for (final name in ['Hauptbahnhof', 'Fernsehturm', 'Alexanderplatz']) {
        await _tap(tester, name);
      }
      expect(find.text('Pick places to add'), findsOne);
      await _tap(tester, 'Pick places to add');

      expect(find.byType(ImportPlacesScreen), findsOne);
      expect(await FavoritesService.getFavorites(), isEmpty);
    });

    testWidgets('going back adds nothing', (tester) async {
      files.next = _sights;
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');
      await _tap(tester, 'Back');

      expect(find.byType(ImportPlacesScreen), findsNothing);
      expect(await FavoritesService.getFavorites(), isEmpty);
    });

    final refusals = {
      'a file of something else': (
        PickedFile(name: 'notes.txt', bytes: utf8.encode('Alexanderplatz')),
        'Not a KMZ, KML, GPX or GeoJSON file',
      ),
      'a map file without pins': (
        PickedFile(name: 'empty.kml', bytes: utf8.encode('<kml/>')),
        'There are no pins in that file',
      ),
    };
    for (final MapEntry(key: name, value: (file, message))
        in refusals.entries) {
      testWidgets('says so for $name', (tester) async {
        files.next = file;
        await _pump(tester, GeoDataScreen(files: files));

        await _tap(tester, 'Import places');

        expect(find.text(message), findsOne);
        expect(find.byType(ImportPlacesScreen), findsNothing);
        await _outlastToast(tester);
      });
    }

    testWidgets('says so when every pin is saved already', (tester) async {
      await FavoritesService.saveFavorite(_hauptbahnhof);
      files.next = PickedFile(
        name: 'hbf.gpx',
        bytes: utf8.encode(
          '<gpx><wpt lat="52.525" lon="13.369"><name>Hbf</name></wpt></gpx>',
        ),
      );
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');

      expect(find.text('Every pin in that file is already saved'), findsOne);
      expect(find.byType(ImportPlacesScreen), findsNothing);
      await _outlastToast(tester);
    });

    testWidgets('says so for a file too large to be one', (tester) async {
      files.error = const FileTooLarge();
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');

      expect(find.text('That file is too large'), findsOne);
      await _outlastToast(tester);
    });

    testWidgets('says so for a KMZ that unpacks too large', (tester) async {
      files.next = PickedFile(
        name: 'huge.kmz',
        bytes: ZipEncoder().encodeBytes(
          Archive()..add(
            ArchiveFile.bytes(
              'doc.kml',
              Uint8List(FileTooLarge.limitBytes + 1),
            ),
          ),
        ),
      );
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');

      expect(find.text('That file is too large'), findsOne);
      expect(find.byType(ImportPlacesScreen), findsNothing);
      await _outlastToast(tester);
    });

    testWidgets('backing out of the picker does nothing', (tester) async {
      await _pump(tester, GeoDataScreen(files: files));

      await _tap(tester, 'Import places');

      expect(files.picks, 1);
      expect(find.byType(ImportPlacesScreen), findsNothing);
    });
  });
}
