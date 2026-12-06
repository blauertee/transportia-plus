import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart' hide ServiceStatus;
import '../constants/prefs_keys.dart';
import '../utils/app_log.dart';
import '../utils/location_fix_log.dart';

/// Fixes are logged by accuracy and age only: never where they are.
const String _kLog = 'Location';

/// The position stream logs a fix at most this often; it can deliver one
/// every few metres on a moving train.
const Duration _kFixLogInterval = Duration(seconds: 30);

class LocationService {
  static const _kLastLatKey = PrefsKeys.lastGpsLat;
  static const _kLastLngKey = PrefsKeys.lastGpsLng;
  static Future<bool>? _pendingPermissionRequest;

  /// What was last logged, so a state is logged when it changes rather
  /// than every time a screen asks.
  static PermissionStatus? _loggedPermission;
  static bool? _loggedServiceEnabled;

  static Future<bool> hasPermission() async {
    final status = await Permission.locationWhenInUse.status;
    _logPermission(status);
    return status.isGranted;
  }

  static Future<bool> ensurePermission() async {
    final status = await Permission.locationWhenInUse.status;
    _logPermission(status);
    if (status.isGranted) return true;
    final pending = _pendingPermissionRequest;
    if (pending != null) return pending;
    AppLog.info(_kLog, 'Asking for location permission');
    final request = Permission.locationWhenInUse
        .request()
        .then((result) {
          _logPermission(result);
          return result.isGranted;
        })
        .catchError((Object e, StackTrace stackTrace) {
          AppLog.warning(
            _kLog,
            'Permission request failed; treated as denied',
            error: e,
            stackTrace: stackTrace,
          );
          return false;
        });
    _pendingPermissionRequest = request;
    final granted = await request;
    _pendingPermissionRequest = null;
    return granted;
  }

  static void _logPermission(PermissionStatus status) {
    if (status == _loggedPermission) return;
    _loggedPermission = status;
    AppLog.info(_kLog, 'Permission: ${status.name}');
  }

  /// Whether the phone's location is switched on.
  static Future<bool> isServiceEnabled() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    _logServiceEnabled(enabled);
    return enabled;
  }

  static void _logServiceEnabled(bool enabled) {
    if (enabled == _loggedServiceEnabled) return;
    _loggedServiceEnabled = enabled;
    AppLog.info(_kLog, 'Location service ${enabled ? 'on' : 'off'}');
  }

  /// Logs the phone's location being switched on and off for as long as
  /// the app runs. Android only; elsewhere there is nothing to listen to.
  static void logServiceChanges() {
    try {
      Geolocator.getServiceStatusStream().listen(
        (status) => _logServiceEnabled(status == ServiceStatus.enabled),
        onError: (Object e, StackTrace stackTrace) => AppLog.debug(
          _kLog,
          'No service status to follow',
          error: e,
          stackTrace: stackTrace,
        ),
      );
    } catch (e, stackTrace) {
      AppLog.debug(
        _kLog,
        'No service status to follow',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }

  static Stream<Position> positionStream({
    LocationAccuracy accuracy = LocationAccuracy.high,
    int distanceFilter = 10,
  }) {
    AppLog.info(
      _kLog,
      'Following position: ${accuracy.name}, every $distanceFilter m',
    );
    DateTime? lastLogged;
    return Geolocator.getPositionStream(
      locationSettings: LocationSettings(
        accuracy: accuracy,
        distanceFilter: distanceFilter,
      ),
    ).transform(
      StreamTransformer.fromHandlers(
        handleData: (position, sink) {
          final now = DateTime.now();
          if (lastLogged == null ||
              now.difference(lastLogged!) >= _kFixLogInterval) {
            final first = lastLogged == null;
            lastLogged = now;
            final line = _fixLine(position, now);
            if (first) {
              AppLog.info(_kLog, 'First fix: $line');
            } else {
              AppLog.debug(_kLog, 'Fix: $line');
            }
          }
          sink.add(position);
        },
        handleError: (error, stackTrace, sink) {
          AppLog.warning(
            _kLog,
            'Position stream failed',
            error: error,
            stackTrace: stackTrace,
          );
          sink.addError(error, stackTrace);
        },
      ),
    );
  }

  static Future<Position?> lastKnownPosition() async {
    try {
      final position = await Geolocator.getLastKnownPosition();
      AppLog.debug(
        _kLog,
        position == null
            ? 'No last known position'
            : 'Last known position: ${_fixLine(position, DateTime.now())}',
      );
      return position;
    } catch (e, stackTrace) {
      AppLog.warning(
        _kLog,
        'Last known position failed',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  static Future<Position> currentPosition({
    LocationAccuracy accuracy = LocationAccuracy.best,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(accuracy: accuracy),
      );
      AppLog.debug(
        _kLog,
        'Current position (${accuracy.name}) in '
        '${stopwatch.elapsedMilliseconds} ms: '
        '${_fixLine(position, DateTime.now())}',
      );
      return position;
    } catch (e, stackTrace) {
      AppLog.warning(
        _kLog,
        'Current position failed after ${stopwatch.elapsedMilliseconds} ms',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  static String _fixLine(Position position, DateTime now) => locationFixLogLine(
    accuracyMetres: position.accuracy,
    timestamp: position.timestamp,
    now: now,
  );

  static Future<void> saveLastLatLng(LatLng v) async {
    final prefs = SharedPreferencesAsync();
    await prefs.setDouble(_kLastLatKey, v.latitude);
    await prefs.setDouble(_kLastLngKey, v.longitude);
  }

  static Future<LatLng?> loadLastLatLng() async {
    final prefs = SharedPreferencesAsync();
    final lat = await prefs.getDouble(_kLastLatKey);
    final lng = await prefs.getDouble(_kLastLngKey);
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }
}
