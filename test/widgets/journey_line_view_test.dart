import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:transportia/models/itinerary.dart';
import 'package:transportia/providers/theme_provider.dart';
import 'package:transportia/theme/journey_metrics.dart';
import 'package:transportia/theme/readable_text_scaler.dart';
import 'package:transportia/theme/ui_icons.dart';
import 'package:transportia/utils/journey_colors.dart';
import 'package:transportia/utils/journey_line.dart';
import 'package:transportia/utils/line_branches.dart';
import 'package:transportia/utils/time_utils.dart';
import 'package:transportia/utils/trip_ways.dart';
import 'package:transportia/utils/way_on.dart';
import 'package:transportia/widgets/journey/line/back_icon.dart';
import 'package:transportia/widgets/journey/line/branch_row.dart';
import 'package:transportia/widgets/journey/line/journey_line_view.dart';
import 'package:transportia/widgets/journey/line/line_layout.dart';
import 'package:transportia/widgets/journey/line/line_strokes.dart'
    show kNowDotRadius;
import 'package:transportia/widgets/journey/line/line_taps.dart';
import 'package:transportia/widgets/journey/line/plan_sign.dart';
import 'package:transportia/widgets/journey/line/platform_plate.dart';
import 'package:transportia/widgets/journey/line/step_ring.dart';
import 'package:transportia/widgets/journey/line/stop_row.dart' show StopDot;

import '../support/evening_plans_fixture.dart' show leipzig;
import '../support/journey_fixtures.dart';
import '../support/line_fixtures.dart';
import '../support/phone_zone.dart';
import '../support/trip_plans_fixture.dart';
import '../support/trip_ways_fixture.dart' hide at;
import '../support/trip_ways_fixture.dart' as clock show at;

/// The guard on the line: drawing the itinerary as one was not allowed to drop
/// anything its legs used to print.
final DateTime _t0 = DateTime(2026, 6, 1, 14, 30);

String _at(int minutes) =>
    _t0.add(Duration(minutes: minutes)).toUtc().toIso8601String();

String _clock(int minutes) =>
    formatTime(_t0.add(Duration(minutes: minutes)), tz: null);

final _backup = RegExp('^Backup from here');

Map<String, dynamic> _place(String name, {String? track}) => {
  'name': name,
  'lat': 52.5,
  'lon': 13.4,
  'stopId': 'stop-$name',
  'track': ?track,
};

/// An ICE two minutes late, waiting at Ostkreuz, with everything a feed can
/// say about it.
Map<String, dynamic> _ice({
  String mode = 'HIGHSPEED_RAIL',
  String? track = '7',
  String headsign = 'Flughafen BER',
  bool isLive = true,
}) => {
  'mode': mode,
  'startTime': _at(10),
  'endTime': _at(60),
  'scheduledStartTime': _at(isLive ? 8 : 10),
  'scheduledEndTime': _at(isLive ? 58 : 60),
  'duration': 3000,
  'headsign': headsign,
  'displayName': 'ICE 599',
  'routeLongName': 'Intercity-Express 599',
  'agencyName': 'Deutsche Bahn',
  'realTime': isLive,
  'distance': 41000.0,
  'tripId': 'trip-ice',
  'alerts': [
    {'headerText': 'Lift out of order', 'descriptionText': 'Use the stairs.'},
  ],
  'from': _place('Berlin Hauptbahnhof', track: track),
  'to': _place('Flughafen BER', track: '3'),
  'intermediateStops': [
    {
      ..._place('Ostkreuz', track: '9'),
      'scheduledArrival': _at(25),
      'arrival': _at(27),
      'scheduledDeparture': _at(28),
      'departure': _at(30),
    },
    {
      ..._place('Schöneweide'),
      'scheduledArrival': _at(40),
      'arrival': _at(42),
      'scheduledDeparture': _at(40),
      'departure': _at(42),
    },
  ],
};

/// A train into Berlin ten minutes late, and the walk to the [_ice].
List<Map<String, dynamic>> _wayThere() => [
  {
    'mode': 'REGIONAL_RAIL',
    'startTime': _at(-30),
    'endTime': _at(3),
    'scheduledStartTime': _at(-30),
    'scheduledEndTime': _at(-7),
    'duration': 1980,
    'displayName': 'RE1',
    'tripId': 'trip-re1',
    'realTime': true,
    'from': _place('Potsdam Hbf'),
    'to': _place('Berlin Hauptbahnhof', track: '2'),
  },
  {
    'mode': 'WALK',
    'startTime': _at(3),
    'endTime': _at(8),
    'duration': 300,
    'distance': 260.0,
    'from': _place('Berlin Hauptbahnhof', track: '2'),
    'to': _place('Berlin Hauptbahnhof', track: '7'),
  },
];

Itinerary _journey(List<Map<String, dynamic>> legs) => Itinerary.fromJson({
  'duration': 3600,
  'startTime': legs.first['startTime'],
  'endTime': legs.last['endTime'],
  'transfers': 0,
  'legs': legs,
});

JourneyLine _line(
  Itinerary itinerary, {
  DateTime? now,
  bool showsAnyway = false,
}) => JourneyLine(
  itinerary,
  now: now ?? itinerary.startTime.subtract(const Duration(hours: 1)),
  showsAnyway: showsAnyway,
  fromName: 'Alexanderplatz',
  toName: 'Augustusplatz',
);

