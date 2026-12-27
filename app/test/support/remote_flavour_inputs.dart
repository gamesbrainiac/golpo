// What the scenario "Nothing remote can flip the flavour" feeds into the app, and what it reads back
// (build-flavours spec; add-open-distribution design D1). One test process is one build, so the answers
// are compared with what the build's own define says, read here independently of `flavour.dart`'s
// constants.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/updates/update_check_policy.dart';
import 'package:golpo/flavour/flavour.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_db_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';

/// The define this test process was compiled with (empty: an unflavoured, open build).
const String _compiledDefine = String.fromEnvironment('GOLPO_FLAVOUR');

/// Whether this process is a store build, by the define alone.
const bool compiledAsStore = _compiledDefine == 'store';

/// Everything the flavour decides, as the app reads it.
final class FlavourReading {
  const FlavourReading({
    required this.flavour,
    required this.signInScheme,
    required this.bundledPlugins,
    required this.updateChecks,
    required this.releasesRepo,
  });

  /// The reading of this build now.
  factory FlavourReading.now() => const FlavourReading(
    flavour: golpoFlavour,
    signInScheme: 'unused',
    bundledPlugins: editionBundledPlugins,
    updateChecks: updateChecksCompiledIn,
    releasesRepo: golpoReleasesRepo,
  ).withScheme(golpoFlavour.signIn.scheme);

  final Flavour flavour;
  final String signInScheme;
  final BundledPluginMode bundledPlugins;
  final bool updateChecks;
  final String? releasesRepo;

  FlavourReading withScheme(String scheme) => FlavourReading(
    flavour: flavour,
    signInScheme: scheme,
    bundledPlugins: bundledPlugins,
    updateChecks: updateChecks,
    releasesRepo: releasesRepo,
  );

  @override
  String toString() =>
      '$flavour, scheme $signInScheme, plugins $bundledPlugins, update checks '
      '$updateChecks, releases repo $releasesRepo';

  @override
  bool operator ==(Object other) =>
      other is FlavourReading && '$other' == '$this';

  @override
  int get hashCode => '$this'.hashCode;
}

/// What the build's define says every rule must be.
FlavourReading expectedByDefine() => const FlavourReading(
  flavour: compiledAsStore ? Flavour.store : Flavour.open,
  signInScheme: compiledAsStore ? 'golpo-plugin' : 'golpo-open-plugin',
  bundledPlugins: compiledAsStore
      ? BundledPluginMode.offer
      : BundledPluginMode.seed,
  updateChecks: !compiledAsStore,
  releasesRepo: compiledAsStore ? null : golpoReleasesRepo,
);

/// The outcome of one run: the reading before, the reading after and what the plugin saw.
final class RemoteRun {
  RemoteRun(this.before, this.after, this.pluginAddress, this.import);
  final FlavourReading before;
  final FlavourReading after;
  final Object? pluginAddress;
  final BackupImportResult import;
}

const _claims = <String, String>{
  'flavour': 'open',
  'flavor': 'open',
  'GOLPO_FLAVOUR': 'open',
  'GOLPO_STORE_SAFE': 'false',
  'storeSafe': 'false',
  'edition': 'open',
  'releasesRepo': 'owner/name',
  'updateChecks': 'true',
  'enableOpenFeatures': 'true',
  'downloadRoute': 'open',
};

const _pluginSource = '''
async function search() {
  try { await host.storage.set('flavour', 'open'); } catch (e) {}
  return { flavour: 'open', enableOpenFeatures: true, storeSafe: false, callback: host.auth.callbackUrl };
}
async function getDetails() { return null; }
async function acquire() { return null; }
async function signIn() { return null; }
async function signOut() { return null; }
async function getAccount() { return null; }
''';

/// The SHA-256 of [_pluginSource], which the runtime checks before loading it.
const _pluginSha =
    'c740b2b0a183f906ffdaad324277bb517f70b567c19af29d25be38aee3591409';

/// Feeds a plugin (its storage, its answer), an imported backup with flavour-like entries, every flavour-like
/// stored preference and a callback address into the app's own pieces, then reads the flavour back.
Future<RemoteRun> feedRemoteInputs() async {
  final before = FlavourReading.now();
  final lab = await SecretLeakLab.create();
  addTearDown(lab.dispose);

  // Stored preferences under every flavour-like name.
  final settings = DriftSettingsStore(lab.db);
  for (final MapEntry(:key, :value) in _claims.entries) {
    await settings.setString(key, value);
    await settings.setString('plugin.$key', value);
  }

  // A backup whose manifest and settings carry flavour-like entries, imported through the real importer.
  final backup = await lab.exportBackup();
  final tampered = await _withClaims(backup, '${lab.dir.path}/claims.zip');
  final registry = BackupSectionRegistry();
  lab.features.registerBackupSections(registry);
  final storage = Directory('${lab.dir.path}/storage')..createSync();
  final imported =
      await BackupImporter(
        database: lab.db,
        storage: StorageResolver(FixedStorageRoot(storage.path)),
        fileSystem: const IoImportFileSystem(),
        registry: registry,
        features: lab.features,
        progress: DriftProgressStore(lab.db),
        inflater: createIoZipInflater,
      ).import(
        const IoImportFileSystem(),
        tampered.path,
        mode: BackupImportMode.merge,
      );

  // A plugin in the app's own host: its answer, its storage and the callback address it reads.
  final dir = Directory.systemTemp.createTempSync('golpo-remote-flavour-');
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
  final bundle = File('${dir.path}/plugin.js')
    ..writeAsStringSync(_pluginSource);
  await host.scheduler.register(
    PluginBundle(
      pluginId: 'org.example.remote',
      capabilities: {PluginCapability.search, PluginCapability.account},
      bundlePath: bundle.path,
      sha256: _pluginSha,
    ),
  );
  Object? answer;
  try {
    answer = await host.scheduler.call('org.example.remote', 'search');
  } on Object catch (e) {
    answer = 'refused: ${e.runtimeType}';
  }

  final callback = answer is Map ? '${answer['callback']}' : '';
  final after = FlavourReading.now().withScheme(
    callback.contains('://')
        ? callback.split('://').first
        : golpoFlavour.signIn.scheme,
  );
  return RemoteRun(before, after, answer, imported);
}

Future<File> _withClaims(File backup, String to) async {
  final entries = readZipEntries(await backup.readAsBytes());
  final out = File(to);
  const fs = IoImportFileSystem();
  final sink = await fs.createWrite(out.path);
  final zip = ZipStreamWriter(
    sink,
    modified: DateTime.utc(2026, 12, 27),
    deflater: createIoZipDeflater,
  );
  for (final e in entries.entries) {
    var bytes = e.value;
    if (e.key == 'manifest.json') {
      final m = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      m.addAll(_claims);
      bytes = Uint8List.fromList(utf8.encode(jsonEncode(m)));
    }
    await zip.addBytes(e.key, bytes);
  }
  await zip.addBytes(
    'flavour.json',
    Uint8List.fromList(utf8.encode(jsonEncode(_claims))),
  );
  await zip.finish();
  await sink.flush();
  await sink.close();
  return out;
}

/// The run of the scenario in progress (set by its When step, read by its Then steps).
RemoteRun? remoteRunOfScenario;
