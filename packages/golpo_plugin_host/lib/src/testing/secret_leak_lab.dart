/// TEST SUPPORT ONLY (`package:golpo_plugin_host/testing.dart`).
///
/// A device for the secret-leak proofs of add-librivox-debrid task 3.4: a
/// listener's API keys must not leave the keychain by any export path.
///
/// Everything a leak could pass through is real: the library database is a
/// file (`golpo.db`, opened with the app's features), the keys are written
/// with the real [SecretSettingsStore] into an in-memory keychain, a real
/// QuickJS plugin reads them through the real `host.settings.secret`, logs
/// them and sends them in a URL query, a header and a request body through
/// the real fetch service and secure HTTP client to the hermetic HTTPS
/// harness, which answers with an error that echoes them back. The plugin
/// log is the real [PluginLogStore]; the backup is written by the real
/// [BackupExporter] with the app's sections and the real zlib deflater.
///
/// [SecretScan] then looks for the keys, in every encoding a path could
/// apply, in every byte of every file the device wrote, and inside every
/// compressed backup entry. A scan that cannot fail proves nothing, so the
/// tests also scan text that does contain the keys (the wire, the server's
/// echo, a store with redaction switched off).
///
/// The sentinels are placeholders, never a real key.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'https_harness.dart';

/// The plugin of the lab.
const leakPluginId = 'org.example.debrid';

/// The host the lab plugin may reach.
const leakHost = 'api.example.org';

/// The value of the `torboxApiKey` secret setting.
const leakKeyA = 'TEST-KEY';

/// The value of the `premiumizeApiKey` secret setting: characters that a
/// URL, a header and base64 each write differently.
const leakKeyB = 'TEST KEY/b+c=9&x?y';

/// The settings the lab plugin declares.
final List<SettingField> leakSettings = [
  SettingField(
    key: 'downloadRoute',
    label: 'Route',
    type: SettingType.enumeration,
    defaultValue: 'direct',
    options: [
      const SettingOption(value: 'direct', label: 'Direct'),
      const SettingOption(value: 'torbox', label: 'TorBox'),
    ],
  ),
  SettingField(
    key: 'torboxApiKey',
    label: 'TorBox API key',
    type: SettingType.secret,
    defaultValue: '',
  ),
  SettingField(
    key: 'premiumizeApiKey',
    label: 'Premiumize API key',
    type: SettingType.secret,
    defaultValue: '',
  ),
];

// ===========================================================================
// The scan.

/// Finds secrets in bytes, in the forms a path could write them.
final class SecretScan {
  SecretScan(Iterable<String> secrets)
    : forms = {for (final s in secrets) s: secretForms(s)};

  /// The forms to look for, by secret.
  final Map<String, Map<String, String>> forms;

