import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/itinerary.dart';
import '../models/planner_place.dart';
import '../models/routing_options.dart';
import '../services/journey_graph_service.dart';
import '../services/routing_options_service.dart';
import '../utils/journey_graph.dart';
import '../utils/app_log.dart';
import '../utils/via_stops.dart';

const String _kLog = 'JourneyLocks';

/// What is locked on a results screen, and what the searches those locks
/// started found. Shared by the screen's list and graph, so both show the
/// same journeys and a lock set in one holds in the other.
///
/// A locked station is a via stop, beside those the rider searched with,
/// which stay in every search a lock starts. A locked ride fixes the journey
/// up to where it gets off, and the results become what goes on from there.
/// Each change of locks searches again and replaces what the last search
/// found; with nothing locked the screen's own results stand.
class JourneyLocksController extends ChangeNotifier {
  JourneyLocksController({
    required this.query,
    RideLock? initialLock,
    RideLock? initialCatch,
    this.search = JourneyGraphService.search,
  }) : assert(
         initialLock == null || initialCatch == null,
         'A ride is locked or caught, not both',
       ) {
    if (initialLock != null) {
      openOn(initialLock);
    } else if (initialCatch != null) {
      openOn(initialCatch, isCatch: true);
    }
  }

  /// Fixes [ride], or with [isCatch] finds ways to it, as what the screen
  /// was opened for: [letGo] never takes it off, since going back is then
  /// leaving the screen.
  void openOn(RideLock ride, {bool isCatch = false}) {
    AppLog.info(
      _kLog,
      'Opened ${isCatch ? 'catching' : 'as a backup from'} ${_rideOf(ride)}',
    );
    _opening = (ride: ride, isCatch: isCatch);
    _fixOpening();
    // Until the search answers, the fixed journey on its own.
    _results = [ride.itinerary];
    unawaited(_search());
  }

  void _fixOpening() {
    final (:ride, :isCatch) = _opening!;
    _lock = isCatch ? null : ride;
    _catching = isCatch ? ride : null;
    _catchFrom = _catchFromName = null;
    _locks = JourneyLocks(
      stationKeys: _locks.stationKeys,
      rideKeys: {ride.key},
      keepsAfter: isCatch,
    );
  }

  /// The search being locked, read when a lock is set: the screen may only
  /// know where it starts once its first page has loaded.
  final JourneyQuery Function() query;

  final JourneyGraphSearcher search;

  JourneyLocks _locks = const JourneyLocks();
  JourneyLocks get locks => _locks;

  /// The locked stations, by [GraphStation.key], for their ids and names.
  final Map<String, GraphStation> _stations = {};
  Iterable<GraphStation> get stations => _stations.values;

  /// The journey the latest station was locked on, which says in which
  /// order the stations come.
  Itinerary? _along;

  RideLock? _lock;
  RideLock? get lock => _lock;

  /// A ride being caught (#87): other ways to it. Exclusive with [lock],
  /// which searches on from it instead.
  RideLock? _catching;
  RideLock? get catching => _catching;

  /// Where ways to [catching] are searched from, when not where [query]
  /// starts: one of several places the journeys shown start from.
  PlannerPlace? _catchFrom;

  /// What [_catchFrom] is called, when the rider picked it.
  String? _catchFromName;
  String? get catchingFrom => _catchFromName;

  bool get isLocked => !_locks.isEmpty;

  /// The ride the screen was opened on ([openOn]), until it is taken off.
  ({RideLock ride, bool isCatch})? _opening;

  /// What the rider locked here, the latest last: a station by its key, a
  /// ride as [_kRide], there being only one at a time.
  final List<String> _lockedHere = [];
  static const String _kRide = 'ride';

  /// Whether there is a lock for [letGo] to undo.
  bool get canLetGo => _lockedHere.isNotEmpty;

  /// Undoes the latest lock set here. A ride locked in the place of the one
  /// the screen was opened on gives way to that one again.
  void letGo() {
    if (_lockedHere.isEmpty) return;
    final latest = _lockedHere.last;
    if (_stations[latest] case final station?) return toggleStation(station);
    if (_opening == null) return unlockRide();
    AppLog.info(_kLog, 'Back to the ride opened on');
    _lockedHere.remove(_kRide);
    _fixOpening();
    unawaited(_search());
  }

  /// What the latest search found; null with nothing locked, when the
  /// screen's own results are the ones to show.
  List<Itinerary>? _results;
  List<Itinerary>? get results => _results;

  /// Where the first page starts inside [results]: earlier pages go above
  /// it.
  int _resultsCenter = 0;
  int get resultsCenter => _resultsCenter;

  /// Whether [results] are what the locks as they are now found, rather
  /// than those before: not until their search answers, nor when it fails
  /// or finds nothing.
  bool _resultsKeepLocks = false;
  bool get resultsKeepLocks => _resultsKeepLocks;

  bool _searching = false;
  bool get searching => _searching;

  /// Cursors to the pages around what the latest search found.
  String? _earlier;
  String? _later;
  bool get hasEarlier => _earlier != null;
  bool get hasLater => _later != null;

