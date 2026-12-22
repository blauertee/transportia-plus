import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/itinerary.dart';
import '../models/planner_place.dart';
import '../services/journey_graph_service.dart';
import '../utils/journey_graph.dart';
import '../utils/app_log.dart';

const String _kLog = 'JourneyLocks';

/// What is locked on a results screen, and what the searches those locks
/// started found. Shared by the screen's list and graph, so both show the
/// same journeys and a lock set in one holds in the other.
///
/// A locked station is a via stop. A locked ride fixes the journey up to
/// where it gets off, and the results become what goes on from there. Each
/// change of locks searches again and replaces what the last search found;
/// with nothing locked the screen's own results stand.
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
      AppLog.info(_kLog, 'Opened as a backup from ${_rideOf(initialLock)}');
      _lock = initialLock;
      _locks = JourneyLocks(rideKeys: {initialLock.key});
    } else if (initialCatch != null) {
      AppLog.info(_kLog, 'Opened catching ${_rideOf(initialCatch)}');
      _catching = initialCatch;
      _locks = JourneyLocks(rideKeys: {initialCatch.key}, keepsAfter: true);
    } else {
      return;
    }
    // Until the search answers, the fixed journey on its own.
    _results = [(initialLock ?? initialCatch)!.itinerary];
    unawaited(_search());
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

  /// What the latest search found; null with nothing locked, when the
  /// screen's own results are the ones to show.
  List<Itinerary>? _results;
  List<Itinerary>? get results => _results;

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
    _catchFrom = from;
    _catchFromName = from == null ? null : fromName;
    _locks = JourneyLocks(
      stationKeys: _locks.stationKeys,
      rideKeys: {_catching!.key},
      keepsAfter: true,
    );
    unawaited(_search());
  }

  void unlockRide() {
    AppLog.info(_kLog, 'Ride unlocked');
    _lock = null;
    _catching = null;
    _catchFrom = _catchFromName = null;
    _locks = JourneyLocks(stationKeys: _locks.stationKeys);
    unawaited(_search());
  }

  void toggleStation(GraphStation station) {
    if (_stations.remove(station.key) == null) {
      final passed = _lock?.passes(station.key) ?? false;
      if (!passed && _via.length >= JourneyGraphService.maxVia) {
        AppLog.info(_kLog, 'Station not kept: ${_via.length} already');
        _problem =
            'At most ${JourneyGraphService.maxVia} stations can be locked.';
        _canRetry = false;
        notifyListeners();
        return;
      }
      _stations[station.key] = station;
      AppLog.info(_kLog, 'Station kept (${_stations.length} kept)');
    } else {
      AppLog.info(_kLog, 'Station let go (${_stations.length} kept)');
    }
    _locks = _locks.toggleStation(station.key);
    unawaited(_search());
  }

  /// The last search again, as it was: after one that failed, or that
  /// left journeys out the planner could not check.
  void retry() {
    AppLog.info(_kLog, 'Searching again as it was');
    unawaited(_search());
  }

  /// Drops every lock: back to the search from where the journey starts.
  void clear() {
    AppLog.info(_kLog, 'All locks cleared');
    _lock = null;
    _catching = null;
    _catchFrom = _catchFromName = null;
    _stations.clear();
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

  /// Locked stations the fixed part does not already pass, as via stops.
  List<GraphStation> get _via => [
    for (final station in _stations.values)
      if (!(_lock?.passes(station.key) ?? false)) station,
  ];

  Future<void> _search() async {
    final generation = ++_generation;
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
    AppLog.info(_kLog, 'Searching again with ${_via.length} station(s) kept');
    try {
      final from = _catching == null ? null : _catchFrom;
      final found = await search(
        JourneyGraphSearch(
          query: from == null ? query() : query().startingAt(from),
          via: _via,
          lock: _lock,
          catchRide: _catching,
        ),
      );
      if (_disposed || generation != _generation) return;
      _searching = false;
      AppLog.info(
        _kLog,
        '${found.itineraries.length} journey(s) keep the locks, '
        '${found.unchecked} not checked, ${found.turnedDown} turned down',
      );
      if (found.itineraries.isNotEmpty) {
        _results = found.itineraries;
        _earlier = found.earlier;
        _later = found.later;
      }
      if (found.itineraries.isEmpty) {
        _problem = 'Nothing found that keeps these locks.';
      }
      _setLeftOut(found, shown: found.itineraries.length);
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
      final page = await search(
        JourneyGraphSearch(
          query: query(),
          via: _via,
          lock: _lock,
          pageCursor: cursor,
        ),
      );
      // Locks changed meanwhile: this page belongs to a search now gone.
      if (_disposed || generation != _generation) return;
      if (earlier) {
        _results = [...page.itineraries, ..._results!];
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