  /// The forms of [secret], by name: as it is, percent-encoded (component
  /// and form style), base64 and base64url at the three byte alignments a
  /// value inside longer text can have, and hex in both cases.
  static Map<String, String> secretForms(String secret) {
    final bytes = utf8.encode(secret);
    final out = <String, String>{
      'raw': secret,
      'percent': Uri.encodeComponent(secret),
      'percent-lower': Uri.encodeComponent(secret)
          .replaceAllMapped(RegExp('%[0-9A-F]{2}'), (m) => m[0]!.toLowerCase()),
      'form': Uri.encodeQueryComponent(secret),
      'hex': [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
          .join(),
      'HEX': [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')]
          .join()
          .toUpperCase(),
    };
    for (var k = 0; k < 3; k++) {
      // The part of the base64 text that does not depend on what comes
      // before the value: the whole characters made of the value's bits.
      final padded = [...List.filled(k, 0x41), ...bytes];
      final start = (k * 8 + 5) ~/ 6;
      final end = (padded.length * 8) ~/ 6;
      final std = base64.encode(padded).substring(start, end);
      final url = base64Url.encode(padded).substring(start, end);
      out['base64+$k'] = std;
      out['base64url+$k'] = url;
    }
    return out;
  }

  /// Names of the forms found in [bytes], as `secret/form` (empty: clean).
  List<String> find(List<int> bytes) {
    // Latin-1 keeps every byte as one character, so a form written as UTF-8
    // bytes can be searched as text.
    final text = latin1.decode(bytes);
    return [
      for (final e in forms.entries)
        for (final f in e.value.entries)
          if (f.value.length >= 6 &&
              text.contains(latin1.decode(utf8.encode(f.value))))
            '${e.key}/${f.key}',
    ];
  }

  /// Names of the forms found in [text].
  List<String> findInText(String text) => find(utf8.encode(text));

  /// `path: found` for every file under [dir] (recursively) that holds a
  /// secret, and for every entry inside a zip file that does.
  Future<List<String>> findInFiles(Directory dir) async {
    final hits = <String>[];
    await for (final f in dir.list(recursive: true, followLinks: false)) {
      if (f is! File) continue;
      final bytes = await f.readAsBytes();
      final rel = f.path.substring(dir.path.length);
      for (final h in find(bytes)) {
        hits.add('$rel: $h');
      }
      if (_isZip(bytes)) {
        for (final e in readZipEntries(bytes).entries) {
          for (final h in find(e.value)) {
            hits.add('$rel!${e.key}: $h');
          }
        }
      }
    }
    return hits;
  }
}

bool _isZip(Uint8List b) =>
    b.length > 4 && b[0] == 0x50 && b[1] == 0x4b && b[2] == 3 && b[3] == 4;

/// The decompressed bytes of every entry of a zip archive, by name.
Map<String, Uint8List> readZipEntries(Uint8List zip) {
  final data = ByteData.sublistView(zip);
  var end = zip.length - 22;
  while (end >= 0 && data.getUint32(end, Endian.little) != 0x06054b50) {
    end--;
  }
  if (end < 0) throw const FormatException('No end of central directory');
  var count = data.getUint16(end + 10, Endian.little);
  var p = data.getUint32(end + 16, Endian.little);
  if (count == 0xFFFF || p == 0xFFFFFFFF) {
    final eocd64 = data.getUint64(end - 20 + 8, Endian.little);
    count = data.getUint64(eocd64 + 32, Endian.little);
    p = data.getUint64(eocd64 + 48, Endian.little);
  }
  final out = <String, Uint8List>{};
  for (var i = 0; i < count; i++) {
    final method = data.getUint16(p + 10, Endian.little);
    final csize = data.getUint32(p + 20, Endian.little);
    final nameLen = data.getUint16(p + 28, Endian.little);
    final extraLen = data.getUint16(p + 30, Endian.little);
    final commentLen = data.getUint16(p + 32, Endian.little);
    final local = data.getUint32(p + 42, Endian.little);
    final name = utf8.decode(zip.sublist(p + 46, p + 46 + nameLen));
    final lName = data.getUint16(local + 26, Endian.little);
    final lExtra = data.getUint16(local + 28, Endian.little);
    final start = local + 30 + lName + lExtra;
    final raw = Uint8List.sublistView(zip, start, start + csize);
    out[name] = method == 0
        ? raw
        : Uint8List.fromList(ZLibDecoder(raw: true).convert(raw));
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}

// ===========================================================================
// The plugin.

/// `search({ text })`, by mode. Reads both keys with `host.settings.secret`.
const leakPluginSource = r'''
function bytes(s) {
  var e = encodeURIComponent(s), b = [];
  for (var i = 0; i < e.length; i++) {
    if (e[i] === '%') { b.push(parseInt(e.substr(i + 1, 2), 16)); i += 2; }
    else b.push(e.charCodeAt(i));
  }
  return b;
}
function b64(s) {
  var T = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
  var b = bytes(s), out = '';
  for (var i = 0; i < b.length; i += 3) {
    var n = (b[i] << 16) | ((b[i + 1] || 0) << 8) | (b[i + 2] || 0);
    out += T[(n >> 18) & 63] + T[(n >> 12) & 63] +
      (i + 1 < b.length ? T[(n >> 6) & 63] : '=') +
      (i + 2 < b.length ? T[n & 63] : '=');
  }
  return out;
}
function hex(s) {
  return bytes(s).map(function (x) { return (x < 16 ? '0' : '') + x.toString(16); }).join('');
}
async function search(q, page) {
  var a = await host.settings.secret('torboxApiKey');
  var b = await host.settings.secret('premiumizeApiKey');
  var mode = q.text;
  if (mode === 'logs-hex') {
    host.log.info('hex ' + hex(a) + ' ' + hex(b));
    return { items: [] };
  }
  if (mode === 'logs') {
    host.log.info('key is ' + a + ' and ' + b);
    host.log.warn('GET https://api.example.org/v1/list?token=' + encodeURIComponent(b) + '&k=' + encodeURIComponent(a));
    host.log.info('header X-Api-Key: ' + b);
    host.log.info('b64 ' + b64(a) + ' ' + b64(b));
    host.log.info('with fields', { key: a, nested: { second: b, list: [a, b] } });
    host.log.error('multi\nline ' + a + '\n' + b);
    return { items: [] };
  }
  var url = 'https://api.example.org/v1/echo?token=' + encodeURIComponent(a) + '&k2=' + encodeURIComponent(b);
  var get = await host.fetch(url, { headers: { 'X-Api-Key': b } });
  host.log.info('GET answered ' + get.status + ' ' + get.body);
  var post = await host.fetch('https://api.example.org/v1/echo', {
    method: 'POST',
    headers: { 'X-Api-Key': a, 'Content-Type': 'application/json' },
    body: JSON.stringify({ apikey: a, second: b }),
  });
  host.log.info('POST answered ' + post.status + ' ' + post.body);
  if (mode === 'echo-reported') throw host.PluginError('auth-required', post.body.slice(0, 190));
  if (mode === 'echo-plain') throw new Error(get.body);
  return { items: [] };
}
async function getDetails(id) { return null; }
''';

// ===========================================================================
// The device.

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
  ]) async => [
    for (final r
        in await db
            .customSelect(
              sql,
              variables: [for (final p in parameters) Variable<Object>(p)],
            )
            .get())
      r.data,
  ];
}

