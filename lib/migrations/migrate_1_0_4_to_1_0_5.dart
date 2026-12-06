import 'package:shared_preferences/shared_preferences.dart';

/// Brings storage written by 1.0.4 up to what 1.0.5 expects.
///
/// 1.0.5 adds `log_level`, which 1.0.4 never wrote; absent means the build's
/// default, so nothing stored needs converting. The step exists so the
/// chain has a link for every released version.
class MigrateV104ToV105 {
  const MigrateV104ToV105._();

  /// The released version this migration reads storage from.
  static const String from = '1.0.4';

  static Future<void> run(SharedPreferencesAsync prefs) async {}
}
