// What the plugin journeys share: the app's real plugin host, with one part
// replaced, the way out to the network. Every connection a plugin or a
// download asks for goes through the product's own checks (HTTPS on port 443,
// the plugin's allowlist, no private address, a verified certificate) and
// then, instead of the internet, to a TEST ONLY HTTPS server inside this very
// process (`HttpsHarness`: a scripted name lookup, a connector to loopback, a
// throwaway certificate authority trusted by this test only). No rule is
// loosened, and no request can leave the device.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/plugin_bundled/asset_bundled_catalog.dart';
import 'package:golpo/platform/plugin_trust/first_party_keys_loader.dart';
import 'package:golpo/platform/plugin_trust/revocation_list_loader.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo/shell/destinations.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

import '../e2e/environment.dart';

/// The device's keystore on the test copy (its own, empty storage), memory on
/// the host.
SecureKeyValueStore journeySecureStore() =>
    onTestCopy ? FlutterSecureKeyValueStore() : InMemorySecureKeyValueStore();

/// Plugins a journey brings along, signed by a throwaway key that only its own
/// host trusts. They take the place, and the way in, of the bundled ones, so a
/// journey that is not about installing has nothing to tap through.
final class JourneyPlugins implements BundledPluginCatalog {
  const JourneyPlugins(this._packages, this.keys, this.revocationList);

  final List<BundledPluginPackage> _packages;
  final FirstPartyKeys keys;
  final List<int> revocationList;

  @override
  Future<List<BundledPluginPackage>> packages() async => _packages;

  @override
  Future<Set<String>> reservedIds() async => {for (final p in _packages) p.id};
}

/// The app's own plugins and, while its bundle is that of a release, those that
/// only a development bundle has: `tools/e2e-android/fixtures.mjs` puts them
/// beside the journey's fixtures.
final class WithDevelopmentPlugins implements BundledPluginCatalog {
  final _app = AssetBundledPluginCatalog(productBuild: false);

  @override
  Future<List<BundledPluginPackage>> packages() async {
    final folder = Directory('../development-plugins');
    return [
      ...await _app.packages(),
      if (folder.existsSync())
        ...await FolderBundledCatalog(
          folder,
          BundledPluginIndex.parse(
            File('${folder.path}/index.json').readAsBytesSync(),
          ),
        ).packages(),
    ];
  }

  @override
  Future<Set<String>> reservedIds() => _app.reservedIds();
}

/// The app's plugin host as `buildAppPluginHost` builds it (keys, revocation
/// list and plugin packages from the app's own assets), except that plugins
/// reach [https] in place of the internet. [own] replaces the app's plugins,
/// key and revocation list by a journey's own, [catalog] only the plugins.
/// [signIn] stands in for the
/// sign-in sheet; without one every sign-in is cancelled. [secureStore] is a
/// [journeySecureStore] the journey looks into itself.
PluginHost journeyPluginHost({
  required LibraryDatabase database,
  required Directory root,
  required HttpsHarness https,
  LibraryRepository? library,
  StorageRoot? storageRoot,
  JourneyPlugins? own,
  BundledPluginCatalog? catalog,
  SignInPresenter? signIn,
  SecureKeyValueStore? secureStore,
}) => PluginHost(
  database: database,
  root: root,
  firstPartyKeys: own == null ? loadFirstPartyKeys : () async => own.keys,
  revocationList: own == null
      ? loadShippedRevocationList
      : () async => own.revocationList,
  catalog: own ?? catalog ?? AssetBundledPluginCatalog(productBuild: false),
  secureStore: secureStore ?? journeySecureStore(),
  signInPresenter: signIn ?? NoSignInPresenter(),
  signInFlavour: SignInFlavour.open,
  appVersion: '1.0.0',
  productBuild: false,
  httpClientFor: (allowlist) => SecureHttpClient(
    allowlist: allowlist,
    resolver: https.resolver,
    connector: https.connector,
    trustedRootsForTesting: testCaContext(),
  ),
  library: library,
  storageRoot: storageRoot,
  onProblem: logPluginHostProblem,
);

/// Answers [url] (path only, whatever the query) with [json].
void serveJson(HttpsHarness https, String url, Object? Function(Uri) json) =>
    https.on(url, (request) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(json(request.uri)));
      return request.response.close();
    });

/// Lets real work (files, isolates, sockets, the platform) and frames go on
/// until [done]; fails naming [what] after [limit].
Future<void> until(
  WidgetTester tester,
  String what,
  FutureOr<bool> Function() done, {
  Duration limit = const Duration(seconds: 60),
}) async {
  final watch = Stopwatch()..start();
  while (!await done()) {
    if (watch.elapsed > limit) fail('gave up waiting: $what');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Taps the tab [name] once it takes taps: on iOS a page or dialog that is
/// still closing swallows them, and the tap would be lost.
Future<void> tapTab(WidgetTester tester, String name) async {
  final tab = find.byKey(navItemKey(name));
  await until(
    tester,
    'the tab "$name" can be tapped',
    () => tab.hitTestable().evaluate().isNotEmpty,
  );
  await tester.tap(tab);
}

/// Taps [finder] once it is there, takes taps and stands still: a page or
/// sheet that is still sliding in would lose the tap. Fails naming [what].
Future<void> tapWhenStill(
  WidgetTester tester,
  String what,
  Finder finder,
) async {
  await until(tester, what, () => finder.evaluate().isNotEmpty);
  await tester.ensureVisible(finder);
  Rect? before;
  await until(tester, '$what can be tapped', () {
    if (finder.hitTestable().evaluate().isEmpty) {
      before = null;
      return false;
    }
    final now = tester.getRect(finder);
    final still = now == before;
    before = now;
    return still;
  });
  await tester.tap(finder);
}
