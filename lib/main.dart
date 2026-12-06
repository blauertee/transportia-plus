import 'package:flutter/widgets.dart';
import 'app.dart';
import 'migrations/storage_migrations.dart';
import 'providers/backend_provider.dart';
import 'services/log_level_service.dart';
import 'services/map_rendering_service.dart';
import 'utils/app_log.dart';
import 'utils/app_version.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Both before runApp: services read storage lazily on first use, and the
  // migration needs to know which build it is running as.
  await AppVersion.load();
  await StorageMigrations.run();
  await LogLevelService.instance.load();
  AppLog.info(
    'Startup',
    'Transportia+ ${AppVersion.current}, logging at ${AppLog.level.name}',
  );
  // Before the first map is built, which takes its rendering from it.
  await MapRenderingService.instance.load();
  // Before anything asks the server, so a rider on their own server is
  // never sent to the default one.
  final backend = await BackendProvider.load();
  runApp(Transportia(backend: backend));
}
