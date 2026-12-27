/// Step definitions for `features/plugin-package/secret-settings.feature` and
/// `features/plugin-host-api/secret-settings.feature` (task DBR-101), run by
/// the plugin host package's domain suite.
///
/// DBR-104 made the host API steps real: the scenarios run the real
/// [PluginSettingsService] and [SecretSettingsStore] over an in-memory
/// keychain ([InMemorySecureKeyValueStore]), the real `plugin_settings`
/// table, the real [PluginLogStore] and, for the logging and API version
/// scenarios, a real QuickJS plugin. Steps that already exist (settings,
/// "it receives ...", the plugin-fault step) are reused, not redefined.
///
/// The two schema "the error says" steps (DBR-103) live in
/// `plugin_package_steps.dart`, next to the manifest steps they share helpers
/// with. DBR-108: 'validation passes in the app and in the SDK' runs the
/// built SDK CLI; the compile-error step reads the SDK type fixture.
/// DBR-602: "Failed prepare logged without the secret" runs a real QuickJS
/// plugin's failing `getDownload` through the real [PluginGateway] into the
/// real [PluginLogStore].
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_bdd/plugin_package_fixture.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart' show IoImportFileSystem;
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'host_object_steps.dart' show scenarioPlugin;

/// The plugin of steps that say "the plugin".
const _thePlugin = 'org.example.debrid';

/// The repository root (the directory holding the SDK package).
Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File('${dir.path}/packages/plugin_sdk/bin/golpo-plugin.js')
        .existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('repository root not found');
    dir = parent;
  }
}

final class _SecretWorld {
  _SecretWorld._(this.db, this.dir);

  static Future<_SecretWorld> open() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final dir = Directory.systemTemp.createTempSync('golpo-secret-steps-');
    final world = _SecretWorld._(db, dir);
    addTearDown(world._close);
    return world;
  }

  final LibraryDatabase db;
  final Directory dir;
  final keychain = InMemorySecureKeyValueStore();
  final registry = InMemorySecretRegistry();
  final List<SettingField> declared = [];

  late final settings = LibraryPluginSettingsStore(
    db,
    declarations: _declarations,
  );
  late final secrets = SecretSettingsStore(
    store: keychain,
    secrets: registry,
    declarations: _declarations,
  );
  late final service = PluginSettingsService(
    store: settings,
    declarations: _declarations,
    secrets: secrets,
  );
  late final router = HostServiceRouter()..addAll(service.hostMembers);
  late final PluginLogStore logs = PluginLogStore(db, secrets: registry);
  var _logsUsed = false;

  Future<void> _close() async {
    if (_logsUsed) await logs.dispose();
    await db.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  List<SettingField>? _declarations(String id) =>
      id == _thePlugin ? declared : null;

  SettingField field(String key) => declared.singleWhere((f) => f.key == key);

  Future<Object?> call(String member, List<Object?> args) => router.dispatch(
    HostRequest(
      pluginId: _thePlugin,
      callId: 1,
      entryPoint: 'getDownload',
      requestId: 1,
      member: member,
      args: List.unmodifiable(args),
      cancellation: HostCallCancellation(),
    ),
  );

  /// Runs [source] (plus a `getDetails` entry point) as the plugin, at API
  /// 1.1, under a real scheduler whose host is this world's router, and
  /// calls its `search` with [text].
  Future<Object?> runPlugin(String source, String text) async {
    final file = File('${dir.path}/plugin.js')
      ..writeAsStringSync(
        '$source\nasync function getDetails(id) { return null; }\n',
      );
    _logsUsed = true;
    final scheduler = PluginScheduler(
      hostDispatcher: router,
      logSink: logs,
      secrets: registry,
      beforeLoad: secrets.preloadSecrets,
      signInFlavour: SignInFlavour.open,
    );
    try {
      await scheduler.register(
        PluginBundle(
          pluginId: _thePlugin,
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          apiVersion: const ApiVersion(1, 1),
        ),
      );
      return await scheduler.call(
        _thePlugin,
        'search',
        args: [
          {'text': text},
          null,
        ],
      );
    } finally {
      await scheduler.dispose();
    }
  }

  /// Runs [source] (plus `search` and `getDetails`) as a `source` plugin
  /// and calls its `getDownload` through a real [PluginGateway] whose log is
  /// this world's [logs]; returns the gateway's answer.
  Future<GatewayResult<DownloadDescriptor>> runGetDownload(
    String source,
  ) async {
    final file = File('${dir.path}/plugin.js')
      ..writeAsStringSync(
        '$source\n'
        'async function search(q) { return { items: [] }; }\n'
        'async function getDetails(id) { return null; }\n',
      );
    _logsUsed = true;
    const caps = {PluginCapability.search, PluginCapability.source};
    final scheduler = PluginScheduler(
      hostDispatcher: router,
      logSink: logs,
      secrets: registry,
      beforeLoad: secrets.preloadSecrets,
      signInFlavour: SignInFlavour.open,
    );
    final table = GatewayPluginTable()
      ..put(
        GatewayPlugin(
          pluginId: _thePlugin,
          capabilities: caps,
          allowlist: DomainAllowlist.parse(const ['example.org']),
        ),
      );
    try {
      await scheduler.register(
        PluginBundle(
          pluginId: _thePlugin,
          capabilities: caps,
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          apiVersion: const ApiVersion(1, 1),
          networkDomains: const ['example.org'],
        ),
      );
      final gateway = PluginGateway(
        scheduler: scheduler,
        plugins: table,
        logSink: logs,
        secrets: registry,
      );
      return await gateway.getDownload(_thePlugin, 'b1');
    } finally {
      await scheduler.dispose();
    }
  }

  Future<String> storedLogs() async {
    await logs.flush();
    final rows = await db.customSelect('SELECT * FROM plugin_logs').get();
    return rows.map((r) => r.data.toString()).join('\n');
  }

  /// Exports a library backup of this world's database (uncompressed, so
  /// every byte of every entry is in the file as stored).
  Future<File> exportBackup() async {
    final path = '${dir.path}/backup.golpobackup';
    final result =
        await BackupExporter(
          library: DriftLibraryRepository(db),
          progress: DriftProgressStore(db),
          settings: DriftSettingsStore(db),
          storage: StorageResolver(FixedStorageRoot(dir.path)),
          sourceFileSystem: const IoImportFileSystem(),
          now: () => DateTime.utc(2026, 12, 24),
          appVersion: 'test',
          schemaVersion: LibraryDatabase.currentSchemaVersion,
        ).export(
          BackupDestination(fileSystem: const IoImportFileSystem(), path: path),
        );
    expect(result, isA<BackupExported>(), reason: '$result');
    return File(path);
  }
}

