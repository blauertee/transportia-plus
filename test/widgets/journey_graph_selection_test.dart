import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/models/itinerary_response.dart';
import 'package:transportia/theme/app_colors.dart';
import 'package:transportia/utils/journey_graph.dart';
import 'package:transportia/utils/result_marks.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/widgets/journey/journey_column_header.dart';
import 'package:transportia/widgets/journey/journey_graph_view.dart';
import 'package:transportia/widgets/plan_letter_tag.dart';

import '../support/app_shell.dart';
import '../support/journey_fixtures.dart';
import '../support/phone_zone.dart';

final _nine = DateTime.utc(2030, 5, 1, 9);

/// Direct, an hour long.
final _direct = journey(
  departure: _nine,
  rides: const [
    FixtureRide(
      hauptbahnhof,
      potsdam,
      tripId: 're1',
      length: Duration(minutes: 60),
    ),
  ],
);

/// Leaves later, with a change, and takes less time.
final _changing = journey(
  departure: _nine.add(const Duration(minutes: 20)),
  rides: const [
    FixtureRide(hauptbahnhof, zoo, tripId: 's5'),
    FixtureRide(zoo, potsdam, tripId: 's7'),
  ],
);

Future<void> _pump(
  WidgetTester tester,
  List<Itinerary> itineraries, {
  int selected = 0,
  Map<int, String> planLetters = const {},
  ResultMarks marks = ResultMarks.none,
}) async {
  // The shell keeps the page it was first given.
  await tester.pumpWidget(const SizedBox.shrink());
  await pumpInAppShell(
    tester,
    JourneyGraphView(
      graph: JourneyGraph.build(itineraries),
      selected: selected,
      onSelect: (_) {},
      planLetters: planLetters,
      marks: marks,
      now: DateTime.utc(2030, 5),
    ),
  );
}

Finder _header(int column) => find.byType(JourneyColumnHeader).at(column);

Finder _in(Finder of, Finder what) => find.descendant(of: of, matching: what);

Color? _colorOf(WidgetTester tester, Finder text) =>
    tester.widget<Text>(text).style!.color;

/// The bar of the ride called [name].
Finder _bar(String name) => find.byWidgetPredicate(
  (widget) =>
      widget.runtimeType.toString() == '_RideBar' &&
      ((widget as dynamic).ride as GraphRide).leg.displayName == name,
);

