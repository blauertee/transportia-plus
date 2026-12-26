import 'package:flutter/foundation.dart';

/// Whether the app answers test links and writes its test status: only in
/// debug builds. A constant, so other builds leave the code out. Off on
/// the web, which has no files to exchange.
const bool kTestLinksEnabled = kDebugMode && !kIsWeb;

/// The scheme test links open through. Only the debug build's manifest
/// registers it.
const String kTestLinkScheme = 'transportia-test';

/// A test link that asks for something there is not.
class TestLinkException implements Exception {
  const TestLinkException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// What a test link asks the app to do. See `docs/test-links.md`.
@immutable
sealed class TestLink {
  const TestLink();

  /// Reads [uri]; throws [TestLinkException] saying what is wrong with it.
  static TestLink parse(Uri uri) {
    final query = uri.queryParameters;
    return switch (uri.host) {
      'status' => const ReportStatus(),
      'open' => OpenTestScreen([
        for (final segment in uri.pathSegments)
          if (segment.isNotEmpty) segment,
      ]),
      'search' => SearchJourneys._parse(query),
      'timetable' => OpenTimetable(_required(query, 'stop')),
      'connection' => OpenConnection(_required(query, 'trip')),
      'storage' => ChangeStorage._parse(uri.pathSegments.firstOrNull, query),
      final other => throw TestLinkException(
        'No test link "$other": use status, open, search, timetable, '
        'connection or storage',
      ),
    };
  }

  static String _required(Map<String, String> query, String name) {
    final value = query[name];
    if (value == null || value.isEmpty) {
      throw TestLinkException('The link needs "$name"');
    }
    return value;
  }

  static T _oneOf<T>(
    Map<String, String> query,
    String name,
    Map<String?, T> values,
  ) {
    final value = query[name];
    if (!values.containsKey(value)) {
      throw TestLinkException(
        '"$name" is one of ${values.keys.nonNulls.join(', ')}, not "$value"',
      );
    }
    return values[value] as T;
  }
}

/// Does nothing but bring the app forward and have it say where it is.
class ReportStatus extends TestLink {
  const ReportStatus();
}

/// A tab, or a screen by its place in the app: `settings/appearance`,
/// `trips/1/mesh`.
class OpenTestScreen extends TestLink {
  const OpenTestScreen(this.path);

  final List<String> path;
}

/// How `search` shows what it was asked for.
enum SearchShown { form, defaultView, list, mesh }

/// A search for journeys. An end is a place's name, `lat,lon` or `here`.
class SearchJourneys extends TestLink {
  const SearchJourneys({
    required this.from,
    required this.to,
    required this.shown,
    this.time,
    this.isArriveBy = false,
  });

  factory SearchJourneys._parse(Map<String, String> query) {
    final shown = TestLink._oneOf(query, 'view', const {
      null: SearchShown.defaultView,
      'form': SearchShown.form,
      'list': SearchShown.list,
      'mesh': SearchShown.mesh,
    });
    final time = query['time'];
    final parsedTime = time == null ? null : DateTime.tryParse(time);
    if (time != null && parsedTime == null) {
      throw TestLinkException('"$time" is not a time like 2026-05-04T09:30');
    }
    // The form may be opened with an end missing: it then asks for it.
    String? end(String name) => shown == SearchShown.form
        ? query[name]
        : TestLink._required(query, name);
    return SearchJourneys(
      from: end('from'),
      to: end('to'),
      shown: shown,
      time: parsedTime,
      isArriveBy: TestLink._oneOf(query, 'arrive', _flag),
    );
  }

  final String? from;
  final String? to;
  final SearchShown shown;

  /// Null for now.
  final DateTime? time;
  final bool isArriveBy;
}

/// The timetables tab with the stop called [stop] picked.
class OpenTimetable extends TestLink {
  const OpenTimetable(this.stop);

  final String stop;
}

/// One vehicle's run, by the server's id for it.
class OpenConnection extends TestLink {
  const OpenConnection(this.tripId);

  final String tripId;
}

enum StorageAction { dump, patch, replace }

/// Writes out what is stored, or changes it from a file.
class ChangeStorage extends TestLink {
  const ChangeStorage(
    this.action,
    this.file, {
    this.parts,
    this.restart = true,
  });

  factory ChangeStorage._parse(String? action, Map<String, String> query) {
    final parsed = StorageAction.values.asNameMap()[action];
    if (parsed == null) {
      throw TestLinkException(
        'storage/ takes dump, patch or replace, not "$action"',
      );
    }
    final file = query['file'] ?? 'storage.json';
    if (!_fileName.hasMatch(file)) {
      throw TestLinkException('"$file" is not a plain file name');
    }
    final parts = query['parts'];
    final count = parts == null ? null : int.tryParse(parts);
    if (parts != null && (count == null || count < 1)) {
      throw TestLinkException('"$parts" is not a number of parts');
    }
    return ChangeStorage(
      parsed,
      file,
      parts: count,
      restart:
          parsed != StorageAction.dump &&
          TestLink._oneOf(query, 'restart', {..._flag, null: true}),
    );
  }

  final StorageAction action;

  /// A name within the test folder, never a path out of it.
  final String file;

  /// How many files [file] was cut into, for where only small ones can be
  /// written: `file.1`, `file.2` and so on. Null when it is whole.
  final int? parts;

  /// The files to read, in order.
  List<String> get files => switch (parts) {
    null => [file],
    final count => [for (var i = 1; i <= count; i++) '$file.$i'],
  };

  /// Starts the app afresh afterwards. What it read from storage before is
  /// held in memory, and would otherwise show, and be written back.
  final bool restart;

  static final RegExp _fileName = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]*$');
}

const Map<String?, bool> _flag = {null: false, '0': false, '1': true};
