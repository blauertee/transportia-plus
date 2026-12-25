import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/stored_value.dart';
import 'test_link.dart';

/// Changes to what is stored, as a test link's file holds them:
///
/// ```json
/// {"set": {"show_calories": true}, "remove": ["recent_trips"]}
/// ```
///
/// Neither the keys nor what they hold is checked against what the app
/// knows: broken values and an older version's storage are what this is
/// for. Only a type that cannot be stored is refused.
class StorageChange {
  const StorageChange({this.set = const {}, this.remove = const {}});

  /// Reads [bytes], gzipped or not. A number is stored as it is written:
  /// `1` as an int, `1.0` as a double.
  factory StorageChange.decode(List<int> bytes) {
    final isGzipped = bytes.length > 1 && bytes[0] == 0x1f && bytes[1] == 0x8b;
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(isGzipped ? gzip.decode(bytes) : bytes));
    } on FormatException catch (e) {
      throw TestLinkException('The file is not JSON: ${e.message}');
    }
    if (json is! Map<String, dynamic>) {
      throw const TestLinkException(
        'The file holds one object with "set" and "remove"',
      );
    }
    final unknown = json.keys.toSet().difference({'set', 'remove'});
    if (unknown.isNotEmpty) {
      throw TestLinkException(
        'Only "set" and "remove" go in the file, not ${unknown.join(', ')}',
      );
    }
    final set = json['set'] ?? const <String, dynamic>{};
    final remove = json['remove'] ?? const <dynamic>[];
    if (set is! Map<String, dynamic> || remove is! List) {
      throw const TestLinkException(
        '"set" is an object of keys and values, "remove" a list of keys',
      );
    }
    return StorageChange(
      set: {
        for (final MapEntry(:key, :value) in set.entries)
          key: _storable(key, value),
      },
      remove: {for (final key in remove) '$key'},
    );
  }

  final Map<String, Object> set;
  final Set<String> remove;

  static Object _storable(String key, Object? value) {
    final typed = value is List && value.every((item) => item is String)
        ? List<String>.from(value)
        : value;
    if (typed == null || !StoredValue.canStore(typed)) {
      throw TestLinkException(
        '"$key" cannot be stored: only text, numbers, true, false and lists '
        'of text can. JSON goes in as text',
      );
    }
    return typed;
  }
}

/// Reads and changes everything the app stores, for test links.
class TestStorage {
  const TestStorage._();

  /// Everything stored, in the form [StorageChange.decode] reads: a dump
  /// put back with [replace] leaves storage as it was.
  static Future<String> dump() async {
    final all = await SharedPreferencesAsync().getAll();
    final keys = all.keys.toList()..sort();
    return const JsonEncoder.withIndent('  ').convert({
      'set': {for (final key in keys) key: all[key]},
    });
  }

  /// Changes only the keys [change] names.
  static Future<void> patch(StorageChange change) async {
    final prefs = SharedPreferencesAsync();
    for (final MapEntry(:key, :value) in change.set.entries) {
      await prefs.setValue(key, value);
    }
    for (final key in change.remove) {
      await prefs.remove(key);
    }
  }

  /// Leaves exactly what [change] sets; nothing at all is a fresh install.
  static Future<void> replace(StorageChange change) async {
    final stored = await SharedPreferencesAsync().getKeys();
    await patch(
      StorageChange(
        set: change.set,
        remove: stored.difference(change.set.keys.toSet()),
      ),
    );
  }
}
