import 'package:flutter/foundation.dart';

import '../api/endpoints/map_endpoint.dart';
import '../models/transitous/server_config.dart';
import '../utils/app_log.dart';

/// What the connected server supports, fetched once and cached.
///
/// The routing options need this: a server without elevation data or street
/// routing cannot honour those options, and the budget controls should not
/// offer values the server will silently clamp. Until the fetch lands, and if
/// it fails, [ServerConfig.fallback] keeps the UI usable with Transitous's
/// published limits.
class ServerCapabilitiesService {
  const ServerCapabilitiesService._();

  /// Current capabilities. Rebuild anything that reads limits when this
  /// changes.
  static final ValueNotifier<ServerConfig> capabilities =
      ValueNotifier<ServerConfig>(ServerConfig.fallback);

  static Future<void>? _inFlight;
  static bool _loaded = false;

  /// Moved on whenever the cache is dropped, so a load started before can
  /// tell that its answer is from the server the app has since left.
  static int _generation = 0;

  /// True once a real answer has replaced the fallback.
  static bool get isLoaded => _loaded;

  /// Fetches the capabilities unless they are already loaded.
  ///
  /// Concurrent callers share one request.
  static Future<ServerConfig> ensureLoaded() async {
    if (_loaded) return capabilities.value;
    await (_inFlight ??= _load());
    return capabilities.value;
  }

  /// Fetches again even if already loaded, e.g. after the user points the app
  /// at a different backend.
  static Future<ServerConfig> refresh() async {
    _forget();
    return ensureLoaded();
  }

  /// Drops the cache without fetching. Used when the host changes, so the
  /// next read reflects the new server rather than the old one.
  static void invalidate() {
    _forget();
    capabilities.value = ServerConfig.fallback;
  }

  static void _forget() {
    _generation++;
    _loaded = false;
    _inFlight = null;
  }

  static Future<void> _load() async {
    final generation = _generation;
    // A load the cache was dropped under still runs to the end. It must not
    // write the old server's limits, nor clear the load that replaced it.
    bool isCurrent() => generation == _generation;
    try {
      final initial = await MapEndpoint.initial();
      if (!isCurrent()) return;
      final config = initial.serverConfig;
      capabilities.value = config;
      _loaded = true;
      AppLog.info(
        'ServerCapabilitiesService',
        'MOTIS ${config.motisVersion}; elevation ${config.hasElevation}, '
            'routed transfers ${config.hasRoutedTransfers}, '
            'street routing ${config.hasStreetRouting}, '
            'max pre/post transit ${config.maxPrePostTransitTime.inMinutes} min, '
            'max direct ${config.maxDirectTime.inMinutes} min',
      );
    } catch (e) {
      // Keeping the fallback is better than blocking the settings screen; the
      // server enforces its own limits regardless of what we offer.
      AppLog.warning(
        'ServerCapabilitiesService',
        'Could not read server capabilities, using defaults',
        error: e,
      );
    } finally {
      if (isCurrent()) _inFlight = null;
    }
  }
}