Future<_SecretWorld> _world(ScenarioContext ctx) async {
  final existing = ctx['secret.world'];
  if (existing is _SecretWorld) return existing;
  final world = await _SecretWorld.open();
  ctx['secret.world'] = world;
  return world;
}

/// Runs [body], keeping a host error as the scenario's `call.error` (read
/// by "it receives ..." and "the call fails with plugin-fault reason").
Future<void> _attempt(
  ScenarioContext ctx,
  Future<Object?> Function() body,
) async {
  ctx['call.error'] = null;
  try {
    ctx['result'] = await body();
  } on HostCallError catch (e) {
    ctx['call.error'] = e;
  }
}

SettingType _type(String name) => switch (name) {
  'string' => SettingType.string,
  'boolean' => SettingType.boolean,
  'integer' => SettingType.integer,
  'enum' => SettingType.enumeration,
  'secret' => SettingType.secret,
  _ => throw ArgumentError.value(name, 'type'),
};

/// What `host.settings.secret` is, read by the scenario's plugin.
Future<Map<Object?, Object?>> _read(ScenarioContext ctx, String expr) async {
  final read = await (await scenarioPlugin(ctx)).call('search', ['read', expr]);
  expect(read, isA<Map<Object?, Object?>>(), reason: '$read');
  return read! as Map<Object?, Object?>;
}

