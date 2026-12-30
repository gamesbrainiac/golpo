/// TEST SUPPORT ONLY (`package:golpo_plugin_host/testing.dart`).
///
/// A headless app for [PluginHost] tests and steps (task 8.4): one library
/// database and one install root that survive "restarts", the real shipped
/// first-party key and revocation list, and the real bundled plugins of
/// `app/assets/plugins/`, whichever key signed them.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

/// The plugins in the bundle of development builds of both editions, the ones
/// that no finished version has ([neverReleasedPluginIds]) too, without those
/// of the open edition only ([openEditionOnlyPluginIds]). Read from the
/// repository, so not for a test on a device.
final List<String> bundledPluginIds = [
  for (final e in FolderBundledCatalog.app().index.entries)
    if (!openEditionOnlyPluginIds.contains(e.id)) e.id,
];

final class _Ctx implements MigrationContext {
  _Ctx(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

/// The catalog the app builds over its assets, over the asset folder.
final class FolderBundledCatalog implements BundledPluginCatalog {
  FolderBundledCatalog(
    this.dir,
    this.index, {
    this.productBuild = false,
    this.openEdition = false,
  });

  /// The app's bundled plugins, by default those that both editions have.
  factory FolderBundledCatalog.app({bool openEdition = false}) {
    final dir = _appAssets();
    return FolderBundledCatalog(
      dir,
      BundledPluginIndex.parse(
        File('${dir.path}/index.json').readAsBytesSync(),
      ),
      openEdition: openEdition,
    );
  }

  /// The app's bundled plugins as a finished build finds them if all of them,
  /// the never released ones too, were in it and properly signed: no entry is
  /// a placeholder.
  factory FolderBundledCatalog.finishedApp({bool openEdition = false}) {
    final dir = _appAssets();
    final json = jsonDecode(
      File('${dir.path}/index.json').readAsStringSync(),
    ) as Map<String, Object?>;
    final entries = (json['plugins']! as List<Object?>)
        .cast<Map<String, Object?>>();
    return FolderBundledCatalog(
      dir,
      BundledPluginIndex.parse(
        utf8.encode(
          jsonEncode({
            ...json,
            'plugins': [
              for (final e in entries) {...e, 'placeholder': false},
            ],
          }),
        ),
      ),
      productBuild: true,
      openEdition: openEdition,
    );
  }

  final Directory dir;
  final BundledPluginIndex index;

  /// Whether to list only what a product build lists.
  final bool productBuild;

  /// Whether to list what only the open edition has too.
  final bool openEdition;

  @override
  Future<Set<String>> reservedIds() async => index.ids;

  @override
  Future<List<BundledPluginPackage>> packages() async => [
    for (final e in index.offeredEntries(
      productBuild: productBuild,
      openEdition: openEdition,
    ))
      BundledPluginPackage(
        id: e.id,
        version: e.version,
        name: e.name,
        description: e.description,
        open: () => Stream.value(
          Uint8List.fromList(File('${dir.path}/${e.file}').readAsBytesSync()),
        ),
      ),
  ];
}

Directory _appAssets() => [
  Directory('../app/assets/plugins'),
  Directory('../../app/assets/plugins'),
  Directory('app/assets/plugins'),
].firstWhere((d) => File('${d.path}/index.json').existsSync());

Directory _trustAssets() => [
  Directory('../packages/golpo_plugin_host/assets/trust'),
  Directory('assets/trust'),
  Directory('packages/golpo_plugin_host/assets/trust'),
].firstWhere((d) => File('${d.path}/first_party_keys.json').existsSync());

/// The shipped first-party key file's bytes.
List<int> shippedKeyBytes() =>
    File('${_trustAssets().path}/first_party_keys.json').readAsBytesSync();

/// The shipped revocation list's bytes.
List<int> shippedRevocationBytes() =>
    File('${_trustAssets().path}/revoked.json').readAsBytesSync();

/// A presenter that never shows anything (no test here signs in).
final class NoSignInPresenter implements SignInPresenter {
  @override
  Future<SignInSheetResult> present(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => const SignInSheetCancelled();

  @override
  Future<SignInWarningChoice> warnUnverified(
    SignInSheetRequest request, {
    required Future<void> close,
  }) async => SignInWarningChoice.cancel;
}

/// What survives a restart (database, install root, secure store) and the
/// host of the current launch.
final class HostWorld {
  HostWorld._(this.db, this.tmp, this.root);

  /// A fresh device: an empty database with the plugin feature, an empty
  /// install root.
  static Future<HostWorld> create() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final tmp = Directory.systemTemp.createTempSync('golpo-plugin-host-');
    return HostWorld._(db, tmp, Directory('${tmp.path}/plugins'));
  }

  final LibraryDatabase db;
  final Directory tmp;
  final Directory root;
  final secureStore = InMemorySecureKeyValueStore();
  final problems = <String>[];

  /// Whether this is a product (release) build.
  bool productBuild = false;

  /// Whether the app build seeds or offers its bundled plugins.
  BundledPluginMode bundledPlugins = BundledPluginMode.seed;

  /// The flavour of the app build, as far as sign-in is concerned.
  SignInFlavour signInFlavour = SignInFlavour.open;

  /// What answers a sign-in; default: nothing is shown.
  SignInPresenter signInPresenter = NoSignInPresenter();

  /// The bundled plugins of the app build; default: the shipped ones.
  BundledPluginCatalog catalog = FolderBundledCatalog.app();

  /// Makes the plugins' HTTP clients; default: the real one.
  PluginHttpClientFactory? httpClientFor;

  /// Where the host keeps covers; default: nowhere, so it fetches none.
  StorageRoot? storageRoot;

  /// The key loader; default: the shipped key file, parsed as the app does
  /// for [productBuild].
  FirstPartyKeysLoader? keys;

  /// The revocation list's bytes; default: the shipped list.
  List<int> Function() revocationList = shippedRevocationBytes;

  PluginHost? host;
  PluginHostHandle? handle;

  /// A new host over this device, not started.
  PluginHost newHost() => PluginHost(
    database: db,
    root: root,
    firstPartyKeys:
        keys ??
        () async =>
            FirstPartyKeys.ofApp(shippedKeyBytes(), productBuild: productBuild),
    revocationList: () async => revocationList(),
    catalog: catalog,
    bundledPlugins: bundledPlugins,
    httpClientFor: httpClientFor,
    storageRoot: storageRoot,
    secureStore: secureStore,
    signInPresenter: signInPresenter,
    signInFlavour: signInFlavour,
    appVersion: '1.0.0',
    productBuild: productBuild,
    onProblem: (message, [error, stack]) => problems.add(message),
  );

  /// Launches the app: a new host, started.
  Future<PluginHostHandle> launch() async {
    final h = host = newHost();
    return handle = await h.start();
  }

  /// Quits the app (the host is disposed) and launches it again.
  Future<PluginHostHandle> restart() async {
    await host?.dispose();
    return launch();
  }

  /// The running host (the last launch must have been ready).
  PluginHost get ready => (handle! as PluginHostReady).host;

  /// The install records, read straight from the database.
  Future<List<InstalledPlugin>> installedRows() =>
      InstalledPluginStore(db).all();

  Future<void> close() async {
    await host?.dispose();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }
}
