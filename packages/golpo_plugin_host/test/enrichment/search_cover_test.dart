// Search result covers (add-search-and-downloads, "Result rows and covers"):
// the host downloads a result's cover under the producing plugin's own
// allowlist, capped at 2 MB; anything else is null (the row shows the
// placeholder) and nothing off the allowlist is ever requested.
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/enrichment_rig.dart';

void main() {
  late CoverWorld world;

  setUp(() async {
    world = await CoverWorld.start(maxBytes: SearchCoverLimits.maxBytes);
  });
  tearDown(() => world.close());

  test('the limit is 2 MB', () {
    expect(SearchCoverLimits.maxBytes, 2 * 1024 * 1024);
  });

  test('an allowlisted image is returned re-encoded', () async {
    final url = world.serve('c.png', pngOf(64, 64));
    final cover = await world.fetcher.download('a', url);
    expect(cover, isNotNull);
    expect(cover!.bytes.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
  });

  test('an off-allowlist host is never asked', () async {
    world.https.ok('https://example.net/c.png', 'x');
    expect(
      await world.fetcher.download('a', Uri.parse('https://example.net/c.png')),
      isNull,
    );
    expect(world.https.requests, isEmpty);
    expect(world.https.resolver.lookups, isEmpty);
  });

  test('a body over 2 MB gives no cover', () async {
    final url = world.serve(
      'big.png',
      List.filled(SearchCoverLimits.maxBytes + 10, 0),
    );
    expect(await world.fetcher.download('a', url), isNull);
  });

  test('bytes that are not an image give no cover', () async {
    final url = world.serve('t.png', 'not an image'.codeUnits);
    expect(await world.fetcher.download('a', url), isNull);
  });
}
