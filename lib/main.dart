import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'app.dart';
import 'constants/prefs_keys.dart';
import 'migrations/storage_migrations.dart';
import 'providers/backend_provider.dart';
import 'services/location_service.dart';
import 'services/log_level_service.dart';
import 'services/map_rendering_service.dart';
import 'test_links/test_status.dart';
import 'utils/app_log.dart';
import 'utils/app_version.dart';

const String _kLog = 'Startup';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _logUncaughtErrors();
  final startup = Stopwatch()..start();
  // Both before runApp: services read storage lazily on first use, and the
  // migration needs to know which build it is running as.
  await AppVersion.load();
  final storedVersion = await _storageVersion();
  await StorageMigrations.run();
  await LogLevelService.instance.load();
  AppLog.info(
    _kLog,
    'Transportia+ ${AppVersion.current}, logging at ${AppLog.level.name}',
  );
  _logMigration(storedVersion, await _storageVersion());
  // Before the first map is built, which takes its rendering from it.
  await MapRenderingService.instance.load();
  // Before anything asks the server, so a rider on their own server is
  // never sent to the default one.
  final backend = await BackendProvider.load();
  AppLog.info(_kLog, 'Backend: ${backend.logSummary}');
  TestStatus.resume();
  AppLog.debug(_kLog, 'Ready to run in ${startup.elapsedMilliseconds} ms');
  runApp(Transportia(backend: backend));
  LocationService.logServiceChanges();
}

/// Errors nothing caught go to the log as errors: a rider's report is
/// often the only place they show up in a release build.
void _logUncaughtErrors() {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    AppLog.error(
      'Flutter',
      details.exceptionAsString(),
      stackTrace: details.stack,
    );
    // Debug builds also get Flutter's own report in the console.
    if (kDebugMode) previous?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stackTrace) {
    AppLog.error(
      'Uncaught',
      'Unhandled error',
      error: error,
      stackTrace: stackTrace,
    );
    return true;
  };
}

/// The stamp the migration reads, for the log only: null when there is
/// none or it cannot be read.
Future<String?> _storageVersion() async {
  try {
    return await SharedPreferencesAsync().getString(PrefsKeys.storageVersion);
  } catch (e, stackTrace) {
    AppLog.warning(
      _kLog,
      'Could not read the storage version',
      error: e,
      stackTrace: stackTrace,
    );
    return null;
  }
}

void _logMigration(String? before, String? after) {
  if (before == after) {
    AppLog.debug(_kLog, 'Storage at ${after ?? 'no version'}, no migration');
    return;
  }
  AppLog.info(
    _kLog,
    'Storage migrated from ${before ?? 'unstamped'} to ${after ?? 'unstamped'}',
  );
}
