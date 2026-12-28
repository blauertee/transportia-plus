import 'dart:async';
import 'dart:convert';

import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/prefs_keys.dart';
import '../environment.dart';
import '../models/device_calendar.dart';
import '../models/saved_trip.dart';
import '../providers/theme_provider.dart';
import '../utils/calendar_fingerprint.dart';
import '../utils/itinerary_calendar_event.dart';
import '../utils/trip_link.dart';
import 'calendar_bridge.dart';
import 'calendar_service.dart';
import 'saved_trips_service.dart';
import '../utils/app_log.dart';
import '../utils/log_caught.dart';

/// Events and calendars are logged by count; their names can say where the
/// rider goes and whose account it is.
const String _kLog = 'CalendarSync';

/// Stands for the app's own calendar in the picker while it does not exist
/// yet; picking it makes it. Calendar ids from Android are never negative.
const int kOwnCalendarPlaceholderId = -1;

/// The event the app wrote for one saved trip, and how it looked then.
///
/// Stored under the trip's group: one event per trip, for its Plan A.
class _Written {
  const _Written({
    required this.eventId,
    required this.calendarId,
    required this.fingerprint,
    this.plan,
  });

  factory _Written.fromJson(Map<String, dynamic> json) => _Written(
    eventId: json['event'] as int,
    calendarId: json['calendar'] as int,
    fingerprint: json['fingerprint'] as String,
    plan: json['plan'] as String?,
  );

  final int eventId;
  final int calendarId;
  final String fingerprint;

  /// The connection the event shows. Null for events written before trips
  /// had plans, which show the connection the group is named after.
  final String? plan;

  /// The id of the connection the event shows, [key] being what it is
  /// stored under.
  String planUnder(String key) => plan ?? key;

  /// This event, showing [plan].
  _Written showing(String plan) => _Written(
    eventId: eventId,
    calendarId: calendarId,
    fingerprint: fingerprint,
    plan: plan,
  );

  /// Whether this event shows [trip].
  bool shows(SavedTrip trip, String group) => planUnder(group) == trip.id;

  Map<String, Object> toJson() => {
    'event': eventId,
    'calendar': calendarId,
    'fingerprint': fingerprint,
    'plan': ?plan,
  };
}

/// Puts the trips the rider saves into a calendar, when they asked for it.
///
/// It only ever touches events it wrote itself, and only while they are
/// exactly as it wrote them: before renaming or deleting one it reads that
/// event back by id and compares it with the fingerprint taken when writing
/// it. An event the rider edited, moved or deleted is left alone for good.
/// It never searches a calendar.
///
/// Events hold the timetable, never live data, and live refreshes of a saved
/// trip never reach the calendar.
///
/// Every hook is a no-op while the setting is off or Android withholds the
/// permission, and none of them throws: a calendar that cannot be written
/// must never fail a save.
class CalendarSyncService {
  const CalendarSyncService._();

  /// The device's calendars. Replaced in tests.
  static CalendarBridge bridge = const MethodChannelCalendarBridge();

  /// Whether Android lets the app at the calendars right now. Replaced in
  /// tests.
  static Future<bool> Function() hasAccess = _systemHasAccess;

  static Future<bool> _systemHasAccess() async =>
      (await Permission.calendarFullAccess.status).isGranted;

  /// Tells this service about the rider's saved trips.
  static const SavedTripsListener listener = _CalendarSyncListener();

  /// Android only for now, like the one-off "Add to calendar".
  static bool get isSupported => CalendarService.isSupported;

  static const String ownCalendarName = Environment.appName;
  static final int _ownCalendarColor = ThemeProvider.defaultAccentColor
      .toARGB32();

  /// One calendar change at a time: a save and a rename arriving together
  /// must not both read the same list of written events and drop each
  /// other's change. Null while nothing runs, so a finished change is never
  /// waited on.
  static Future<void>? _running;

  static Future<T> _serial<T>(Future<T> Function() task) async {
    while (_running != null) {
      await _running;
    }
    final done = Completer<void>();
    _running = done.future;
    try {
      return await task();
    } finally {
      _running = null;
      done.complete();
    }
  }

  static SharedPreferencesAsync get _prefs => SharedPreferencesAsync();

  /// Whether the rider switched the setting on. It does nothing without the
  /// permission too.
  static Future<bool> isWanted() async =>
      await _prefs.getBool(PrefsKeys.calendarSyncWanted) ?? false;

