// What each edition does with the plugins it ships at its first start, and
// what an update keeps (task 2.5 of open-store-plugins; design D3 and D5).
//
// The host is the app's own ([buildAppPluginHost]) over a real database file,
// a real install root and the shipped assets. The edition is a compile-time
// constant, so one process is one edition: `tools/test.sh` runs this file in
// the app suite (open edition) and again with the store defines.
//
// The old installation of the update test is made by a host that seeds,
// which is what every store build before this change did at its first start.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:path/path.dart' as p;

const _store = golpoFlavour == Flavour.store;

const _librivox = 'org.golpo.librivox';
const _openLibrary = 'org.golpo.openlibrary';
const _gutenberg = 'org.golpo.gutenberg';
const _audnexus = 'org.golpo.audnexus';

const _routeKey = 'downloadRoute';
const _secretKey = 'torboxApiKey';
const _secretValue = 'TEST-ONLY-first-start-key';

/// One phone: what stays on it while the app is closed or updated.
final class _Phone {
  _Phone(this.dir, this.db);

  final Directory dir;
  final LibraryDatabase db;
  final keychain = InMemorySecureKeyValueStore();
  final asked = <ConsentRequest>[];
  final problems = <String>[];
  PluginHost? _host;

  Directory get root => Directory(p.join(dir.path, pluginInstallDirectoryName));

  /// Starts the app this test was compiled as, or, with [mode], one that
  /// treats its plugins that way.
  Future<PluginHostReady> launch({BundledPluginMode? mode}) async {
    await _host?.dispose();
    final host = _host = buildAppPluginHost(
      database: db,
      root: root,
      presenter: NoSignInPresenter(),
      appVersion: '9.9.9',
      secureStore: keychain,
      productBuild: false,
      bundledPlugins: mode ?? editionBundledPlugins,
      onProblem: (message, [error, stack]) => problems.add(message),
    );
    final handle = await host.start();
    expect(handle, isA<PluginHostReady>());
    return handle as PluginHostReady;
  }

  Future<ConsentDecision> accept(ConsentRequest request) async {
    asked.add(request);
    return ConsentDecision.accept;
  }

  Future<Set<String>> installed() async => {
    for (final plugin in await InstalledPluginStore(db).all()) plugin.pluginId,
  };

