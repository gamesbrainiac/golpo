/// A bundle built by the plugin SDK loads and runs in the app's sandbox (task
/// REF-107 of add-reference-plugins; design D1: the SDK's `golpo-plugin build`
/// output is what the real QuickJS runtime evaluates).
///
/// `packages/plugin_sdk/test/fixtures/sdk-built/` holds `src/` (a plain
/// JavaScript plugin with two modules), the `manifest.json` that `golpo-plugin
/// build` updated and the `plugin.js` it produced. The SDK test "sample is
/// current" fails when they are stale (`npm run fixtures:sdk-built`
/// regenerates them). This test loads that exact file through the real
/// [PluginRuntime]: one strict classic script whose entry points must be own
/// data properties of the global object, with the runtime re-checking the
/// bundle's SHA-256 against the manifest first.
library;

import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

Directory _sampleDir() {
  var dir = Directory.current.absolute;
  while (true) {
    final candidate = Directory(
      '${dir.path}/packages/plugin_sdk/test/fixtures/sdk-built',
    );
    if (candidate.existsSync()) return candidate;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('packages/plugin_sdk/test/fixtures/sdk-built not found');
    }
    dir = parent;
  }
}

void main() {
  final sample = _sampleDir();
  final manifest = jsonDecode(
    File('${sample.path}/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final bundleInfo = manifest['bundle']! as Map<String, Object?>;

  PluginRuntime runtime({String? sha256}) {
    final rt = PluginRuntime(
      PluginBundle(
        pluginId: manifest['id']! as String,
        capabilities: const {PluginCapability.search},
        bundlePath: '${sample.path}/${bundleInfo['file']}',
        sha256: sha256 ?? bundleInfo['sha256']! as String,
      ),
      signInFlavour: SignInFlavour.open,
    );
    addTearDown(rt.dispose);
    return rt;
  }

  test('the SDK-built bundle loads and its entry points run', () async {
    final rt = runtime();
    await rt.load();
    expect(rt.state, PluginRuntimeState.ready);

    final found = await rt.call('search', [
      {'text': 'dun'},
      null,
    ]);
    expect(found, {
      'items': [
        {'id': 'dune', 'title': 'Dune'},
      ],
      'nextPage': null,
    });

    final details = await rt.call('getDetails', ['emma']);
    expect(details, {
      'id': 'emma',
      'title': 'Emma',
      'description': 'Emma by Jane Austen.',
    });
    final unknown = await rt.call('getDetails', ['Odd Title!']);
    expect(unknown, containsPair('title', 'odd-title-'));
  });

  test(
    'the manifest hash is the hash of the bundle the runtime loads',
    () async {
      final rt = runtime(sha256: '0' * 64);
      await expectLater(rt.load(), throwsA(isA<PluginDamaged>()));
    },
  );
}
