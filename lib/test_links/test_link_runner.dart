import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../models/my_location.dart';
import '../models/results_view.dart';
import '../models/routing_params.dart';
import '../models/saved_trip.dart';
import '../models/time_selection.dart';
import '../models/trip_group.dart';
import '../navigation/routes.dart';
import '../navigation/tabs.dart';
import '../providers/trip_task.dart';
import '../screens/connection_info_screen.dart';
import '../screens/itinerary_detail_screen.dart';
import '../screens/itinerary_list_screen.dart';
import '../screens/itinerary_map_screen.dart';
import '../services/app_restart.dart';
import '../services/routing_options_service.dart';
import '../services/saved_trips_service.dart';
import '../services/transitous_geocode_service.dart';
import '../utils/app_log.dart';
import 'test_link.dart';
import 'test_screens.dart';
import 'test_status.dart';
import 'test_storage.dart';

const String _kLog = 'TestLinks';

/// Does what test links ask, one after another, and says in [TestStatus]
/// how each went.
///
/// Screens are opened the way the rider would have opened them, over the
/// ones they are reached through, so everything after that, back included,
/// is the app as it is.
class TestLinkRunner {
  const TestLinkRunner._({
    required this.context,
    required this.folder,
    required this.hasTabs,
  });

  /// Any context under the app's navigator.
  final BuildContext context;

  /// Where files a link names are.
  final Directory folder;

  /// False while the welcome flow is showing: there is nothing behind it
  /// to open a screen over.
  final bool hasTabs;

  /// The last link asked for, while it is under way.
  static Future<void>? _last;

  static Future<void> run(
    BuildContext context,
    Uri uri, {
    required bool hasTabs,
    @visibleForTesting TestStatus? status,
  }) async {
    final before = _last;
    final done = Completer<void>();
    _last = done.future;
    await before;
    try {
      final reports = status ?? TestStatus.start();
      if (!context.mounted) return;
      await TestLinkRunner._(
        context: context,
        folder: reports.folder,
        hasTabs: hasTabs,
      )._run(uri, reports);
    } finally {
      done.complete();
      if (identical(_last, done.future)) _last = null;
    }
  }

  Future<void> _run(Uri uri, TestStatus status) async {
    final token = uri.queryParameters['token'];
    // The host only: the rest can hold a place.
    AppLog.info(_kLog, 'Test link: ${uri.host}');
    status.linkIs(TestLinkState.running, token: token);
    try {
      final link = TestLink.parse(uri);
      await _follow(link);
      if (link is ChangeStorage && link.restart) {
        status.linkIs(TestLinkState.restarting, token: token);
        if (!await const AppRestart().restart()) {
          throw const TestLinkException(
            'Stored, but the app cannot restart itself here',
          );
        }
        return;
      }
      status.linkIs(TestLinkState.done, token: token);
    } catch (error, stackTrace) {
      // Whatever went wrong, the test waiting for the link has to hear it.
      AppLog.warning(
        _kLog,
        'Test link failed',
        error: error,
        stackTrace: stackTrace,
      );
      status.linkIs(TestLinkState.failed, token: token, error: '$error');
    }
  }

  Future<void> _follow(TestLink link) async {
    switch (link) {
      case ReportStatus():
        return;
      case ChangeStorage():
        return _changeStorage(link);
      case OpenTestScreen() ||
          SearchJourneys() ||
          OpenTimetable() ||
          OpenConnection():
        if (!hasTabs) {
          throw const TestLinkException(
            'The welcome screen is showing: store welcome_seen as true first',
          );
        }
    }
    switch (link) {
      case OpenTestScreen(:final path):
        await _open(path);
      case SearchJourneys():
        await _search(link);
      case OpenTimetable(:final stop):
        final place = await _find(stop, type: 'STOP');
        if (context.mounted) context.goToTab(ShowTimetable(place));
      case OpenConnection(:final tripId):
        context.goToTab(const ShowTab(AppTab.timetables));
        _show(ConnectionInfoScreen(tripId: tripId));
      case ReportStatus() || ChangeStorage():
        return;
    }
  }

  /// Not waited for: the answer only comes once the screen closes.
  void _show(Screen<Never> screen) => unawaited(context.open(screen));

  Future<void> _open(List<String> path) async {
    final name = path.join('/');
    if (kTestScreens[name] case final target?) {
      context.goToTab(target.tab);
      target.screens.forEach(_show);
      return;
    }
    if (path case ['trips', final number, ...final rest]) {
      return _openTrip(number, rest);
    }
    throw TestLinkException(
      'No screen "$name": use ${kTestScreens.keys.join(', ')}, trips/1, '
      'trips/1/b, trips/1/map or trips/1/mesh',
    );
  }

