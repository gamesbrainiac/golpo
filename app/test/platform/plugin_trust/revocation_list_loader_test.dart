// The revocation list asset (PLG-503) is declared by golpo_plugin_host and
// bundled into the app under `packages/golpo_plugin_host/...`.
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/plugin_trust/first_party_keys_loader.dart';
import 'package:golpo/platform/plugin_trust/revocation_list_loader.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// A bundle without any asset.
final class _EmptyBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      throw FlutterError('Unable to load asset: "$key".');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app bundle carries the revocation list, signed by the shipped '
      'first-party key', () async {
    final bytes = await loadShippedRevocationList();
    expect(bytes, isNotNull);
    final list = RevocationList.parse(bytes!);
    // Fails on purpose when the first-party key changes and the list is not
    // re-signed (docs/first-party-key.md).
    expect(await list.verify(await loadFirstPartyKeys()), isNull);
  });

  test('a missing asset is null, not an exception', () async {
    expect(await loadShippedRevocationList(_EmptyBundle()), isNull);
  });
}
