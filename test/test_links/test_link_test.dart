import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/test_links/test_link.dart';

TestLink _parse(String link) =>
    TestLink.parse(Uri.parse('$kTestLinkScheme://$link'));

Matcher _failsWith(String words) => throwsA(
  isA<TestLinkException>().having((e) => e.message, 'message', contains(words)),
);

void main() {
  test('a screen is its path, however the slashes fall', () {
    for (final link in ['open/trips/1/mesh', 'open/trips/1/mesh/']) {
      expect((_parse(link) as OpenTestScreen).path, ['trips', '1', 'mesh']);
    }
    expect((_parse('open') as OpenTestScreen).path, isEmpty);
  });

  test('a search leaves now, in the rider\'s own view, unless told', () {
    final link = _parse('search?from=here&to=52.52,13.41') as SearchJourneys;
    expect(link.from, 'here');
    expect(link.to, '52.52,13.41');
    expect(link.shown, SearchShown.defaultView);
    expect(link.time, isNull);
    expect(link.isArriveBy, isFalse);
  });

  test('a search takes a view, a time and arriving by it', () {
    final link =
        _parse('search?from=A&to=B&view=mesh&time=2026-05-04T09:30&arrive=1')
            as SearchJourneys;
    expect(link.shown, SearchShown.mesh);
    expect(link.time, DateTime(2026, 5, 4, 9, 30));
    expect(link.isArriveBy, isTrue);
  });

  test('only the form may be opened with an end missing', () {
    expect(() => _parse('search?to=B'), _failsWith('"from"'));
    final form = _parse('search?to=B&view=form') as SearchJourneys;
    expect(form.from, isNull);
    expect(form.to, 'B');
  });

  test('storage is written with a restart, and dumped without', () {
    final patch = _parse('storage/patch?file=a.json') as ChangeStorage;
    expect(patch.action, StorageAction.patch);
    expect(patch.file, 'a.json');
    expect(patch.restart, isTrue);
    expect(
      (_parse('storage/patch?restart=0') as ChangeStorage).restart,
      isFalse,
    );
    expect((_parse('storage/dump') as ChangeStorage).restart, isFalse);
  });

  test('a storage file may come in parts, counted from 1', () {
    expect((_parse('storage/patch?file=a') as ChangeStorage).files, ['a']);
    expect((_parse('storage/patch?file=a&parts=2') as ChangeStorage).files, [
      'a.1',
      'a.2',
    ]);
    for (final parts in ['0', '-1', 'x', '']) {
      expect(
        () => _parse('storage/patch?parts=$parts'),
        _failsWith('number of parts'),
        reason: parts,
      );
    }
  });

  test('a storage file cannot be outside the test folder', () {
    for (final file in ['../x', 'a/b', '%2Fetc%2Fhosts', '.hidden', '..']) {
      expect(
        () => _parse('storage/dump?file=$file'),
        _failsWith('plain file name'),
        reason: file,
      );
    }
  });

  test('what a link gets wrong is said, with what would be right', () {
    expect(() => _parse('nope'), _failsWith('search'));
    expect(() => _parse('storage/wipe'), _failsWith('replace'));
    expect(() => _parse('storage'), _failsWith('replace'));
    expect(() => _parse('search?from=A&to=B&view=x'), _failsWith('mesh'));
    expect(() => _parse('search?from=A&to=B&time=9'), _failsWith('time'));
    expect(() => _parse('timetable'), _failsWith('"stop"'));
    expect(() => _parse('connection?trip='), _failsWith('"trip"'));
  });
}
