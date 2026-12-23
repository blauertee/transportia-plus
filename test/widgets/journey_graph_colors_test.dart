import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/theme/app_colors.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/sheet_option.dart';

import '../support/app_shell.dart';
import '../support/journey_fixtures.dart';

/// One ride of half an hour, coloured as its feed says.
Itinerary _ride({String? color, String? textColor}) {
  final json = journeyJson(
    departure: DateTime.utc(2030, 5, 1, 9),
    rides: const [
      FixtureRide(
        hauptbahnhof,
        ostkreuz,
        tripId: 'ice 1',
        length: Duration(minutes: 30),
      ),
    ],
  );
  final leg = (json['legs'] as List).single as Map<String, dynamic>;
  leg['routeColor'] = color;
  leg['routeTextColor'] = textColor;
  return Itinerary.fromJson(json);
}

/// Pumps the Mesh of [journey] with its ride's line badge underneath.
Future<void> _pump(
  WidgetTester tester,
  Itinerary journey,
  AppThemeMode theme,
) async {
  await pumpInAppShell(
    tester,
    Column(
      children: [
        Expanded(
          child: JourneyGraphView(
            graph: JourneyGraph.build([journey]),
            selected: 0,
            onSelect: (_) {},
            now: DateTime.utc(2030, 5),
          ),
        ),
        SheetLineBadge(journey.legs.single),
      ],
    ),
  );
  await ThemeProvider.instance!.setAppThemeMode(theme);
  await tester.pumpAndSettle();
}

/// The colours of the text on the widgets of type [type].
Set<Color> _textColors(WidgetTester tester, String type) => {
  for (final text in tester.widgetList<Text>(
    find.descendant(
      of: find.byWidgetPredicate((w) => w.runtimeType.toString() == type),
      matching: find.byType(Text),
    ),
  ))
    text.style!.color!,
};

void main() {
  for (final theme in [AppThemeMode.light, AppThemeMode.dark]) {
    testWidgets('a ride with no colour of its own has the text that reads on '
        'the accent, ${theme.name}', (tester) async {
      await _pump(tester, _ride(), theme);

      expect(_textColors(tester, '_RideBar'), {AppColors.onFill});
      expect(
        AppColors.onFill,
        theme == AppThemeMode.dark
            ? ThemeProvider.darkBackground
            : AppColors.solidWhite,
      );
      // The ride's time is drawn too, not its name alone.
      expect(
        find.descendant(
          of: find.byType(JourneyGraphView),
          matching: find.text('30m'),
        ),
        findsWidgets,
      );
    });

    for (final (what, color, textColor, expected) in [
      ('the feed\'s text colour', 'FFD500', '1A2B3C', const Color(0xFF1A2B3C)),
      ('white on a mid orange', 'FF6A00', 'FFFFFF', AppColors.solidWhite),
      ('white where the feed gave none', 'E3000F', null, AppColors.solidWhite),
      ('black for white on yellow', 'FFE600', 'FFFFFF', AppColors.solidBlack),
    ]) {
      testWidgets('a ride in its line\'s colour matches its badge: $what, '
          '${theme.name}', (tester) async {
        await _pump(tester, _ride(color: color, textColor: textColor), theme);

        expect(_textColors(tester, '_RideBar'), {expected});
        expect(_textColors(tester, 'SheetLineBadge'), {expected});
      });
    }
  }
}
