import 'package:shared_preferences/shared_preferences.dart';

/// Writes values whose type is only known when the app runs, as those read
/// from a file are.
extension StoredValue on SharedPreferencesAsync {
  /// Whether [value] is of a type that can be stored.
  static bool canStore(Object? value) => switch (value) {
    String() || bool() || int() || double() || List<String>() => true,
    _ => false,
  };

  /// Stores [value] under [key] as the type it is; does nothing with one
  /// [canStore] turns down.
  Future<void> setValue(String key, Object value) => switch (value) {
    String() => setString(key, value),
    bool() => setBool(key, value),
    int() => setInt(key, value),
    double() => setDouble(key, value),
    List<String>() => setStringList(key, value),
    _ => Future<void>.value(),
  };
}