/// See the library comment.
final class SecretLeakLab {
  SecretLeakLab._(this.dir, this.dbFile, this.db, this.server);

  /// Builds the device in a fresh temporary folder. Call [close] when done.
  /// [source], [capabilities] and [network] replace the lab plugin's code
  /// (default [leakPluginSource]), capabilities (`search`) and allowlist
  /// (default [leakHost] only), for a proof that needs another entry point.
  /// [timeouts] are those of its requests, [logClock] the time of its log.
  static Future<SecretLeakLab> create({
    String source = leakPluginSource,
    Set<PluginCapability> capabilities = const {PluginCapability.search},
    List<String> network = const [leakHost],
    SecureHttpTimeouts timeouts = const SecureHttpTimeouts(),
    Clock logClock = const SystemClock(),
  }) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final dir = Directory.systemTemp.createTempSync('golpo-secret-leak-');
    final dbFile = File('${dir.path}/golpo.db');
    final db = LibraryDatabase(NativeDatabase(dbFile));
    final server = await HttpsHarness.start();
    final lab = SecretLeakLab._(dir, dbFile, db, server);
    await lab._wire(source, capabilities, network, timeouts, logClock);
    return lab;
  }

  final Directory dir;
  final File dbFile;
  final LibraryDatabase db;
  final HttpsHarness server;

  final keychain = InMemorySecureKeyValueStore();
  final registry = InMemorySecretRegistry();
  final table = GatewayPluginTable();
  late final LibraryFeatureRegistry features;
  late final SecretSettingsStore secrets;
  late final LibraryPluginSettingsStore pluginSettings;
  late final PluginLogStore logs;

  /// Writes the entries of the requests made for the plugin, as the app does.
  late final PluginRequestLog requests;
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  late final PluginSettingsService settingsService;

  /// The text the fake server answered with, in order (for the controls).
  final echoes = <String>[];

  var _closed = false;

  List<SettingField>? _declared(String id) =>
      id == leakPluginId ? leakSettings : null;

  Future<void> _wire(
    String source,
    Set<PluginCapability> caps,
    List<String> network,
    SecureHttpTimeouts timeouts,
    Clock logClock,
  ) async {
    // The app's features, as `libraryFeatureRegistryProvider` builds them.
    features = LibraryFeatureRegistry()
      ..register(playbackLibraryFeature(database: () => db))
      ..register(pluginLibraryFeature())
      ..register(companionLibraryFeature(database: () => db));
    for (final id in const ['playback', 'plugin']) {
      final feature = id == 'plugin'
          ? pluginLibraryFeature()
          : playbackLibraryFeature(database: () => db);
      for (final step in feature.steps) {
        await step.apply(_Ctx(db));
      }
    }
    secrets = SecretSettingsStore(
      store: keychain,
      secrets: registry,
      declarations: _declared,
    );
    pluginSettings = LibraryPluginSettingsStore(db, declarations: _declared);
    settingsService = PluginSettingsService(
      store: pluginSettings,
      declarations: _declared,
      secrets: secrets,
    );
    logs = PluginLogStore(db, secrets: registry, clock: logClock);
    requests = PluginRequestLog(logs);
    final fetch = PluginFetchService(
      pluginId: leakPluginId,
      client: server.client(network, timeouts: timeouts),
      appVersion: '1.0.0',
      secrets: registry,
      requests: requests,
      resultLimitBytes: null,
    );
    final router = HostServiceRouter()
      ..addAll(settingsService.hostMembers)
      ..addAll({'fetch': fetch.handle});
    scheduler = PluginScheduler(
      hostDispatcher: router,
      logSink: logs,
      secrets: registry,
      // As `PluginHost` does: every stored secret is registered before the
      // plugin's code runs.
      beforeLoad: secrets.preloadSecrets,
      signInFlavour: SignInFlavour.open,
    );
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: logs,
      secrets: registry,
    );
    server.on('https://$leakHost/v1/echo', (r) {
      // The server's log of what it received, answered as an error.
      final got = server.requests.last;
      final text =
          'denied: query=${r.uri.query} header=${got.header('x-api-key')} '
          'body=${utf8.decode(got.body)}';
      echoes.add(text);
      r.response
        ..statusCode = 401
        ..write(text);
      return r.response.close();
    });
    final file = File('${dir.path}/plugin.js')..writeAsStringSync(source);
    await scheduler.register(
      PluginBundle(
        pluginId: leakPluginId,
        capabilities: caps,
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        apiVersion: const ApiVersion(1, 1),
        networkDomains: network,
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: leakPluginId,
        capabilities: caps,
        allowlist: DomainAllowlist.parse(network),
      ),
    );
  }

  /// What the user does in Settings: types both keys (through the real
  /// store, as the settings row does) and sets an ordinary setting.
  Future<void> setKeys() async {
    await secrets.write(leakPluginId, 'torboxApiKey', ' $leakKeyA ');
    await secrets.write(leakPluginId, 'premiumizeApiKey', leakKeyB);
    await pluginSettings.set(leakPluginId, 'downloadRoute', 'torbox');
  }

  /// What the app keeps besides the plugin: settings rows, a book, progress.
  Future<void> addLibraryContent() async {
    final settings = DriftSettingsStore(db);
    await settings.setString('theme.mode', 'dark');
    await settings.setString('library.sort', 'title');
    await settings.setString('downloads.network.$leakPluginId', 'wifi');
    final repo = DriftLibraryRepository(db, features: features);
    await repo.createBook(
      const NewBook(
        title: 'Beacon Second Reader',
        author: 'A. Reader',
        files: [NewBookFile(relativePath: 'part1.mp3', durationMs: 60000)],
      ),
    );
  }

  /// `search` through the real gateway.
  Future<GatewayResult<PluginSearchPage>> search(String mode) =>
      gateway.search(leakPluginId, PluginSearchQuery(text: mode));

  /// One backup file, written by the real exporter with the app's sections
  /// and the real deflater, into the lab folder.
  Future<File> exportBackup() async {
    final registry = BackupSectionRegistry();
    features.registerBackupSections(registry);
    final storage = Directory('${dir.path}/storage')..createSync();
    final out = Directory('${dir.path}/backups')..createSync();
    const fs = IoImportFileSystem();
    final exporter = BackupExporter(
      library: DriftLibraryRepository(db, features: features),
      progress: DriftProgressStore(db),
      settings: DriftSettingsStore(db),
      storage: StorageResolver(FixedStorageRoot(storage.path)),
      sourceFileSystem: fs,
      now: DateTime.now,
      appVersion: '1.0.0+1',
      schemaVersion: LibraryDatabase.currentSchemaVersion,
      registry: registry,
      deflater: createIoZipDeflater,
    );
    final result = await exporter.export(
      BackupDestination(
        fileSystem: fs,
        path: '${out.path}/golpo-backup.zip',
        freeSpaceBytes: () async => null,
      ),
    );
    if (result is! BackupExported) {
      throw StateError('the backup was not written: $result');
    }
    return File(result.path);
  }

  /// Flushes the log buffer to the database.
  Future<void> flushLogs() => logs.flush();

  /// Closes everything, so the database file is complete on disk.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await scheduler.dispose();
    await logs.dispose();
    await db.close();
    await server.close();
  }

  /// Closes the device and deletes its folder.
  Future<void> dispose() async {
    await close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
