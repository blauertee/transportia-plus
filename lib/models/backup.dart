import 'dart:convert';
import 'dart:typed_data';

import '../constants/prefs_keys.dart';
import 'backup_summary.dart';

/// Says what a file is before anything in it is trusted.
const String _kKind = 'transportia-backup';

/// The shape of the file. A change to it that an older build could not
/// read raises this, and [Backup.decode] refuses a higher one.
const int _kFormat = 1;

/// A backup file that is not one, or is damaged.
class BackupUnreadable implements Exception {
  const BackupUnreadable(this.reason);

  final String reason;

  @override
  String toString() => 'BackupUnreadable: $reason';
}

/// Everything the app keeps, as one file: each stored value with its type,
/// and the storage version that wrote them, so a restore can run them
/// through the migrations from there.
class Backup {
  const Backup({
    required this.storageVersion,
    required this.madeAt,
    required this.values,
  });

  /// The version whose storage [values] are, as its stamp names it.
  final String storageVersion;
  final DateTime madeAt;

  /// Stored key → value, each a String, bool, int, double or List<String>.
  final Map<String, Object> values;

  /// How many places and trips it holds, counted the same way for a file
  /// and for this phone, so the two can be set side by side.
  BackupSummary get summary => BackupSummary(
    savedPlaces: _length(PrefsKeys.favoritePlaces),
    savedTrips: _savedTrips,
    recentTrips:
        _length(PrefsKeys.recentTrips) +
        _length(PrefsKeys.savedPlacesSearch) +
        _length(PrefsKeys.savedPlacesTimetable),
    madeAt: madeAt,
    appVersion: storageVersion,
  );

  /// The trips the Saved tab lists. Every plan is stored as an entry of its
  /// own, and those of one trip share a group; a backup from before 1.0.5
  /// has no groups, so there each entry is a trip by its id. Read from the
  /// JSON as it is, since an older backup's trips may not parse until the
  /// migrations have run.
  int get _savedTrips => <Object>{
    for (final (i, plan) in _list(PrefsKeys.savedTrips).indexed)
      switch (plan) {
        {'group': final String group} => group,
        {'id': final String id} => id,
        _ => i,
      },
  }.length;

  int _length(String key) => _list(key).length;

  /// The JSON list kept under [key]; empty when there is none.
  List<dynamic> _list(String key) {
    final value = values[key];
    if (value is! String) return const [];
    try {
      final decoded = jsonDecode(value);
      return decoded is List ? decoded : const [];
    } on FormatException {
      return const [];
    }
  }

  Uint8List encode() => utf8.encode(
    const JsonEncoder.withIndent('  ').convert({
      'kind': _kKind,
      'format': _kFormat,
      'storageVersion': storageVersion,
      'madeAt': madeAt.toUtc().toIso8601String(),
      'values': {
        for (final MapEntry(:key, :value) in values.entries)
          key: {'type': _typeOf(value), 'value': value},
      },
    }),
  );

  /// Reads a file [encode] wrote. Throws [BackupUnreadable] for anything
  /// else, and for one written in a later format.
  static Backup decode(Uint8List bytes) {
    final Object? json;
    try {
      json = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const BackupUnreadable('not JSON');
    }
    if (json is! Map || json['kind'] != _kKind) {
      throw const BackupUnreadable('not a Transportia+ backup');
    }
    final format = json['format'];
    if (format is! int || format > _kFormat) {
      throw BackupUnreadable('format $format');
    }
    final version = json['storageVersion'];
    final madeAt = DateTime.tryParse('${json['madeAt']}');
    final values = json['values'];
    if (version is! String || madeAt == null || values is! Map) {
      throw const BackupUnreadable('missing its version, date or values');
    }
    return Backup(
      storageVersion: version,
      madeAt: madeAt,
      values: {
        for (final MapEntry(:key, :value) in values.entries)
          if (key is String) key: _valueOf(key, value),
      },
    );
  }

  static String _typeOf(Object value) => switch (value) {
    String() => 'string',
    bool() => 'bool',
    int() => 'int',
    double() => 'double',
    List<String>() => 'stringList',
    _ => throw ArgumentError.value(value, 'value', 'not storable'),
  };

  /// The value [entry] holds, of the type it names: JSON alone would read
  /// a stored 2.0 back as the int 2.
  static Object _valueOf(String key, Object? entry) {
    if (entry is! Map) throw BackupUnreadable('$key has no type');
    final value = entry['value'];
    final Object? typed = switch (entry['type']) {
      'string' => value is String ? value : null,
      'bool' => value is bool ? value : null,
      'int' => value is int ? value : null,
      'double' => value is num ? value.toDouble() : null,
      'stringList' =>
        value is List && value.every((item) => item is String)
            ? List<String>.from(value)
            : null,
      _ => null,
    };
    if (typed == null) throw BackupUnreadable('$key is not what it says');
    return typed;
  }
}