/// Registers the secret settings steps.
void registerSecretSettingsSteps(StepRegistry registry) {
  registry
    ..define('validation passes in the app and in the SDK', (ctx, args) async {
      // App half: the scenario's own manifest, through the app's validator.
      final fixture = ctx['fixture'];
      expect(fixture, isA<PluginPackageFixture>());
      final manifest = (fixture! as PluginPackageFixture).manifestJson();
      final app = validateManifest(manifest);
      expect(app.errors, isEmpty, reason: 'the app rejected the manifest');
      expect(app.manifest, isNotNull);
      // SDK half: the same manifest through the built SDK's `validate`
      // command in a node child process (as sdk_interop_test does). A
      // missing build fails, it never skips.
      final root = _repoRoot();
      expect(
        File('${root.path}/packages/plugin_sdk/dist/cli.js').existsSync(),
        isTrue,
        reason:
            'packages/plugin_sdk/dist/cli.js is missing: run '
            '`npm --prefix packages/plugin_sdk ci`',
      );
      final tmp = Directory.systemTemp.createTempSync('golpo-secret-sdk-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/manifest.json').writeAsStringSync(jsonEncode(manifest));
      final sdk = await Process.run('node', [
        '${root.path}/packages/plugin_sdk/bin/golpo-plugin.js',
        'validate',
        tmp.path,
      ]);
      expect(
        sdk.exitCode,
        0,
        reason: 'the SDK rejected the manifest: ${sdk.stdout}${sdk.stderr}',
      );
    })
    ..define('the SDK types make its use a compile error naming API 1.1', (
      ctx,
      args,
    ) {
      // Compile-time half: the SDK's type fixture for a plugin declaring 1.0
      // that calls host.settings.secret. scripts/test-types.mjs (part of the
      // SDK's `npm test` and `make check`) requires this fixture and checks
      // that the error it marks is really produced.
      final root = _repoRoot();
      const dir = 'packages/plugin_sdk/test-types/wrong-shape/settings-secret';
      final grants = File('${root.path}/$dir/grants.d.ts').readAsStringSync();
      expect(grants, contains("apiVersion: '1.0'"));
      final plugin = File('${root.path}/$dir/plugin.ts').readAsStringSync();
      expect(plugin, contains('host.settings.secret('));
      expect(
        plugin,
        contains('// @wrong: NotInApiMinor<"secret", "1.1", "1.0">'),
      );
      final script = File(
        '${root.path}/packages/plugin_sdk/scripts/test-types.mjs',
      ).readAsStringSync();
      expect(
        RegExp(
          r'REQUIRED_WRONG = \[[^\]]*'
          "'settings-secret'",
        ).hasMatch(script),
        isTrue,
        reason: 'test-types.mjs no longer requires the settings-secret fixture',
      );
    })
    ..define('a plugin declaring apiVersion {string}', (ctx, args) {
      expect(ctx['runtime'], isNull, reason: 'the plugin is already loaded');
      final parsed = ApiVersion.tryParse(args[0]! as String);
      expect(parsed, isNotNull, reason: 'not an API version: ${args[0]}');
      ctx['declared'] = parsed;
    })
    ..define('the plugin reads host.settings.secret', (ctx, args) async {
      final read = await _read(ctx, 'host.settings.secret');
      ctx['secret.reader'] = read['type'];
      ctx['call.error'] = null;
      // "it receives undefined" reads `result`: null is the wire form.
      ctx['result'] = read['type'] == 'undefined' ? null : read['type'];
    })
    ..define('it is a function', (ctx, args) {
      expect(ctx['secret.reader'], 'function');
    })
    ..define('host.apiVersion is {string}', (ctx, args) async {
      final read = await _read(ctx, 'host.apiVersion');
      expect(read, {'type': 'string', 'value': args[0]});
    })
    ..define('a plugin that declares the secret setting {string}', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      w.declared.add(
        SettingField(
          key: args[0]! as String,
          label: args[0]! as String,
          type: SettingType.secret,
          defaultValue: '',
        ),
      );
    })
    ..define('a plugin that declares the setting {string} of type {string}', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      final type = _type(args[1]! as String);
      w.declared.add(
        SettingField(
          key: args[0]! as String,
          label: args[0]! as String,
          type: type,
          defaultValue: switch (type) {
            SettingType.boolean => false,
            SettingType.integer => 0,
            SettingType.enumeration => 'direct',
            SettingType.string || SettingType.secret => '',
          },
          options: type == SettingType.enumeration
              ? const [
                  SettingOption(value: 'direct', label: 'Direct'),
                  SettingOption(value: 'torbox', label: 'TorBox'),
                ]
              : const [],
        ),
      );
    })
    ..define('the user has set {string} to {string}', (ctx, args) async {
      final w = await _world(ctx);
      final key = args[0]! as String;
      if (w.field(key).type == SettingType.secret) {
        await w.secrets.write(_thePlugin, key, args[1]);
      } else {
        await w.settings.set(_thePlugin, key, args[1]);
      }
    })
    ..define('the plugin reads the secret {string}', (ctx, args) async {
      final w = await _world(ctx);
      await _attempt(ctx, () => w.call('settings.secret', [args[0]]));
    })
    ..define('the plugin reads all settings and the setting {string}', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      ctx['secret.all'] = await w.call('settings.all', const []);
      ctx['secret.get'] = await w.call('settings.get', [args[0]]);
    })
    ..define('the result of all settings has no {string} member', (ctx, args) {
      final all = ctx['secret.all'];
      expect(all, isA<Map<String, Object?>>());
      expect((all! as Map<String, Object?>).containsKey(args[0]), isFalse);
    })
    ..define('reading the setting {string} gives null', (ctx, args) {
      expect(ctx['secret.get'], isNull);
    })
    ..define('the plugin reads the secret {string} and logs a message that '
        'contains it', (ctx, args) async {
      final w = await _world(ctx);
      final key = args[0]! as String;
      ctx['secret.logged'] = await w.secrets.read(_thePlugin, key);
      final result = await w.runPlugin(
        'async function search(query) {\n'
            "  const key = await host.settings.secret('$key');\n"
            "  host.log.info('the key ' + key + ' was used');\n"
            '  return { results: [], read: key !== null };\n'
            '}\n',
        'x',
      );
      expect(result, containsPair('read', true));
    })
    ..define('the stored log entry shows {string} in its place', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      final text = await w.storedLogs();
      final value = ctx['secret.logged']! as String;
      expect(text, contains('the key ${args[0]} was used'));
      expect(text, isNot(contains(value)));
    })
    ..define('the plugin\'s getDownload fails with {string} and a message '
        'that contains the secret {string}', (ctx, args) async {
      final w = await _world(ctx);
      final code = args[0]! as String;
      final key = args[1]! as String;
      ctx['secret.logged'] = await w.secrets.read(_thePlugin, key);
      final result = await w.runGetDownload(
        'async function getDownload(id) {\n'
        "  const key = await host.settings.secret('$key');\n"
        "  throw host.PluginError('$code', 'the provider refused ' + key);\n"
        '}\n',
      );
      expect(result.errorOrNull?.code.wireName, code, reason: '$result');
    })
    ..define('the activity log has one entry from Golpo for getDownload that '
        'names {string} and shows {string} in place of the secret', (
      ctx,
      args,
    ) async {
      final w = await _world(ctx);
      final value = ctx['secret.logged']! as String;
      final entries = await w.logs.export(_thePlugin);
      final host = [
        for (final e in entries)
          if (e.fromHost && e.entryPoint == 'getDownload') e,
      ];
      expect(host, hasLength(1));
      expect(host.single.message, contains(args[0]! as String));
      expect(host.single.message, contains('the provider refused ${args[1]}'));
      expect(await w.storedLogs(), isNot(contains(value)));
    })
    ..define('the user exports a library backup', (ctx, args) async {
      final w = await _world(ctx);
      ctx['secret.backup'] = await w.exportBackup();
    })
    ..define('no file in the backup contains {string}', (ctx, args) async {
      final w = await _world(ctx);
      final bytes = (ctx['secret.backup']! as File).readAsBytesSync();
      final text = String.fromCharCodes(bytes);
      // A real backup, stored uncompressed: entry names are visible.
      expect(text, contains('sections/settings.json'));
      expect(text, isNot(contains(args[0]! as String)));
      // The value is still set: it lives only in the keychain.
      final key = w.declared
          .firstWhere((f) => f.type == SettingType.secret)
          .key;
      expect(await w.secrets.read(_thePlugin, key), args[0]);
      final rows = await w.db
          .customSelect('SELECT * FROM plugin_settings')
          .get();
      expect(rows.map((r) => '${r.data}').join(), isNot(contains(args[0])));
    });
}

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
