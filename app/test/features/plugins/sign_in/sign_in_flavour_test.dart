// A sign-in plugin in the app's own plugin host reads the callback address of
// this build's edition, the one the Android build of the same edition
// registers. The gate runs this file with the app suite (no defines, an open
// build) and again under the store defines (tools/test.sh).
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart' show NoSignInPresenter;

import '../../../support/android_callback_scheme.dart';

const _source = '''
async function search() { return host.auth.callbackUrl; }
async function getDetails() { return null; }
async function acquire() { return null; }
async function signIn() { return null; }
async function signOut() { return null; }
async function getAccount() { return null; }
''';

/// The SHA-256 of [_source], which the runtime checks before loading it.
const _sourceSha =
    '82e5e28e013f26831ef042524c223ffd3e4793b31eed2d4801719f6db5f7d987';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the plugin reads the address this edition registers', () async {
    final dir = Directory.systemTemp.createTempSync('golpo-sign-in-flavour-');
    final container = ProviderContainer();
    final db = openLibraryDatabase(
      '${dir.path}/library.sqlite',
      features: container.read(libraryFeatureRegistryProvider),
      executor: NativeDatabase.new,
    );
    container.dispose();
    final host = buildAppPluginHost(
      database: db,
      root: Directory('${dir.path}/plugins'),
      presenter: NoSignInPresenter(),
      appVersion: '9.9.9',
      secureStore: InMemorySecureKeyValueStore(),
      productBuild: false,
    );
    addTearDown(() async {
      await host.dispose();
      await db.close();
      dir.deleteSync(recursive: true);
    });
    expect(await host.start(), isA<PluginHostReady>());
    final bundle = File('${dir.path}/plugin.js')..writeAsStringSync(_source);
    await host.scheduler.register(
      PluginBundle(
        pluginId: 'org.example.store',
        capabilities: {PluginCapability.search, PluginCapability.account},
        bundlePath: bundle.path,
        sha256: _sourceSha,
      ),
    );

    final address = await host.scheduler.call('org.example.store', 'search');

    expect(
      address,
      '${golpoFlavour.signIn.scheme}://callback/org.example.store',
    );
    expect(
      address,
      startsWith('${gradleCallbackScheme(golpoFlavourDefine)}://'),
    );
    expect(
      address,
      golpoFlavourDefine == 'store'
          ? 'golpo-plugin://callback/org.example.store'
          : 'golpo-open-plugin://callback/org.example.store',
    );
  });
}
