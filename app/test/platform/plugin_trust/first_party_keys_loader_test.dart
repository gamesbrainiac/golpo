// The first-party key asset (PLG-502) is declared by golpo_plugin_host and
// bundled into the app under `packages/golpo_plugin_host/...`.
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/platform/plugin_trust/first_party_keys_loader.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app bundle carries the first-party key asset', () async {
    final keys = await loadFirstPartyKeys();
    expect(keys.keys, hasLength(1));
    expect(isAcceptableEd25519PublicKey(keys.keys.single.publicKey), isTrue);
    // Still the TEST ONLY placeholder (docs/first-party-key.md).
    expect(keys.isDevelopmentPlaceholder, isTrue);
  });
}