void main() {
  usePhoneZoneHere('Europe/Berlin');

  group('a column header', () {
    testWidgets('says how long the journey takes and how many changes', (
      tester,
    ) async {
      await _pump(tester, [_direct, _changing]);

      expect(_in(_header(0), find.text('1h 0m')), findsOneWidget);
      expect(_in(_header(0), find.text('0')), findsOneWidget);
      expect(_in(_header(1), find.text('46m')), findsOneWidget);
      expect(_in(_header(1), find.text('1')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'\b1 change$')), findsOneWidget);
    });

    testWidgets('marks what the journey is best at, with the arrival', (
      tester,
    ) async {
      final itineraries = [_direct, _changing];
      await _pump(
        tester,
        itineraries,
        marks: ResultMarks.of(itineraries, now: DateTime.utc(2030, 5)),
      );
      final accent = AppColors.accentOf(tester.element(_header(0)));

      // The direct one gets in first and has the fewest changes.
      expect(_in(_header(0), find.byIcon(LucideIcons.flag)), findsOneWidget);
      expect(_in(_header(0), find.byIcon(LucideIcons.timer)), findsNothing);
      expect(_colorOf(tester, _in(_header(0), find.text('0'))), accent);
      expect(
        _colorOf(tester, _in(_header(0), find.text('1h 0m'))),
        AppColors.black,
      );
      expect(
        _colorOf(tester, find.text(formatTime(_direct.endTime, tz: null))),
        accent,
      );

      // The other takes less time.
      expect(_in(_header(1), find.byIcon(LucideIcons.timer)), findsOneWidget);
      expect(_in(_header(1), find.byIcon(LucideIcons.flag)), findsNothing);
      expect(_colorOf(tester, _in(_header(1), find.text('46m'))), accent);
      expect(
        _colorOf(tester, find.text(formatTime(_changing.endTime, tz: null))),
        AppColors.black,
      );
    });

    testWidgets('marks nothing among the plans of a trip', (tester) async {
      await _pump(tester, [_direct, _changing], planLetters: {0: 'A', 1: 'B'});

      expect(find.byIcon(LucideIcons.timer), findsNothing);
      expect(find.byIcon(LucideIcons.flag), findsNothing);
      expect(_in(_header(0), find.byType(PlanLetterTag)), findsOneWidget);
    });

    testWidgets('gets a row for the plan without moving anything', (
      tester,
    ) async {
      /// Where everything is written and drawn, and the header's end.
      Map<String, Rect> places() => {
        for (final name in ['RE1', 'S5', 'S7'])
          name: tester.getRect(_bar(name)),
        for (final text in [
          '1h 0m',
          '46m',
          formatTime(_direct.startTime, tz: null),
          formatTime(_changing.startTime, tz: null),
        ])
          text: tester.getRect(find.text(text).first),
      };
      await _pump(tester, [_direct, _changing]);
      final before = places();
      final height = tester.getSize(_header(0)).height;

      await _pump(tester, [_direct, _changing], planLetters: {1: ''});

      expect(places(), before);
      expect(
        tester.getSize(_header(0)).height,
        height + JourneyColumnHeader.planRowHeight,
      );
      expect(
        _in(_header(1), find.byIcon(LucideIcons.bookmarkCheck)),
        findsOneWidget,
      );
      // It covers only the room over the first departure.
      final departure = find.text(formatTime(_direct.startTime, tz: null));
      expect(
        tester.getRect(_header(0)).bottom,
        lessThan(tester.getRect(departure).top),
      );
    });
  });

  testWidgets('what is written off the selected journey is not greyed', (
    tester,
  ) async {
    await _pump(tester, [_direct, _changing]);

    for (final text in [
      _in(_header(1), find.text('46m')),
      _in(_header(1), find.text('1')),
      find.text(formatTime(_changing.startTime, tz: null)),
      find.text(formatTime(_changing.endTime, tz: null)),
      find.text(stationLabel(zoo.name)),
      _in(_bar('S5'), find.text('S5')),
    ]) {
      expect(_colorOf(tester, text.first), AppColors.black, reason: '$text');
      expect(
        find.ancestor(of: text.first, matching: find.byType(Opacity)),
        findsNothing,
      );
    }
  });

  testWidgets('the selected journey lies over one that crosses it', (
    tester,
  ) async {
    // The first of these stays on the train from Rotterdam on which the
    // others change at Leiden, and the bars of both ways lie on each other.
    final itineraries = ItineraryResponse.fromJson(
      jsonDecode(
            File(
              'test/fixtures/transitous/plan_split_ride.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>,
    ).itineraries;
    final crossed = itineraries[1];
    final time = find.text(formatTime(crossed.endTime, tz: null));

    for (final selected in [0, 1]) {
      await _pump(tester, itineraries, selected: selected);
      final onSelected = [
        for (final bar in tester.widgetList(
          find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == '_RideBar',
          ),
        ))
          ((bar as dynamic).ride as GraphRide).itineraries.contains(selected),
      ];
      // In the order they are drawn: the others, then its own.
      expect(onSelected, contains(false));
      expect(onSelected.skipWhile((isOn) => !isOn), everyElement(isTrue));
      // Its time is not written over the selected one's, a minute later.
      expect(time, selected == 0 ? findsNothing : findsOneWidget);
    }
  });

  group('a train two journeys board at different stops', () {
    /// RE1 from Hauptbahnhof at nine, and the same train from [boards]
    /// minutes later.
    List<Itinerary> shared(int boards) {
      Itinerary on(FixturePlace from, int after) => journey(
        departure: _nine.add(Duration(minutes: after)),
        rides: [
          FixtureRide(
            from,
            potsdam,
            tripId: 're1',
            length: Duration(minutes: 60 - after),
          ),
        ],
      );
      return [on(hauptbahnhof, 0), on(zoo, boards)];
    }

    testWidgets('is named where the selected one is on it', (tester) async {
      await _pump(tester, shared(20), selected: 1);

      final bar = tester.getRect(_bar('RE1'));
      final name = _in(_bar('RE1'), find.text('RE1'));
      expect(name, findsOneWidget);
      // A third of the way down, where it boards.
      expect(
        tester.getRect(name).top,
        greaterThanOrEqualTo(bar.top + bar.height / 3 - 1),
      );
      expect(_colorOf(tester, name), isNot(AppColors.black));
    });

    testWidgets('is named from the top for the one on it all the way', (
      tester,
    ) async {
      await _pump(tester, shared(20));

      final name = _in(_bar('RE1'), find.text('RE1'));
      expect(name, findsOneWidget);
      expect(
        tester.getRect(name).top,
        closeTo(tester.getRect(_bar('RE1')).top, 5),
      );
    });

    testWidgets('has room for its name on however short a part', (
      tester,
    ) async {
      await _pump(tester, shared(59), selected: 1);

      final bar = tester.getRect(_bar('RE1'));
      final name = _in(_bar('RE1'), find.text('RE1'));
      expect(name, findsOneWidget);
      expect(_colorOf(tester, name), isNot(AppColors.black));
      expect(tester.getRect(name).top, greaterThan(bar.center.dy));
      expect(tester.getRect(name).bottom, lessThanOrEqualTo(bar.bottom));
      expect(find.bySemanticsLabel(RegExp('RE1')), findsOneWidget);
    });
  });
}
