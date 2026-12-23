import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/map_poi.dart';
import 'package:transportia/models/place_details.dart';
import 'package:transportia/models/tapped_place.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/widgets/map/place_selection_modal.dart';

const _mcdonalds = MapPoi(
  ref: OsmRef('N', 578429141),
  name: "McDonald's",
  position: LatLng(52.5183074, 13.4158213),
  kind: 'fast_food',
  level: '2',
);

PlaceDetails _details() => PlaceDetails.fromNominatim(
  (jsonDecode(
            File(
              'test/fixtures/nominatim/lookup_mcdonalds.json',
            ).readAsStringSync(),
          )
          as List)
      .single,
);

Future<void> _pump(WidgetTester tester, PlaceSelectionModal modal) async {
  tester.view.physicalSize = const Size(400, 860);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(size: Size(400, 860)),
          child: modal,
        ),
      ),
    ),
  );
  // The card scales in; shimmer while loading never settles.
  await tester.pump(const Duration(milliseconds: 500));
}

PlaceSelectionModal _modal({
  PlaceDetails? details,
  bool isLoading = false,
  VoidCallback? onSelectFrom,
  VoidCallback? onSelectTo,
  VoidCallback? onDismissRequested,
}) => PlaceSelectionModal(
  place: TappedPlace.poi(_mcdonalds),
  details: details,
  isLoading: isLoading,
  isClosing: false,
  onSelectFrom: onSelectFrom ?? () {},
  onSelectTo: onSelectTo ?? () {},
  onDismissRequested: onDismissRequested ?? () {},
  onClosed: () {},
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('names the place and its kind, and says what OSM knows', (
    tester,
  ) async {
    await _pump(tester, _modal(details: _details()));

    expect(find.text("McDonald's"), findsOne);
    expect(find.text('Fast food'), findsOne);
    expect(find.text('Grunerstraße 20, 10179 Berlin'), findsOne);
    expect(find.text('Floor 2'), findsOne);
    expect(find.text('Details © OpenStreetMap contributors'), findsOne);
  });

  testWidgets('while loading, neither facts nor credit', (tester) async {
    await _pump(tester, _modal(isLoading: true));

    expect(find.text("McDonald's"), findsOne);
    expect(find.text('Floor 2'), findsNothing);
    expect(find.textContaining('OpenStreetMap'), findsNothing);
  });

  testWidgets('with nothing known, just the place and the choice', (
    tester,
  ) async {
    await _pump(tester, _modal());

    expect(find.text("McDonald's"), findsOne);
    expect(find.textContaining('OpenStreetMap'), findsNothing);
    expect(find.text('Origin'), findsOne);
    expect(find.text('Destination'), findsOne);
  });

  testWidgets('origin, destination and dismiss do what they say', (
    tester,
  ) async {
    var from = 0;
    var to = 0;
    var dismissed = 0;
    await _pump(
      tester,
      _modal(
        onSelectFrom: () => from++,
        onSelectTo: () => to++,
        onDismissRequested: () => dismissed++,
      ),
    );

    await tester.tap(find.text('Origin'));
    await tester.tap(find.text('Destination'));
    await tester.tap(find.text('Dismiss'));
    expect((from, to, dismissed), (1, 1, 1));
  });
}