  /// [number] counts from 1 through the trips still ahead, soonest first,
  /// and then the past ones. [rest] is a plan's letter, `map` or `mesh`.
  Future<void> _openTrip(String number, List<String> rest) async {
    final group = await _tripAt(number);
    if (!context.mounted) return;
    final part = rest.isEmpty ? null : rest.join('/').toLowerCase();
    final plan = switch (part) {
      null || 'map' || 'mesh' => group.main,
      final letter =>
        group.plans
                .where((plan) => plan.letter?.toLowerCase() == letter)
                .firstOrNull ??
            (throw TestLinkException(
              'Trip $number has no plan or view "$letter"',
            )),
    };
    context.goToTab(const ShowTab(AppTab.trips));
    if (part == 'mesh') {
      unawaited(
        context.start(AddPlan.to(group.id), ItineraryListScreen.plansOf(group)),
      );
      return;
    }
    _showPlan(plan);
    if (part == 'map') _show(ItineraryMapScreen(itinerary: plan.itinerary));
  }

  void _showPlan(SavedTrip plan) =>
      _show(ItineraryDetailScreen(itinerary: plan.itinerary, savedTrip: plan));

  static Future<TripGroup> _tripAt(String number) async {
    final index = int.tryParse(number);
    final groups = SavedTripsService.groupsOf(
      await SavedTripsService.getSavedTrips(),
    );
    final now = DateTime.now();
    final ordered = [
      ...groups.where((group) => !group.isPastAt(now)),
      ...groups.where((group) => group.isPastAt(now)),
    ];
    if (index == null || index < 1 || index > ordered.length) {
      throw TestLinkException(
        'No saved trip $number: there are ${ordered.length}',
      );
    }
    return ordered[index - 1];
  }

  Future<void> _search(SearchJourneys link) async {
    final from = await _findEnd(link.from);
    final to = await _findEnd(link.to);
    final options = await RoutingOptionsService.load();
    if (!context.mounted) return;
    final time = link.time;
    final params = RoutingParams(
      from: from,
      to: to,
      time: time == null && !link.isArriveBy
          ? TimeSelection.now()
          : TimeSelection(
              dateTime: time ?? DateTime.now(),
              isArriveBy: link.isArriveBy,
            ),
      options: options,
    );
    // The routing tab holds the same search, so back from the results lands
    // where it can be changed.
    context.goToTab(PlanJourney(params));
    if (link.shown == SearchShown.form) return;
    unawaited(
      context.start(
        PlanTrip(),
        ItineraryListScreen(
          params: params,
          initialView: switch (link.shown) {
            SearchShown.list => ResultsView.list,
            SearchShown.mesh => ResultsView.graph,
            SearchShown.defaultView || SearchShown.form => null,
          },
        ),
      ),
    );
  }

  Future<TransitousLocationSuggestion?> _findEnd(String? text) async =>
      switch (text) {
        null || '' => null,
        'here' => myLocationSuggestion,
        _ => _find(text),
      };

  /// The first place the server finds for [text], or the point it names.
  Future<TransitousLocationSuggestion> _find(
    String text, {
    String? type,
  }) async {
    if (type == null) {
      final point = TransitousGeocodeService.tryParseLatLon(text);
      if (point != null) return TransitousLocationSuggestion.fromLatLon(point);
    }
    final found = await TransitousGeocodeService.fetchSuggestions(
      text: text,
      type: type,
    );
    if (found.isEmpty) throw TestLinkException('Nothing found for "$text"');
    return found.first;
  }

  Future<void> _changeStorage(ChangeStorage link) async {
    if (link.action == StorageAction.dump) {
      File(
        '${folder.path}/${link.file}',
      ).writeAsStringSync(await TestStorage.dump());
      return;
    }
    final change = StorageChange.decode([
      for (final name in link.files) ..._read(name),
    ]);
    if (link.action == StorageAction.replace) {
      if (change.remove.isNotEmpty) {
        throw const TestLinkException(
          'replace removes everything the file does not set: leave out '
          '"remove"',
        );
      }
      return TestStorage.replace(change);
    }
    return TestStorage.patch(change);
  }

  List<int> _read(String name) {
    final file = File('${folder.path}/$name');
    if (!file.existsSync()) {
      throw TestLinkException('There is no file "$name"');
    }
    return file.readAsBytesSync();
  }
}
