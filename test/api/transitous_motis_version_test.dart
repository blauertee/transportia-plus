// Trips when Transitous upgrades MOTIS, so an upgrade gets looked at rather
// than noticed through a broken screen. Needs the network, by design.
//
// PR checks skip it (`--exclude-tags network`), so an upgrade never blocks a
// PR; skip it offline the same way. `.github/workflows/motis-version.yml`
// compares the same constant once a day and opens an issue.
@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:transportia/api/endpoints/map_endpoint.dart';

/// The MOTIS version Transitous ran when the app was last checked against it.
///
/// If this test fails, Transitous has moved to another MOTIS version. Before
/// bumping this constant (the daily workflow reads it from this line too):
/// - read the MOTIS changelog between the two versions
///   (https://github.com/motis-project/motis/releases);
/// - check the app is still compatible: removed or renamed fields, changed
///   defaults or limits, endpoints moving API version (`transitous_endpoint.dart`,
///   `ServerConfig.fallback`), and run `test/live/transitous_api_live.dart`,
///   since release notes leave out changes that matter here;
/// - note new features the app might want to support;
/// - go through the issues labelled `awaiting-transitous-update`
///   (https://github.com/blauertee/transportia-plus/labels/awaiting-transitous-update):
///   each waits on a MOTIS change reaching Transitous, and may be unblocked.
const _kLastKnownMotisVersion = 'v2.11.4';

void main() {
  test('Transitous still runs the MOTIS version the app was checked '
      'against', () async {
    final initial = await MapEndpoint.initial();

    expect(
      initial.serverConfig.motisVersion,
      _kLastKnownMotisVersion,
      reason:
          'Transitous upgraded MOTIS. Check the changelog, app compatibility '
          'and new features, and the issues labelled '
          'awaiting-transitous-update (https://github.com/blauertee/'
          'transportia-plus/labels/awaiting-transitous-update), which may be '
          'unblocked now; then bump _kLastKnownMotisVersion.',
    );
  });
}
