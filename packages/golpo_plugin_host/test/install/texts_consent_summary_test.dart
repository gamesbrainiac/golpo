// The consent summary for texts-only and texts-plus-search manifests
// (task 1.12 of add-plugin-runtime). The fixtures are TEST ONLY.
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

ConsentRequest _summaryOf(String name) {
  final bytes = File('test/fixtures/texts-summary/$name/manifest.json')
      .readAsBytesSync();
  final result = validateManifest(
    jsonDecode(utf8.decode(bytes)) as Map<String, Object?>,
  );
  expect(result.errors, isEmpty);
  return ConsentRequest.of(
    manifest: result.manifest!,
    trust: TrustLevel.unverified,
    signer: null,
    source: PackageBytesSource(bytes, name: '$name.golpo'),
  );
}

void main() {
  group('texts consent summary', () {
    test('a texts-only manifest lists the texts capability and no search', () {
      final r = _summaryOf('texts-only');
      expect(r.pluginId, 'test.texts.only');
      expect(r.capabilities, [PluginCapability.texts]);
      expect(r.networkDomains, ['catalogue.example.org']);
      expect(r.usesSecureStorage, isFalse);
      expect(r.showsAccountWarning, isFalse);
    });

    test('a texts-plus-search manifest lists texts and search', () {
      final r = _summaryOf('texts-plus-search');
      expect(r.pluginId, 'test.texts.search');
      expect(r.capabilities, [PluginCapability.texts, PluginCapability.search]);
      expect(r.networkDomains, ['catalogue.example.org', 'files.example.org']);
      expect(r.showsAccountWarning, isFalse);
    });
  });
}
