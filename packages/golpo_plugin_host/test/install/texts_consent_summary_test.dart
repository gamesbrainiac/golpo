// The consent summary for texts-only and texts-plus-search manifests
// (task 1.12 of add-plugin-runtime). The fixtures are TEST ONLY.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

Future<ConsentRequest> _summaryOf(String name) async {
  final lib = await Isolate.resolvePackageUri(
    Uri.parse('package:golpo_plugin_host/golpo_plugin_host.dart'),
  );
  final file = File(
    '${File.fromUri(lib!).parent.parent.path}/test/fixtures/texts-summary/$name/manifest.json',
  );
  final bytes = file.readAsBytesSync();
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
    test(
      'a texts-only manifest lists the texts capability and no search',
      () async {
        final r = await _summaryOf('texts-only');
        expect(r.pluginId, 'test.texts.only');
        expect(r.capabilities, [PluginCapability.texts]);
        expect(r.networkDomains, ['catalogue.example.org']);
        expect(r.usesSecureStorage, isFalse);
        expect(r.showsAccountWarning, isFalse);
      },
    );

    test('a texts-plus-search manifest lists texts and search', () async {
      final r = await _summaryOf('texts-plus-search');
      expect(r.pluginId, 'test.texts.search');
      expect(r.capabilities, [PluginCapability.texts, PluginCapability.search]);
      expect(r.networkDomains, ['catalogue.example.org', 'files.example.org']);
      expect(r.showsAccountWarning, isFalse);
    });
  });
}