  Future<void> close() async {
    await _host?.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

_Phone _newPhone() {
  final dir = Directory.systemTemp.createTempSync('golpo-first-start-');
  final container = ProviderContainer();
  final db = openLibraryDatabase(
    p.join(dir.path, AppStorageRoot.databaseFileName),
    features: container.read(libraryFeatureRegistryProvider),
    executor: NativeDatabase.new,
  );
  container.dispose();
  final phone = _Phone(dir, db);
  addTearDown(phone.close);
  return phone;
}

/// Runs [body] on a phone without a network: every connection is refused, and
/// counted in the result.
Future<int> _offline(Future<void> Function() body) async {
  var connections = 0;
  Never refuse() {
    connections++;
    throw const SocketException('offline');
  }

  await IOOverrides.runZoned(
    body,
    socketConnect: (host, port, {sourceAddress, sourcePort = 0, timeout}) =>
        refuse(),
    socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) =>
        refuse(),
  );
  return connections;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('this edition ${_store ? 'offers' : 'installs'} its plugins', () {
    expect(
      editionBundledPlugins,
      _store ? BundledPluginMode.offer : BundledPluginMode.seed,
    );
  });

  test('first start of the store edition: no plugin, all offered, '
      'nothing contacted', () async {
    final phone = _newPhone();
    final connections = await _offline(() async {
      final ready = await phone.launch();
      expect(ready.seeding!.problems, isEmpty);
      for (final id in bundledPluginIds) {
        expect(ready.seeding!.of(id)!.status, BundledSeedStatus.offered);
      }
      expect(ready.seeding!.of(_audnexus), isNull);
      expect(ready.host.scheduler.pluginIds, isEmpty);
    });
    expect(await phone.installed(), isEmpty);
    expect(connections, 0);
    expect(phone.problems, isEmpty);
  }, skip: _store ? false : 'store edition only');

  test(
    'first start of the open edition: all but Audnexus are installed',
    () async {
      final phone = _newPhone();
      final ready = await phone.launch();
      for (final id in bundledPluginIds) {
        expect(ready.seeding!.of(id)!.status, BundledSeedStatus.installed);
      }
      expect(ready.seeding!.of(_audnexus)!.status, BundledSeedStatus.offered);
      expect(await phone.installed(), bundledPluginIds.toSet());
    },
    skip: _store ? 'open edition only' : false,
  );

  test('an offered plugin is installed offline, after consent, and is there '
      'after a restart', () async {
    final phone = _newPhone();
    final connections = await _offline(() async {
      final host = (await phone.launch()).host;
      final refused = await host.installOffered(
        _librivox,
        consent: (_) async => ConsentDecision.decline,
      );
      expect(refused.status, BundledSeedStatus.cancelled);
      expect(await phone.installed(), isEmpty);

      final done = await host.installOffered(_librivox, consent: phone.accept);
      expect(done.status, BundledSeedStatus.installed);
    });
    expect(connections, 0);
    expect(phone.asked.single.pluginId, _librivox);
    expect(phone.asked.single.trust, TrustLevel.firstParty);

    final host = (await phone.launch()).host;
    expect(await phone.installed(), {_librivox});
    expect(host.state.stateOf(_librivox), isA<PluginEnabled>());
    expect(phone.asked, hasLength(1), reason: 'a restart does not ask again');
  }, skip: _store ? false : 'store edition only');

  test('update of an installation from before: plugins, settings, keys and '
      'removals stay as they were', () async {
    final phone = _newPhone();
    // The old app: it installed its plugins at its first start.
    final old = (await phone.launch(mode: BundledPluginMode.seed)).host;
    expect(await phone.installed(), bundledPluginIds.toSet());
    await old.settings.set(_librivox, _routeKey, 'torbox');
    await old.secretSettings.write(_librivox, _secretKey, _secretValue);
    expect(await old.state.disable(_openLibrary), isA<Disabled>());
    expect(await old.remove(_gutenberg), isA<Removed>());
    final before = await InstalledPluginStore(phone.db).all();
    final keysBefore = {...phone.keychain.items};
    expect(keysBefore.values, contains(_secretValue));

    // The update: this edition, on the same phone. Twice, as a second start
    // must not change anything either.
    for (var start = 1; start <= 2; start++) {
      final ready = await phone.launch();
      final host = ready.host;
      expect(ready.seeding!.problems, isEmpty);
      expect(await phone.installed(), {_librivox, _openLibrary});
      expect(
        [
          for (final i in await InstalledPluginStore(phone.db).all())
            (i.pluginId, i.version),
        ],
        [for (final i in before) (i.pluginId, i.version)],
      );
      expect(host.state.stateOf(_librivox), isA<PluginEnabled>());
      expect(host.state.stateOf(_openLibrary), isNot(isA<PluginEnabled>()));
      expect((await host.settings.valuesFor(_librivox))[_routeKey], 'torbox');
      expect(
        await host.secretSettings.read(_librivox, _secretKey),
        _secretValue,
      );
      expect(phone.keychain.items, keysBefore);
    }
    expect(phone.asked, isEmpty, reason: 'nobody was asked again');
    expect(phone.problems, isEmpty);
  });

  test('a removed plugin stays removed and starts fresh when it is installed '
      'again', () async {
    final phone = _newPhone();
    final old = (await phone.launch(mode: BundledPluginMode.seed)).host;
    await old.settings.set(_librivox, _routeKey, 'torbox');
    await old.secretSettings.write(_librivox, _secretKey, _secretValue);
    expect(await old.remove(_librivox), isA<Removed>());

    final ready = await phone.launch();
    expect(ready.seeding!.of(_librivox)!.status, BundledSeedStatus.offered);
    expect(
      await phone.installed(),
      bundledPluginIds.toSet()..remove(_librivox),
    );

    final host = ready.host;
    final again = await host.installOffered(_librivox, consent: phone.accept);
    expect(again.status, BundledSeedStatus.installed);
    expect(phone.asked.single.pluginId, _librivox);
    expect(await host.settings.valuesFor(_librivox), isEmpty);
    expect(await host.secretSettings.isSet(_librivox, _secretKey), isFalse);
    expect(phone.keychain.items.values, isNot(contains(_secretValue)));
  }, skip: _store ? false : 'store edition only');
}