  /// Where saved trips go now, or null while the setting is off or Android
  /// withholds the permission. The app's own calendar until another is
  /// chosen, or when the chosen one is gone; while it does not exist yet,
  /// [kOwnCalendarPlaceholderId] stands for it.
  static Future<DeviceCalendar?> currentCalendar() async {
    try {
      if (!await isWanted() || !await hasAccess()) return null;
      return await _serial(_current);
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'current calendar');
      return null;
    }
  }

  /// Switches the setting on, once the permission is granted, and adds the
  /// upcoming trips among [savedTrips] straight away: whoever turns this on
  /// wants to see their trips. Says where they went.
  static Future<DeviceCalendar> enable(
    List<SavedTrip> savedTrips, {
    DateTime? now,
  }) async {
    await _prefs.setBool(PrefsKeys.calendarSyncWanted, true);
    AppLog.info(_kLog, 'Calendar sync on; ${savedTrips.length} saved trip(s)');
    return _serial(() async {
      final at = now ?? DateTime.now();
      final written = await _readWritten();
      var added = 0;
      try {
        for (final main in _upcomingMains(savedTrips, at)) {
          if (written.containsKey(main.group)) continue;
          written[main.group] = await _write(main);
          added++;
        }
      } finally {
        AppLog.info(_kLog, 'Added $added event(s)');
        await _writeWritten(written);
      }
      return _current();
    });
  }

  /// The Plan A's among [savedTrips] that are not over [at].
  static Iterable<SavedTrip> _upcomingMains(
    List<SavedTrip> savedTrips,
    DateTime at,
  ) => savedTrips.where(
    (trip) => trip.isMainPlan && trip.arrivalTime.isAfter(at),
  );

  /// Switches the setting off. With [remove], the events added to the
  /// current calendar go too: the app's own calendar is deleted whole, since
  /// it is the app's; in any other, each event is checked before it is
  /// removed. Events anywhere else are left where they are. Either way the
  /// app stops looking after them.
  static Future<void> disable({required bool remove}) => _serial(() async {
    AppLog.info(
      _kLog,
      'Calendar sync off${remove ? ', removing its events' : ''}',
    );
    final prefs = _prefs;
    try {
      if (remove) {
        final current = await _current();
        if (current.isOwn) {
          await _deleteOwnCalendar();
        } else {
          final written = await _readWritten();
          for (final entry in written.values) {
            if (entry.calendarId != current.id) continue;
            if (!await _isUntouched(entry)) continue;
            await bridge.deleteEvent(entry.eventId);
          }
        }
      }
    } catch (e, stackTrace) {
      // Whatever could not be removed stays; the setting still goes off.
      logCaught(e, stackTrace, name: _kLog, context: 'removing events');
    } finally {
      await prefs.remove(PrefsKeys.calendarSyncEvents);
      await prefs.setBool(PrefsKeys.calendarSyncWanted, false);
    }
  });

  /// The calendars saved trips can go to, the app's own first. While it
  /// does not exist it is offered as [kOwnCalendarPlaceholderId].
  static Future<List<DeviceCalendar>> calendars() async {
    final ownId = await _prefs.getInt(PrefsKeys.calendarSyncOwnCalendar);
    final listed = await bridge.listCalendars();
    final calendars = [for (final c in listed) c.id == ownId ? c.asOwn : c];
    if (calendars.any((c) => c.isOwn)) return calendars;
    return [_ownPlaceholder, ...calendars];
  }

  static DeviceCalendar get _ownPlaceholder => DeviceCalendar(
    id: kOwnCalendarPlaceholderId,
    name: ownCalendarName,
    accountName: ownCalendarName,
    accountType: kLocalCalendarAccountType,
    color: _ownCalendarColor,
    isOwn: true,
  );

  /// Sends saved trips to [calendar] from now on, and takes the upcoming
  /// ones among [savedTrips] along: each untouched event moves over, and a
  /// trip without one gets one. Past trips stay where they are, and so does
  /// an event the rider edited, which the app then forgets.
  ///
  /// The app's own calendar, left holding nothing the app looks after and
  /// nothing the rider changed, is deleted. Returns where trips go now.
  static Future<DeviceCalendar> choose(
    DeviceCalendar calendar, {
    required List<SavedTrip> savedTrips,
    DateTime? now,
  }) => _serial(() async {
    final prefs = _prefs;
    final ownId = await prefs.getInt(PrefsKeys.calendarSyncOwnCalendar);
    if (calendar.isOwn) {
      await prefs.remove(PrefsKeys.calendarSyncCalendar);
    } else {
      await prefs.setInt(PrefsKeys.calendarSyncCalendar, calendar.id);
    }
    final targetId = calendar.isOwn ? ownId : calendar.id;

    final at = now ?? DateTime.now();
    final written = await _readWritten();
    var riderKeptOne = false;
    try {
      for (final main in _upcomingMains(savedTrips, at)) {
        final entry = written[main.group];
        if (entry != null) {
          if (entry.calendarId == targetId) continue;
          written.remove(main.group);
          if (!await _isUntouched(entry)) {
            if (entry.calendarId == ownId) riderKeptOne = true;
            continue;
          }
          await bridge.deleteEvent(entry.eventId);
        }
        written[main.group] = await _write(main);
      }
    } finally {
      await _writeWritten(written);
    }

    final ownIsEmpty = !written.values.any((w) => w.calendarId == ownId);
    if (!calendar.isOwn && ownId != null && ownIsEmpty && !riderKeptOne) {
      await _deleteOwnCalendar();
    }
    return _current();
  });

  /// How many events the app looks after in [calendarId].
  static Future<int> countIn(int calendarId) async {
    final written = await _readWritten();
    return written.values.where((w) => w.calendarId == calendarId).length;
  }

  /// Keeps a trip's event on its Plan A [main]: adds one for a new trip,
  /// and moves an untouched one to a new Plan A. An event already showing
  /// [main] stays as first written: saving again does not re-plan it. An
  /// event the rider edited is theirs; the app forgets it and writes none.
  static Future<void> onMainChanged(SavedTrip main) => _quietly(() async {
    final written = await _readWritten();
    final entry = written[main.group];
    if (entry != null) {
      if (entry.shows(main, main.group)) return;
      written.remove(main.group);
      if (!await _isUntouched(entry)) {
        await _writeWritten(written);
        return;
      }
      await bridge.deleteEvent(entry.eventId);
    }
    written[main.group] = await _write(main);
    await _writeWritten(written);
    AppLog.info(_kLog, 'Event added for a saved trip');
  });

  /// Gives a renamed trip's event the new name, if the event is untouched.
  /// [trip] is the trip's Plan A.
  static Future<void> onRenamed(SavedTrip trip) => _quietly(() async {
    final written = await _readWritten();
    final entry = written[trip.group];
    if (entry == null) return;

    final event = await _untouchedEvent(entry);
    if (event == null) {
      written.remove(trip.group);
      await _writeWritten(written);
      return;
    }

    final fallback = savedTripAsCalendarEvent(trip).title;
    final title = savedTripEventTitle(trip, fallback: fallback);
    if (title == event.title) return;
    await bridge.updateEventTitle(entry.eventId, title);
    written[trip.group] = _Written(
      eventId: entry.eventId,
      calendarId: entry.calendarId,
      plan: entry.plan,
      fingerprint: calendarEventFingerprint(
        title: title,
        description: event.description,
        startMillis: event.startMillis,
        endMillis: event.endMillis,
      ),
    );
    await _writeWritten(written);
  });

  /// Deletes a removed trip's event, if the event is untouched. [group] is
  /// the trip's [SavedTrip.group].
  static Future<void> onRemoved(String group) => _quietly(() async {
    final written = await _readWritten();
    final entry = written.remove(group);
    if (entry == null) return;
    if (await _isUntouched(entry)) {
      await bridge.deleteEvent(entry.eventId);
    }
    await _writeWritten(written);
  });

  /// Stops looking after the events of trips the app cleared from the list
  /// once they were long past. The events stay: they are history now.
  static Future<void> forget(Iterable<String> groups) => _quietly(() async {
    final written = await _readWritten();
    final before = written.length;
    written.removeWhere((group, _) => groups.contains(group));
    if (written.length != before) await _writeWritten(written);
  });

  /// Brings the events the app looks after back to one per trip, for its
  /// Plan A, under the trip's group.
  ///
  /// Anything else is a leftover: an event for each plan of a trip, or one
  /// whose trip or Plan A changed while Android withheld the permission. A
  /// leftover showing a Plan A whose trip has no event becomes that trip's.
  /// Any other is deleted if untouched and forgotten if not, as
  /// [onMainChanged] and [onRemoved] do, and a trip left without its event
  /// that way gets one for its Plan A.
  ///
  /// A leftover that ended before [keepEndedBefore] is history: it stays and
  /// is forgotten, as in [forget]. Pruning only names a trip's group, so
  /// this is what tells the events of a pruned trip's other plans from
  /// those of a trip the rider removed.
  ///
  /// [readTrips] gives every saved trip, or null when some cannot be read:
  /// then nothing is done, since a trip that is only unreadable would pass
  /// for a removed one. It is asked only when there are events to check.
  static Future<void> tidy({
    required Future<List<SavedTrip>?> Function() readTrips,
    required DateTime keepEndedBefore,
  }) => _quietly(() async {
    // Before the trips: a trip is stored before its event is written, so
    // every event read here has its trip among those read next.
    final written = await _readWritten();
    if (written.isEmpty) return;
    final trips = await readTrips();
    if (trips == null) return;

    final mains = {
      for (final trip in trips)
        if (trip.isMainPlan) trip.group: trip,
    };
    final leftovers = <String, _Written>{
      for (final MapEntry(:key, :value) in written.entries)
        if (value.planUnder(key) != mains[key]?.id) key: value,
    };
    if (leftovers.isEmpty) return;

    // Each leftover that shows the Plan A of a trip without an event.
    final groupOfMain = {
      for (final MapEntry(key: group, value: main) in mains.entries)
        if (!written.containsKey(group) || leftovers.containsKey(group))
          main.id: group,
    };
    final kept = <String, _Written>{};
    for (final key in leftovers.keys.toList()) {
      final plan = leftovers[key]!.planUnder(key);
      final group = groupOfMain.remove(plan);
      if (group == null) continue;
      kept[group] = leftovers.remove(key)!.showing(plan);
    }

    var deleted = 0, forgotten = 0, rewritten = 0;
    try {
      for (final MapEntry(:key, value: entry) in leftovers.entries) {
        final event = await _untouchedEvent(entry);
        if (event == null ||
            event.endMillis < keepEndedBefore.millisecondsSinceEpoch) {
          written.remove(key);
          forgotten++;
          continue;
        }
        await bridge.deleteEvent(entry.eventId);
        written.remove(key);
        deleted++;
        final main = mains[key];
        if (main == null || kept.containsKey(key)) continue;
        written[key] = await _write(main);
        rewritten++;
      }
      // Last, once no leftover is under a key one of these moves to.
      final eventIds = {for (final entry in kept.values) entry.eventId};
      written
        ..removeWhere((_, entry) => eventIds.contains(entry.eventId))
        ..addAll(kept);
    } finally {
      await _writeWritten(written);
      AppLog.info(
        _kLog,
        'Tidied up leftover events: $deleted deleted, $forgotten forgotten, '
        '${kept.length} put under their trip, $rewritten written for Plan A',
      );
    }
  });

  /// Runs [task] in turn, only while the setting is on and permitted, and
  /// swallows anything it throws.
  static Future<void> _quietly(Future<void> Function() task) =>
      _serial(() async {
        try {
          if (!await isWanted() || !await hasAccess()) return;
          await task();
        } catch (e, stackTrace) {
          // A calendar that cannot be written must never fail a save; the trip
          // just goes without an event.
          logCaught(e, stackTrace, name: _kLog, context: 'writing an event');
        }
      });

  /// Where trips go: the chosen calendar while it exists, else the app's
  /// own, or [kOwnCalendarPlaceholderId] while that does not exist yet.
  static Future<DeviceCalendar> _current() async {
    final prefs = _prefs;
    final chosenId = await prefs.getInt(PrefsKeys.calendarSyncCalendar);
    final ownId = await prefs.getInt(PrefsKeys.calendarSyncOwnCalendar);
    if (chosenId != null && chosenId != ownId) {
      final chosen = await bridge.readCalendar(chosenId);
      if (chosen != null) return chosen;
    }
    if (ownId != null) {
      final own = await bridge.readCalendar(ownId);
      if (own != null) return own.asOwn;
    }
    return _ownPlaceholder;
  }

  /// Writes [trip]'s event where trips go, making the app's own calendar
  /// first if that is where and it does not exist yet: it is only made once
  /// there is a trip to put in it.
  static Future<_Written> _write(SavedTrip trip) async {
    var calendar = await _current();
    if (calendar.id == kOwnCalendarPlaceholderId) {
      calendar = await _ensureOwnCalendar();
    }
    final event = savedTripAsCalendarEvent(trip, link: _linkFor(trip));
    final eventId = await bridge.insertEvent(
      calendarId: calendar.id,
      title: event.title,
      description: event.description,
      location: event.location,
      start: event.start,
      end: event.end,
      startTz: event.startTz,
      endTz: event.endTz,
    );
    return _Written(
      eventId: eventId,
      calendarId: calendar.id,
      plan: trip.id,
      fingerprint: calendarEventFingerprint(
        title: event.title,
        description: event.description,
        startMillis: event.start.millisecondsSinceEpoch,
        endMillis: event.end.millisecondsSinceEpoch,
      ),
    );
  }

  static Future<DeviceCalendar> _ensureOwnCalendar() async {
    final prefs = _prefs;
    final ownId = await prefs.getInt(PrefsKeys.calendarSyncOwnCalendar);
    if (ownId != null) {
      final own = await bridge.readCalendar(ownId);
      if (own != null) return own.asOwn;
    }
    final id = await bridge.createOwnCalendar(
      name: ownCalendarName,
      color: _ownCalendarColor,
    );
    await prefs.setInt(PrefsKeys.calendarSyncOwnCalendar, id);
    final made = await bridge.readCalendar(id);
    if (made != null) return made.asOwn;
    return DeviceCalendar(
      id: id,
      name: ownCalendarName,
      accountName: ownCalendarName,
      accountType: kLocalCalendarAccountType,
      color: _ownCalendarColor,
      isOwn: true,
    );
  }

  static Future<void> _deleteOwnCalendar() async {
    final prefs = _prefs;
    final ownId = await prefs.getInt(PrefsKeys.calendarSyncOwnCalendar);
    if (ownId == null) return;
    await bridge.deleteOwnCalendar(ownId);
    await prefs.remove(PrefsKeys.calendarSyncOwnCalendar);
    if (await prefs.getInt(PrefsKeys.calendarSyncCalendar) == ownId) {
      await prefs.remove(PrefsKeys.calendarSyncCalendar);
    }
    final written = await _readWritten();
    written.removeWhere((_, w) => w.calendarId == ownId);
    await _writeWritten(written);
  }

  static Uri? _linkFor(SavedTrip trip) {
    final id = trip.itinerary.id;
    if (id == null || id.isEmpty) return null;
    return TripLink(
      itineraryId: id,
      host: Environment.transitousHost,
    ).shareLink;
  }

  static Future<bool> _isUntouched(_Written entry) async =>
      await _untouchedEvent(entry) != null;

  /// The event [entry] points at, if it is still exactly as the app wrote
  /// it: there, not deleted, in the same calendar, and matching the
  /// fingerprint.
  static Future<CalendarEventRecord?> _untouchedEvent(_Written entry) async {
    final event = await bridge.readEvent(entry.eventId);
    if (event == null || event.isDeleted) return null;
    if (event.calendarId != entry.calendarId) return null;
    final fingerprint = calendarEventFingerprint(
      title: event.title,
      description: event.description,
      startMillis: event.startMillis,
      endMillis: event.endMillis,
    );
    return fingerprint == entry.fingerprint ? event : null;
  }

  static Future<Map<String, _Written>> _readWritten() async {
    final encoded = await _prefs.getString(PrefsKeys.calendarSyncEvents);
    if (encoded == null || encoded.isEmpty) return {};
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! Map<String, dynamic>) return {};
      final written = <String, _Written>{};
      for (final MapEntry(:key, :value) in decoded.entries) {
        if (value is! Map<String, dynamic>) continue;
        try {
          written[key] = _Written.fromJson(value);
        } catch (e, stackTrace) {
          logCaught(e, stackTrace, name: _kLog, context: 'a written entry');
          continue;
        }
      }
      return written;
    } catch (e, stackTrace) {
      logCaught(e, stackTrace, name: _kLog, context: 'written events');
      return {};
    }
  }

  static Future<void> _writeWritten(Map<String, _Written> written) =>
      _prefs.setString(
        PrefsKeys.calendarSyncEvents,
        jsonEncode({
          for (final MapEntry(:key, :value) in written.entries)
            key: value.toJson(),
        }),
      );
}

class _CalendarSyncListener implements SavedTripsListener {
  const _CalendarSyncListener();

  @override
  void mainChanged(SavedTrip main) =>
      unawaited(CalendarSyncService.onMainChanged(main));

  @override
  void renamed(SavedTrip main) =>
      unawaited(CalendarSyncService.onRenamed(main));

  @override
  void removed(String group) => unawaited(CalendarSyncService.onRemoved(group));

  @override
  void pruned(List<String> groups) =>
      unawaited(CalendarSyncService.forget(groups));
}