  bool _loadingEarlier = false;
  bool _loadingLater = false;
  bool get loadingEarlier => _loadingEarlier;
  bool get loadingLater => _loadingLater;

  /// Why the last lock changed nothing, or less than it found: a search
  /// that failed or found nothing, journeys the planner could not check or
  /// whose changes don't work, or a station too many.
  String? _problem;
  String? get problem => _problem;

  /// Whether searching again may help with [problem]: the server was out
  /// of reach, or could not check every journey found.
  bool _canRetry = false;
  bool get canRetry => _canRetry && !_searching;

  /// Bumped by every search, so an answer that arrives after a newer search
  /// began is dropped.
  int _generation = 0;
  bool _disposed = false;

  /// Locks the journey [on] up to [ride], replacing any ride locked before:
  /// locking another ride moves where the journey is fixed up to.
  void lockRide(Itinerary on, Leg ride) {
    AppLog.info(_kLog, 'Backup from ${_rideOf(RideLock(on, ride))}');
    _catching = null;
    _catchFrom = _catchFromName = null;
    _lock = RideLock(on, ride);
    _rideLockedHere();
    _locks = JourneyLocks(
      stationKeys: _locks.stationKeys,
      rideKeys: {_lock!.key},
    );
    unawaited(_search());
  }

  /// Finds other ways to [ride] of [on], keeping the ride and the journey
  /// after it: for a train the rider must catch. From [from], called
  /// [fromName], when that is not where the search starts.
  void catchRide(
    Itinerary on,
    Leg ride, {
    PlannerPlace? from,
    String? fromName,
  }) {
    AppLog.info(
      _kLog,
      'Ways to catch ${_rideOf(RideLock(on, ride))}'
      '${from == null ? '' : ' from a start picked'}',
    );
    _lock = null;
    _catching = RideLock(on, ride);
    _rideLockedHere();
    _catchFrom = from;
    _catchFromName = from == null ? null : fromName;
    _locks = JourneyLocks(
      stationKeys: _locks.stationKeys,
      rideKeys: {_catching!.key},
      keepsAfter: true,
    );
    unawaited(_search());
  }

  void _rideLockedHere() => _lockedHere
    ..remove(_kRide)
    ..add(_kRide);

  void unlockRide() {
    AppLog.info(_kLog, 'Ride unlocked');
    _opening = null;
    _lockedHere.remove(_kRide);
    _lock = null;
    _catching = null;
    _catchFrom = _catchFromName = null;
    _locks = JourneyLocks(stationKeys: _locks.stationKeys);
    unawaited(_search());
  }

  /// Locks [station], as passed by the journey [on] where it was picked on
  /// one, or lets it go.
  void toggleStation(GraphStation station, {Itinerary? on}) {
    if (_stations.remove(station.key) == null) {
      _stations[station.key] = station;
      if (_viasOf(_searchNow()).stops.length > JourneyGraphService.maxVia) {
        _stations.remove(station.key);
        AppLog.info(_kLog, 'Station not kept: too many via stops');
        _problem = _kTooManyViaStops;
        _canRetry = false;
        notifyListeners();
        return;
      }
      _along = on;
      _lockedHere.add(station.key);
      AppLog.info(_kLog, 'Station kept (${_stations.length} kept)');
    } else {
      _lockedHere.remove(station.key);
      AppLog.info(_kLog, 'Station let go (${_stations.length} kept)');
    }
    _locks = _locks.toggleStation(station.key);
    unawaited(_search());
  }

  /// The last search again, as it was: after one that failed, or that
  /// left journeys out the planner could not check.
  void retry() {
    AppLog.info(_kLog, 'Searching again as it was');
    unawaited(_search(isRetry: true));
  }

  /// Drops every lock: back to the search from where the journey starts.
  void clear() {
    AppLog.info(_kLog, 'All locks cleared');
    _lock = null;
    _catching = null;
    _catchFrom = _catchFromName = null;
    _stations.clear();
    _along = null;
    _opening = null;
    _lockedHere.clear();
    _locks = const JourneyLocks();
    unawaited(_search());
  }

  /// Which ride a lock is on, for the log: its place in the journey and
  /// its mode, never its line or where it runs.
  static String _rideOf(RideLock lock) {
    final legs = lock.itinerary.legs;
    final rides = legs.where((leg) => leg.isRide).toList();
    final ride = lock.upTo;
    return 'ride ${rides.indexOf(ride) + 1} of ${rides.length} (${ride.mode})';
  }

  static const String _kTooManyViaStops =
      'Only ${JourneyGraphService.maxVia} via stops are possible. '
      'Remove one first.';

  /// The search for the locks as they are, or the page of it at [cursor].
  JourneyGraphSearch _searchNow({String? cursor}) {
    final from = _catching == null ? null : _catchFrom;
    return JourneyGraphSearch(
      query: from == null ? query() : query().startingAt(from),
      via: [..._stations.values],
      along: _along,
      lock: _lock,
      catchRide: _catching,
      pageCursor: cursor,
    );
  }

  /// The via stops [search] was given to go through by the rider's options.
  static List<ViaStopOption> _ownViasOf(JourneyGraphSearch search) =>
      (search.query.options ?? RoutingOptionsService.optionsListenable.value)
          .via;