/// What was tapped, for the test to read.
class _Tapped {
  LineTap? tap;
  int? backup;
  String? stop;
  Leg? connection;
  LineBranch? branch;
  LineBranch? sign;
  bool isLookingElsewhere = false;
}

Future<_Tapped> _pump(
  WidgetTester tester,
  JourneyLine line, {
  int? openRide,
  // The test font is twice as wide as the app's.
  double width = 900,
  double text = 1,
  List<LineBranch> branches = const [],
  bool offersBackup = true,
}) async {
  final tapped = _Tapped();
  tester.view.physicalSize = Size(width, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    ChangeNotifierProvider<ThemeProvider>(
      create: (_) => ThemeProvider(),
      child: WidgetsApp(
        // Built anew where a test shows several journeys.
        key: UniqueKey(),
        color: const Color(0xFF000000),
        builder: (context, child) => ReadableTextScale(child: child!),
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => SingleChildScrollView(
            child: JourneyLineView(
              line,
              openRide: openRide,
              branches: branches,
              onSwitch: (branch) => tapped.branch = branch,
              onBackSign: (branch) => tapped.sign = branch,
              onOtherWays: (
                label: 'Other ways',
                onTap: () => tapped.isLookingElsewhere = true,
              ),
              onTap: (tap) => tapped.tap = tap,
              onBackup: offersBackup ? (at) => tapped.backup = at : null,
              onStop: (_, stop) => tapped.stop = stop.name,
              onConnectionInfo: (ride) => tapped.connection = ride,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  return tapped;
}

RenderLineLayout _layout(WidgetTester tester) =>
    tester.renderObject<RenderLineLayout>(find.byType(LineLayout));

/// How long the line is from step [from] to step [to].
double _lengthOf(WidgetTester tester, int from, int to) {
  final rows = _layout(tester).rows;
  return rows[StepMark(to)]!.top -
      rows[StepMark(from)]!.top -
      JourneyMetrics.ring;
}

/// Where the line has the dot for the time it is.
Offset _nowDot(WidgetTester tester) {
  Offset? at;
  expect(
    find.byType(LineLayout),
    paints..everything((method, arguments) {
      if (method == #drawCircle && arguments[1] == kNowDotRadius) {
        at = arguments[0] as Offset;
      }
      return true;
    }),
  );
  return at!;
}

List<LineTap> _taps(WidgetTester tester) =>
    tester.state<JourneyLineViewState>(find.byType(JourneyLineView)).taps;

StepLook _lookOf(WidgetTester tester, IconData icon) => tester
    .widget<StepRing>(
      find.byWidgetPredicate((w) => w is StepRing && w.icon == icon).first,
    )
    .look;

TextStyle _styleOf(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!;

/// Every text on screen that prints something, by where it stands.
Map<String, Rect> _printed(WidgetTester tester) => {
  for (final element in find.byType(RichText).evaluate())
    if (element.widget case final RichText text
        // What stands inside another text is laid out by that.
        when text.text.toPlainText().trim().length > 1 &&
            element.findAncestorWidgetOfExactType<RichText>() == null)
      '${text.text.toPlainText()}@${tester.getRect(find.byWidget(text)).top}':
          tester.getRect(find.byWidget(text)),
};

void _expectNothingOverlaps(WidgetTester tester) {
  final printed = _printed(tester).entries.toList();
  for (var i = 0; i < printed.length; i++) {
    for (var j = i + 1; j < printed.length; j++) {
      final (a, b) = (printed[i].value, printed[j].value);
      final over = a.intersect(b);
      final isInside = a.expandToInclude(b) == a || b.expandToInclude(a) == b;
      expect(
        over.width <= 1 || over.height <= 1 || isInside,
        isTrue,
        reason: '${printed[i].key} on ${printed[j].key}',
      );
    }
  }
}

typedef _Shown = ({JourneyLine line, List<LineBranch> branches});

/// Plan A, the first of [plans], as the screen shows it beside the others.
_Shown _trip(List<Itinerary> plans, {DateTime? now}) {
  final at = now ?? DateTime(2030, 6, 1, 7);
  final all = plansOf(plans);
  final ways = TripWays(all, open: plans.first, openAs: all.first);
  final line = JourneyLine(
    plans.first,
    now: at,
    wayOn: wayOnOf(ways, now: at),
  );
  return (line: line, branches: lineBranchesOf(line, ways));
}

Future<_Tapped> _pumpTrip(
  WidgetTester tester,
  _Shown shown, {
  double width = 900,
  double text = 1,
  bool offersBackup = true,
}) => _pump(
  tester,
  shown.line,
  branches: shown.branches,
  width: width,
  text: text,
  offersBackup: offersBackup,
);

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  group('a ride says', () {
    testWidgets('its name, where it goes, from where and from which platform', (
      tester,
    ) async {
      await _pump(tester, _line(_journey([_ice()])));
      expect(find.text('ICE 599'), findsOneWidget);
      expect(find.text('Flughafen BER'), findsNWidgets(2));
      expect(find.text('Berlin Hauptbahnhof'), findsOneWidget);
      expect(find.text('Track 7'), findsOneWidget);
    });

    testWidgets('when it really leaves, and by how much that moved', (
      tester,
    ) async {
      await _pump(tester, _line(_journey([_ice()])));
      expect(find.text(_clock(10)), findsOneWidget);
      expect(find.text(_clock(8)), findsNothing);
      expect(find.text('+2m'), findsNWidgets(2));
      expect(_styleOf(tester, _clock(10)).color, kLateDeparture);
      // Grey: a red "+2m" would read as two minutes still to add.
      final note = tester.widget<Text>(find.text('+2m').first).style!.color!;
      expect(note.r, closeTo(note.g, 0.01));
      expect(note.g, closeTo(note.b, 0.01));
    });

    testWidgets('a time nobody reports in black, without the dot', (
      tester,
    ) async {
      await _pump(tester, _line(_journey([_ice(isLive: false)])));
      final color = _styleOf(tester, _clock(10)).color;
      expect(color, isNot(kLateDeparture));
      expect(color, isNot(kOnTimeDeparture));
    });

    testWidgets('how long it takes, how many stops, and that something is '
        'wrong', (tester) async {
      await _pump(tester, _line(_journey([_ice()])));
      expect(find.textContaining('50m · 2'), findsOneWidget);
      expect(find.byIcon(LucideIcons.triangleAlert), findsOneWidget);
      expect(find.text('Lift out of order'), findsOneWidget);
      expect(find.text('Use the stairs.'), findsNothing);
    });

    testWidgets('that its track is not known, where it should have one', (
      tester,
    ) async {
      for (final (mode, says) in [
        ('HIGHSPEED_RAIL', findsOneWidget),
        ('REGIONAL_RAIL', findsOneWidget),
        // Most of these have none, so a dash would say nothing.
        ('SUBWAY', findsNothing),
        ('BUS', findsNothing),
      ]) {
        final ride = {
          ..._ice(mode: mode, track: null),
          if (mode == 'SUBWAY' || mode == 'BUS') 'to': _place('Flughafen BER'),
        };
        await _pump(tester, _line(_journey([ride])));
        expect(find.text('Track –'), says, reason: mode);
      }
    });

    testWidgets('that its track is not known, once another of its kind has '
        'one', (tester) async {
      final legs = _wayThere();
      legs.first['mode'] = 'TRAM';
      final tram = _ice(mode: 'TRAM', track: null);
      await _pump(tester, _line(_journey([...legs, tram])));
      // The first tram leaves, and this one, without a known track.
      expect(find.text('Track –'), findsNWidgets(2));
      final bus = {
        ..._ice(mode: 'BUS', track: null),
        'to': _place('Flughafen BER'),
      };
      await _pump(tester, _line(_journey([...legs, bus])));
      expect(find.text('Track –'), findsOneWidget);
    });

    testWidgets(
      'the part of the station with its track, where trams have one',
      (tester) async {
        await _pump(tester, _line(tripPlanA()));
        expect(find.text('Tram/Bus'), findsOneWidget);
        // The first ride is a tram too now, and its track is known.
        final trams = capturedItinerary(
          'plan_trip_plans',
          edit: (legs) => legs[1]['mode'] = 'TRAM',
        );
        await _pump(tester, _line(trams));
        expect(find.text('Tram/Bus · Track –'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('Tram/Bus, Track not known yet')),
          findsOneWidget,
        );
      },
    );

    testWidgets('that nobody knows yet where it gets in', (tester) async {
      Itinerary ride(String mode, {String? track = '7'}) => _journey([
        {..._ice(mode: mode, track: track), 'to': _place('Flughafen BER')},
      ]);
      await _pump(tester, _line(ride('HIGHSPEED_RAIL')));
      expect(find.text('Track –'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp('Arrive at Flughafen BER, Track not known yet\$'),
        ),
        findsOneWidget,
      );
      await _pump(tester, _line(ride('BUS', track: null)));
      expect(find.text('Track –'), findsNothing);
      // Its bay is known where it leaves.
      await _pump(tester, _line(ride('BUS')));
      expect(find.text('Track –'), findsOneWidget);
      // Once the rider is there it is no question any more.
      final after = _t0.add(const Duration(minutes: 61));
      await _pump(tester, _line(ride('HIGHSPEED_RAIL'), now: after));
      expect(find.text('Track –'), findsNothing);
      expect(find.text('Track 7'), findsOneWidget);
    });

    testWidgets('its platform on a plate where it leaves, and in plain text '
        'where it gets in, known or not', (tester) async {
      bool hasPlate(Finder text) => find
          .ancestor(of: text, matching: find.byType(DecoratedBox))
          .evaluate()
          .any(
            (box) => box.findAncestorWidgetOfExactType<PlatformPlate>() != null,
          );
      for (final minutes in [0, 11, 30]) {
        final now = _t0.add(Duration(minutes: minutes));
        await _pump(tester, _line(_journey([_ice()]), now: now));
        expect(hasPlate(find.text('Track 7')), isTrue, reason: '$minutes');
        expect(hasPlate(find.text('Track 3')), isFalse, reason: '$minutes');
      }
      final unknown = _journey([
        {..._ice(track: null), 'to': _place('Flughafen BER')},
      ]);
      await _pump(tester, _line(unknown));
      final dash = find.text('Track –');
      expect(hasPlate(dash.first), isTrue);
      expect(hasPlate(dash.last), isFalse);
    });

    testWidgets('a bus bay where the feed has one', (tester) async {
      await _pump(tester, _line(_journey([_ice(mode: 'BUS', track: 'C4')])));
      expect(find.text('Track C4'), findsOneWidget);
    });

    testWidgets('no empty line where it says nothing about where it goes', (
      tester,
    ) async {
      await _pump(tester, _line(_journey([_ice(headsign: '')])));
      expect(find.text(''), findsNothing);
      expect(find.text('Flughafen BER'), findsOneWidget);
    });
  });

  group('an open ride', () {
    testWidgets('shows its stops with both times, platform and delay', (
      tester,
    ) async {
      await _pump(tester, _line(_journey([_ice()])), openRide: 1);
      expect(find.text('Ostkreuz'), findsOneWidget);
      expect(find.text(_clock(27)), findsOneWidget);
      expect(find.text(_clock(30)), findsOneWidget);
      expect(find.text('Track 9'), findsOneWidget);
      // It only calls at the other: one time.
      expect(find.text(_clock(42)), findsOneWidget);
      expect(
        tester.getRect(find.text('Track 9')).left,
        greaterThan(tester.getRect(find.text('Ostkreuz')).right),
      );
    });

    testWidgets('says what else is known, each under what it is', (
      tester,
    ) async {
      final tapped = await _pump(
        tester,
        _line(_journey([_ice()])),
        openRide: 1,
      );
      for (final (label, value) in [
        ('Operated by', 'Deutsche Bahn'),
        ('Line', 'Intercity-Express 599'),
        ('Vehicle', 'High-speed rail'),
        ('Distance', '41.0 km'),
        ('Times', 'Live from the operator'),
      ]) {
        expect(find.text(label), findsOneWidget);
        expect(find.text(value), findsOneWidget);
      }
      await tester.tap(find.textContaining('Connection'));
      expect(tapped.connection?.tripId, 'trip-ice');
    });

    testWidgets('has what the operator says in full', (tester) async {
      await _pump(tester, _line(_journey([_ice()])), openRide: 1);
      expect(find.text('Lift out of order'), findsOneWidget);
      expect(find.text('Use the stairs.'), findsOneWidget);
    });

    testWidgets('opens the departures of a stop', (tester) async {
      final tapped = await _pump(
        tester,
        _line(_journey([_ice()])),
        openRide: 1,
      );
      await tester.tap(find.text('Ostkreuz'));
      expect(tapped.stop, 'Ostkreuz');
    });

    testWidgets('fades the stops behind the clock', (tester) async {
      await _pump(
        tester,
        _line(_journey([_ice()]), now: _t0.add(const Duration(minutes: 35))),
        openRide: 1,
      );
      final dots = tester.widgetList<StopDot>(find.byType(StopDot)).toList();
      expect(dots.first.color.a, lessThan(1));
      expect(dots.last.color.a, 1);
    });

    testWidgets('has the clock between the stops it is between', (
      tester,
    ) async {
      Offset stop(int i) =>
          tester.getCenter(find.byType(StopDot).at(i)) -
          tester.getTopLeft(find.byType(LineLayout));
      for (final (minutes, above, below) in [
        (26, null, 0),
        (31, 0, 1),
        (41, 0, 1),
        (43, 1, null),
      ]) {
        await _pump(
          tester,
          _line(_journey([_ice()]), now: _t0.add(Duration(minutes: minutes))),
          openRide: 1,
        );
        final now = _nowDot(tester).dy;
        if (above != null) expect(now, greaterThan(stop(above).dy));
        if (below != null) expect(now, lessThan(stop(below).dy));
      }
    });
  });

  testWidgets('a walk does the same on its line as in its words', (
    tester,
  ) async {
    await _pump(tester, _line(tripPlanA()));
    for (final (step, kind) in [
      (0, LineTapKind.walkOnMap),
      (3, LineTapKind.change),
      (7, LineTapKind.walkOnMap),
    ]) {
      final kinds = [
        for (final tap in _taps(tester))
          if (tap.step == step && tap.kind != LineTapKind.departures) tap.kind,
      ];
      expect(kinds, [kind, kind], reason: 'step $step');
    }
  });

  group('a change', () {
    Itinerary change() => _journey([..._wayThere(), _ice()]);

    testWidgets('has when the train gets in, late as it is, and when the next '
        'leaves', (tester) async {
      await _pump(tester, _line(change()));
      // Ten minutes down, though the walk beside it knows no delay.
      expect(_styleOf(tester, _clock(3)).color, kLateDeparture);
      expect(find.text('+10m'), findsOneWidget);
      expect(find.text(_clock(-7)), findsNothing);
      expect(find.text(_clock(10)), findsOneWidget);
      expect(find.text('Track 2'), findsOneWidget);
      expect(find.text('Track 7'), findsOneWidget);
    });

    testWidgets('names its station once', (tester) async {
      await _pump(tester, _line(change()));
      expect(find.text('Berlin Hauptbahnhof'), findsOneWidget);
    });

    testWidgets('says how long there is to it', (tester) async {
      final tapped = await _pump(tester, _line(change()));
      final words = find.textContaining('7m to change');
      expect(words, findsOneWidget);
      await tester.tap(words);
      expect(tapped.tap?.kind, LineTapKind.change);
      expect(tapped.tap?.step, 2);
    });

    testWidgets('offers a backup right beneath its station, with the stops of '
        'a ride open too', (tester) async {
      for (final open in [null, 1, 3]) {
        final tapped = await _pump(tester, _line(change()), openRide: open);
        final link = find.bySemanticsLabel(_backup);
        expect(link, findsOneWidget);
        final row = tester.getRect(link);
        final words = tester.getRect(find.textContaining('7m to change'));
        expect(row.top - words.bottom, inInclusiveRange(0, 10));
        expect(row.bottom, lessThan(tester.getRect(find.text('ICE 599')).top));
        await tester.tap(link);
        expect(tapped.backup, 2);
        expect(tapped.tap, isNull);
      }
    });

    testWidgets('to another station has it at the one the rider gets in at', (
      tester,
    ) async {
      final line = _line(capturedItinerary('plan_same_departure'));
      final tapped = await _pump(tester, line);
      final link = find.bySemanticsLabel(_backup).first;
      final row = tester.getRect(link);
      expect(
        row.top,
        greaterThan(tester.getRect(find.text('Paris-Nord').last).bottom),
      );
      expect(row.bottom, lessThan(tester.getRect(find.text('Paris Est')).top));
      await tester.tap(link);
      expect(line.steps[tapped.backup!].arriving!.to.name, 'Paris-Nord');
    });

    testWidgets('makes no stretch but its own longer for its backup', (
      tester,
    ) async {
      final line = _line(tripPlanA());
      await _pump(tester, line, offersBackup: false);
      final before = [for (var i = 0; i < 7; i++) _lengthOf(tester, i, i + 1)];
      await _pump(tester, line);
      for (final (i, length) in before.indexed) {
        expect(
          _lengthOf(tester, i, i + 1),
          i == 3 || i == 5 ? greaterThan(length) : closeTo(length, 1),
          reason: '$i',
        );
      }
    });

    testWidgets('that got tight is loud, and marks the ride it leads to', (
      tester,
    ) async {
      await _pump(tester, _line(tripPlanALate(1)));
      expect(
        tester.widgetList<StepRing>(find.byType(StepRing)).map((r) => r.look),
        contains(StepLook.atRisk),
      );
      expect(find.textContaining('2m to change'), findsOneWidget);
    });
  });

  group('where the clock is', () {
    Itinerary ride() => _journey([_ice()]);

    testWidgets('nothing is behind before it starts', (tester) async {
      await _pump(tester, _line(ride()));
      final looks = tester
          .widgetList<StepRing>(find.byType(StepRing))
          .map((ring) => ring.look);
      expect(looks, isNot(contains(StepLook.gone)));
      // The ride to take next stands out.
      expect(_lookOf(tester, LucideIcons.trainHighSpeed), StepLook.next);
    });

    testWidgets('a ring stays until the rider stands at it', (tester) async {
      await _pump(
        tester,
        _line(ride(), now: _t0.add(const Duration(minutes: 9))),
      );
      expect(_lookOf(tester, LucideIcons.trainHighSpeed), StepLook.next);
      await _pump(
        tester,
        _line(ride(), now: _t0.add(const Duration(minutes: 11))),
      );
      expect(_lookOf(tester, LucideIcons.trainHighSpeed), StepLook.gone);
    });
  });

  group('a journey that breaks', () {
    usePhoneZone('Europe/Berlin');

    testWidgets('says by how much, and folds the rest', (tester) async {
      final tapped = await _pump(tester, _line(tripPlanALate(9)));
      expect(find.text('6m too late'), findsOneWidget);
      expect(_lookOf(tester, LucideIcons.trainHighSpeed), StepLook.broken);
      // The rest is named, its times struck, and has no rings of its own.
      final tram = tripPlanA().legs[5];
      expect(find.text('4'), findsOneWidget);
      expect(
        _styleOf(tester, formatTime(tram.startTime, tz: null)).decoration,
        TextDecoration.lineThrough,
      );
      expect(find.byIcon(LucideIcons.flag), findsNothing);
      await tester.tap(find.textContaining('6m too late'));
      expect(tapped.tap?.kind, LineTapKind.showAnyway);
    });

    testWidgets('needs its backup', (tester) async {
      final tapped = await _pump(tester, _line(tripPlanALate(9)));
      await tester.tap(find.bySemanticsLabel(_backup));
      expect(tapped.backup, 3);
    });

    testWidgets('shown anyway is there to its end, the reason at the change', (
      tester,
    ) async {
      await _pump(tester, _line(tripPlanALate(9), showsAnyway: true));
      expect(find.byIcon(LucideIcons.flag), findsOneWidget);
      expect(find.textContaining('6m too late'), findsOneWidget);
      expect(find.textContaining('Show anyway'), findsNothing);
      final tram = tripPlanA().legs[5];
      expect(
        _styleOf(tester, formatTime(tram.startTime, tz: null)).decoration,
        isNull,
      );
    });
  });

  group('another way', () {
    final a = timed([s5, ice597, re50]);
    final later = timed([s5, ice91, ic2447]);
    final sameIce = timed([re1, ice597, re50]);

    testWidgets('says what to board, when it is there, and how much later', (
      tester,
    ) async {
      final shown = _trip([a, later]);
      final tapped = await _pumpTrip(tester, shown);
      expect(find.text('ICE 91'), findsOneWidget);
      expect(find.textContaining('11:45, 10m later'), findsOneWidget);
      final row = find.bySemanticsLabel(RegExp('^Or take ICE 91, 08:55'));
      expect(tester.getSemantics(row).label, endsWith('Plan B'));
      expect(
        tester.getRect(row).top,
        greaterThan(tester.getRect(find.text('ICE 597')).bottom),
      );
      expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
      await tester.tap(row);
      expect(tapped.branch, shown.branches.single);
      expect(tapped.tap, isNull);
    });

    testWidgets('is a word and an arrow off the screen', (tester) async {
      await _pumpTrip(tester, _trip([a, later]));
      expect(find.textContaining(kSwitchWord), findsOneWidget);
      expect(find.byIcon(UiIcons.next), findsWidgets);
    });

    testWidgets('nobody can take any more can only be looked at', (
      tester,
    ) async {
      final shown = _trip([a, later], now: clock.at(9, 0));
      final tapped = await _pumpTrip(tester, shown);
      final row = find.bySemanticsLabel(RegExp('^Plan B no longer works'));
      expect(
        find.descendant(of: row, matching: find.text(kShowWord)),
        findsOne,
      );
      await tester.tap(row);
      expect(tapped.branch?.plan?.letter, 'B');
    });

    testWidgets('that gets back on the same train has a sign to ask about', (
      tester,
    ) async {
      final shown = _trip([a, sameIce]);
      final tapped = await _pumpTrip(tester, shown);
      final sign = find.byType(BackIcon);
      expect(sign, findsOneWidget);
      await tester.tap(sign);
      expect(tapped.sign, shown.branches.single);
      expect(tapped.branch, isNull);
      // A finger beside it, but still in its reach, means it too.
      tapped.sign = null;
      await tester.tapAt(tester.getCenter(sign) + const Offset(-20, 0));
      expect(tapped.sign, isNotNull);
      expect(find.bySemanticsLabel('Gets back on ICE 597'), findsOneWidget);
    });

    testWidgets('nobody saved has a ring in the place of a letter', (
      tester,
    ) async {
      final shown = _trip([
        a,
        timed([re1, ice597, ic2447]),
      ]);
      await _pumpTrip(tester, shown);
      expect(find.byType(WayRing), findsNWidgets(2));
      expect(find.bySemanticsLabel(RegExp('not saved\$')), findsNWidgets(2));
    });

    testWidgets('each backup says out loud which station it is from', (
      tester,
    ) async {
      final tapped = await _pumpTrip(tester, _trip([a]));
      for (final (station, step) in [
        ('Berlin Hauptbahnhof', 2),
        ('Leipzig Hbf', 4),
      ]) {
        final link = find.bySemanticsLabel('Backup from here, $station');
        tester.semantics.tap(
          find.semantics.byLabel('Backup from here, $station'),
        );
        expect(link, findsOneWidget);
        expect(tapped.backup, step);
      }
    });

    testWidgets('leaves every backup at its change', (tester) async {
      List<int> backups() => [
        for (final mark in _layout(tester).rows.keys)
          if (mark is BackupMark) mark.step,
      ];
      await _pumpTrip(tester, _trip([a]));
      final before = backups();
      expect(before, [2, 4]);
      await _pumpTrip(tester, _trip([a, later]));
      expect(backups(), before);
      final rows = _layout(tester).rows;
      expect(
        rows[const BackupMark(2)]!.bottom,
        lessThan(rows[const StepMark(3)]!.top),
      );
      expect(
        rows[const BranchMark(0)]!.top,
        greaterThan(rows[const StepMark(3)]!.top),
      );
    });

    testWidgets('makes no other stretch longer', (tester) async {
      await _pump(tester, _line(a), offersBackup: false);
      final ride = _lengthOf(tester, 3, 4);
      final before = _lengthOf(tester, 1, 2);
      await _pumpTrip(tester, _trip([a, later]), offersBackup: false);
      expect(_lengthOf(tester, 3, 4), greaterThan(ride + 40));
      expect(_lengthOf(tester, 1, 2), closeTo(before, 1));
    });
  });

  group('where another plan carries on', () {
    final noIce = timed([s5, ice597, re50], cancelled: {'ice 597'});
    final noS5 = timed([s5, ice597, re50], cancelled: {'s5'});

    testWidgets('its sign stands under what broke, and its ride is next', (
      tester,
    ) async {
      await _pumpTrip(
        tester,
        _trip([
          noIce,
          timed([s5, ice91, ic2447]),
        ], now: clock.at(8, 2)),
      );
      final sign = find.bySemanticsLabel(RegExp('^Plan B carries on'));
      expect(sign, findsOneWidget);
      final broken = tester.getRect(find.text('ICE 597'));
      final onward = tester.getRect(find.text('ICE 91'));
      expect(tester.getRect(sign).top, greaterThan(broken.bottom - 1));
      expect(tester.getRect(sign).bottom, lessThan(onward.top + 16));
      expect(
        find.bySemanticsLabel(RegExp('^Next, with Plan B')),
        findsOneWidget,
      );
      // At the end the time stands there it would have been.
      expect(_styleOf(tester, '11:35').decoration, TextDecoration.lineThrough);
      expect(find.text('Other ways'), findsNothing);
    });

    testWidgets('and comes back on to the same train, what follows holds', (
      tester,
    ) async {
      await _pumpTrip(
        tester,
        _trip([
          noS5,
          timed([re1, ice597, ic2447]),
        ]),
      );
      final rings = tester.widgetList<StepRing>(find.byType(StepRing));
      expect(rings.where((r) => r.look == StepLook.broken), hasLength(1));
      expect(find.text('RE50'), findsOneWidget);
      expect(_styleOf(tester, '11:35').decoration, isNull);
      // Two lines side by side, and one again.
      final x = [
        for (final ring in find.byType(StepRing).evaluate())
          tester.getCenter(find.byWidget(ring.widget)).dx,
      ];
      expect(x.toSet(), hasLength(2));
      expect(x.last, x.first);
    });

    testWidgets('where nothing does, there are other ways to look for', (
      tester,
    ) async {
      final tapped = await _pumpTrip(tester, _trip([noIce]));
      expect(find.bySemanticsLabel(_backup), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Other ways'));
      expect(tapped.isLookingElsewhere, isTrue);
    });

    for (final (width, text) in [(360.0, 1.0), (360.0, 2.0)]) {
      testWidgets('all of it fits, $width wide at $text', (tester) async {
        for (final plans in [
          [
            noIce,
            timed([s5, ice91, ic2447]),
          ],
          [
            noS5,
            timed([re1, ice597, ic2447]),
          ],
          [
            timed([s5, ice597, re50]),
            timed([re1, ice597, ic2447]),
          ],
        ]) {
          await _pumpTrip(tester, _trip(plans), width: width, text: text);
          _expectNothingOverlaps(tester);
        }
      });
    }
  });

  group('by bike or scooter', () {
    testWidgets('a bike says how far, and whether it may come along', (
      tester,
    ) async {
      final tapped = await _pump(
        tester,
        _line(capturedItinerary('refresh_itinerary_bike')),
      );
      expect(find.text('Bike'), findsNWidgets(2));
      expect(find.textContaining('24m · '), findsOneWidget);
      expect(find.text('Bikes allowed'), findsOneWidget);
      await tester.tap(find.text('Bike').first);
      expect(tapped.tap?.kind, LineTapKind.change);
    });

    testWidgets('a scooter that is gone loses only itself', (tester) async {
      await _pump(
        tester,
        _line(
          capturedItinerary(
            'refresh_itinerary_rental',
            edit: (legs) => legs[1]['cancelled'] = true,
          ),
        ),
      );
      expect(find.text('No longer there'), findsOneWidget);
      expect(find.byIcon(LucideIcons.flag), findsOneWidget);
      expect(find.textContaining('Show anyway'), findsNothing);
    });
  });

  group('the length of the line', () {
    testWidgets('every step is the same, however long it takes', (
      tester,
    ) async {
      // From 2 minutes on the underground to 8 hours on a coach, and from a
      // change of 8 minutes to one of 83.
      final line = _line(capturedItinerary('plan_same_departure'));
      await _pump(tester, line, offersBackup: false);
      final rides = <double>{};
      final places = <double>{};
      for (final (i, step) in line.steps.indexed) {
        final stretch = line.stretchOf(i);
        if (stretch == null || stretch.seconds == 0) continue;
        (step.isPlace ? places : rides).add(_lengthOf(tester, i, i + 1));
      }
      // The day has a row of its own on one of the changes.
      expect(places.remove(places.reduce(math.max)), isTrue);
      // The test font is a little taller than its line.
      for (final lengths in [rides, places]) {
        final spread = lengths.reduce(math.max) - lengths.reduce(math.min);
        expect(spread, lessThan(5), reason: '$lengths');
      }
    });

    testWidgets('a step does not hang on another way or a backup in it', (
      tester,
    ) async {
      final a = timed([s5, ice597, re50]);
      await _pumpTrip(
        tester,
        _trip([
          a,
          timed([s5, ice91, ic2447]),
        ]),
      );
      double under(Finder words, int next) =>
          _layout(tester).rows[StepMark(next)]!.top -
          (tester.getRect(words).bottom -
              tester.getRect(find.byType(LineLayout)).top);
      final ride = under(find.textContaining('1h 40m'), 6);
      expect(under(find.textContaining('10m later'), 4), closeTo(ride, 3));
      expect(under(find.text('Backup from here').last, 5), closeTo(ride, 3));
    });

    testWidgets('midnight is named where a change goes past it', (
      tester,
    ) async {
      await _pump(tester, _line(capturedItinerary('plan_same_departure')));
      final day = tester.getCenter(find.text('Thu 29 Oct')).dy;
      expect(day, greaterThan(tester.getCenter(find.text('Offenburg')).dy));
      expect(day, lessThan(tester.getCenter(find.text('RE7 (17031)')).dy));
    });
  });

  group('midnight on a ride', () {
    usePhoneZone('Europe/Berlin');
    const night = Timed(
      'ice 1',
      hauptbahnhof,
      (23, 0),
      dresden,
      (26, 0),
      calls: {ostkreuz: (23, 30), leipzig: (24, 40)},
    );
    double at(WidgetTester tester, Finder found) => tester.getCenter(found).dy;

    testWidgets('stands between it and where it gets in', (tester) async {
      await _pump(tester, _line(timed([night])));
      final day = at(tester, find.text('Sun 2 Jun'));
      expect(day, greaterThan(at(tester, find.textContaining('3h'))));
      expect(day, lessThan(at(tester, find.byIcon(LucideIcons.flag))));
    });

    testWidgets('stands between the stops it falls between', (tester) async {
      await _pump(tester, _line(timed([night])), openRide: 1);
      final day = at(tester, find.text('Sun 2 Jun'));
      expect(day, greaterThan(at(tester, find.text('Ostkreuz'))));
      expect(day, lessThan(at(tester, find.text('Leipzig Hbf'))));
    });

    testWidgets('has the clock on its right side', (tester) async {
      for (final (minutes, isPast) in [(-1, false), (1, true)]) {
        for (final open in [null, 1]) {
          final now = clock.at(24, 0).add(Duration(minutes: minutes));
          await _pump(tester, _line(timed([night]), now: now), openRide: open);
          final day =
              at(tester, find.text('Sun 2 Jun')) -
              tester.getTopLeft(find.byType(LineLayout)).dy;
          final dot = _nowDot(tester).dy;
          expect(dot, isPast ? greaterThan(day) : lessThan(day));
        }
      }
    });
  });

  group('a finger', () {
    for (final width in [400.0, 360.0]) {
      testWidgets('has 44 px for everything to tap, $width wide', (
        tester,
      ) async {
        for (final line in [
          _line(tripPlanA()),
          _line(tripPlanALate(9)),
          _line(tripPlanALate(9), showsAnyway: true),
          _line(capturedItinerary('plan_same_departure')),
          _line(capturedItinerary('refresh_itinerary_bike')),
        ]) {
          await _pump(tester, line, width: width);
          // What the line and the words beside it do is the same.
          final largest = <(LineTapKind, int), double>{};
          for (final tap in _taps(tester)) {
            final key = (tap.kind, tap.step);
            final side = tap.area.shortestSide;
            if (side > (largest[key] ?? 0)) largest[key] = side;
          }
          for (final MapEntry(:key, :value) in largest.entries) {
            expect(value, greaterThanOrEqualTo(43.5), reason: '$key');
          }
        }
      });
    }

    testWidgets('gets the ride from its ring, its line and its name', (
      tester,
    ) async {
      final tapped = await _pump(tester, _line(tripPlanA()));
      final ring = _layout(tester).rows[const StepMark(4)]!;
      final x = tester.getCenter(find.byType(StepRing).at(4)).dx;
      for (final at in [
        Offset(x, ring.top + 16),
        Offset(x, ring.top + 60),
        tester.getCenter(find.text('ICE 597')),
      ]) {
        tapped.tap = null;
        await tester.tapAt(at);
        expect(tapped.tap?.kind, LineTapKind.stops, reason: '$at');
        expect(tapped.tap?.step, 4);
      }
    });

    testWidgets('gets departures from a station’s name, and none from an '
        'address', (tester) async {
      final tapped = await _pump(tester, _line(tripPlanA()));
      await tester.tap(find.text('Leipzig Hbf'));
      expect(tapped.tap?.kind, LineTapKind.departures);
      tapped.tap = null;
      await tester.tap(find.text('Augustusplatz'));
      expect(tapped.tap, isNull);
    });
  });

  group('nothing lands on anything else', () {
    for (final (name, width, text) in [
      ('on a narrow phone', 360.0, 1.0),
      ('with the largest text', 360.0, 2.0),
    ]) {
      testWidgets(name, (tester) async {
        for (final (line, open) in [
          (_line(tripPlanA()), null),
          (_line(tripPlanA()), 4),
          (_line(tripPlanALate(1)), null),
          (_line(tripPlanALate(9)), null),
          (_line(tripPlanALate(9), showsAnyway: true), null),
          (_line(capturedItinerary('refresh_itinerary_rental_swapped')), null),
        ]) {
          await _pump(tester, line, width: width, text: text, openRide: open);
          _expectNothingOverlaps(tester);
        }
      });
    }
  });

  testWidgets('a place and the station of its name are told apart, however '
      'short', (tester) async {
    await _pump(tester, _line(tripPlanA()), width: 360, text: 2);
    expect(find.text('Alexanderplatz'), findsOneWidget);
    expect(find.textContaining('S+U Alexanderplatz'), findsOneWidget);
  });

  testWidgets('a trip that starts at a stop names it once', (tester) async {
    await _pump(
      tester,
      _line(
        journey(
          departure: DateTime.utc(2030, 6, 1, 9),
          rides: const [FixtureRide(hauptbahnhof, ostkreuz, tripId: 's1')],
        ),
      ),
    );
    expect(find.text('Berlin Hauptbahnhof'), findsOneWidget);
  });

  testWidgets('read out, it says what to do in order, then each other way', (
    tester,
  ) async {
    final shown = _trip([
      timed([s5, ice597, re50], cancelled: {'ice 597'}),
      timed([s5, ice91, ic2447]),
    ]);
    await _pumpTrip(tester, shown);
    final said = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        if (node.label.isNotEmpty) node.label,
    ];
    expect(
      said,
      containsAllInOrder([
        contains('Start at'),
        contains('take S5'),
        contains('Change at Berlin'),
        contains('out of reach, ICE 597'),
        contains('Plan B carries on, 47 min to change'),
        contains('with Plan B, 08:55, take ICE 91'),
        contains('with Plan B, Change at Leipzig'),
        contains('Arrive at Dresden'),
      ]),
    );
    // Signs and glyphs on the line are drawn, not said.
    expect(said.where((label) => label.length < 3), isEmpty);
  });
}