  static OpenVias _viasOf(JourneyGraphSearch search) =>
      search.openVias(_ownViasOf(search));

  /// Why [search] may have found nothing: what is locked, and the via stops
  /// the rider searched with, which nothing on the screen names.
  static String _nothingFor(JourneyGraphSearch search) {
    final sent = _viasOf(search).stops;
    final own = _ownViasOf(search).where(sent.contains).length;
    return switch (own) {
      0 => 'Nothing found that keeps these locks.',
      1 => 'Nothing found that keeps these locks and your via stop.',
      _ => 'Nothing found that keeps these locks and your via stops.',
    };
  }

  /// [isRetry] with the locks as they were: what the last search found
  /// keeps them.
  Future<void> _search({bool isRetry = false}) async {
    final generation = ++_generation;
    if (!isRetry) _resultsKeepLocks = false;
    _problem = null;
    _canRetry = false;
    _earlier = _later = null;
    _loadingEarlier = _loadingLater = false;
    if (!isLocked) {
      _results = null;
      _searching = false;
      notifyListeners();
      return;
    }
    _searching = true;
    notifyListeners();
    AppLog.info(
      _kLog,
      'Searching again with ${_stations.length} station(s) kept',
    );
    try {
      final asked = _searchNow();
      final found = await search(asked);
      if (_disposed || generation != _generation) return;
      _searching = false;
      AppLog.info(
        _kLog,
        '${found.itineraries.length} journey(s) keep the locks, '
        '${found.unchecked} not checked, ${found.turnedDown} turned down',
      );
      if (found.itineraries.isNotEmpty) {
        _results = found.itineraries;
        _resultsCenter = 0;
        _resultsKeepLocks = true;
        _earlier = found.earlier;
        _later = found.later;
      }
      if (found.itineraries.isEmpty) {
        _problem = _nothingFor(asked);
      }
      _setLeftOut(found, shown: found.itineraries.length);
    } on TooManyViaStops {
      // A ride let go of may have passed one of them.
      AppLog.info(_kLog, 'Not searched: too many via stops');
      if (_disposed || generation != _generation) return;
      _searching = false;
      _problem = _kTooManyViaStops;
    } catch (e, stackTrace) {
      AppLog.error(
        _kLog,
        'Search with locks failed',
        error: e,
        stackTrace: stackTrace,
      );
      if (_disposed || generation != _generation) return;
      _searching = false;
      _problem = 'Could not search again. Check your connection.';
      _canRetry = true;
    }
    notifyListeners();
  }

  /// Adds the page of results before what is shown.
  Future<void> loadEarlier() => _loadPage(earlier: true);

  /// Adds the page of results after what is shown.
  Future<void> loadLater() => _loadPage(earlier: false);

  Future<void> _loadPage({required bool earlier}) async {
    final cursor = earlier ? _earlier : _later;
    final shown = _results;
    if (cursor == null || shown == null || _searching) return;
    if (earlier ? _loadingEarlier : _loadingLater) return;
    final generation = _generation;
    void loading(bool value) {
      if (earlier) {
        _loadingEarlier = value;
      } else {
        _loadingLater = value;
      }
    }

    loading(true);
    notifyListeners();
    try {
      final page = await search(_searchNow(cursor: cursor));
      // Locks changed meanwhile: this page belongs to a search now gone.
      if (_disposed || generation != _generation) return;
      if (earlier) {
        _results = [...page.itineraries, ..._results!];
        _resultsCenter += page.itineraries.length;
        _earlier = page.earlier;
      } else {
        _results = [..._results!, ...page.itineraries];
        _later = page.later;
      }
      _setLeftOut(page, shown: _results!.length);
    } catch (e, stackTrace) {
      AppLog.error(
        _kLog,
        'Loading a page with locks failed',
        error: e,
        stackTrace: stackTrace,
      );
      if (_disposed || generation != _generation) return;
      _problem = 'Could not load more. Check your connection.';
      _canRetry = true;
    }
    loading(false);
    notifyListeners();
  }

  /// Says so when journeys [page]'s search found are left out: without its
  /// change walk worked out, a journey joined in the app is not one to show.
  /// [shown] is how many there are to see.
  ///
  /// Searching again helps only with those the planner gave no answer for,
  /// so they come first; the rest it would turn down again.
  void _setLeftOut(JourneyGraphPage page, {required int shown}) {
    final unchecked = page.unchecked;
    if (unchecked > 0) {
      _canRetry = true;
      _problem = shown == 0
          ? 'Could not check the ways found.'
          : unchecked == 1
          ? 'Could not check 1 more way.'
          : 'Could not check $unchecked more ways.';
      return;
    }
    final turnedDown = page.turnedDown;
    // A page further on says nothing over an earlier one to try again.
    if (turnedDown == 0 || _canRetry) return;
    _problem = shown == 0
        ? 'No way found whose changes work.'
        : turnedDown == 1
        ? 'Left out 1 way whose changes don\'t work.'
        : 'Left out $turnedDown ways whose changes don\'t work.';
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
