/// A rig for the plugin-management steps of task PLG-513: the real updater
/// and installer, state service, scheduler, gateway, account service and
/// remover, with every per-plugin store real, over an in-memory database and
/// a scratch root that survive [restart] (an app restart builds the services
/// anew over the same database and files).
///
/// The host dispatcher is the rig's own: it answers every host request with
/// nothing, fails it with a network error while [RigDispatcher.offline] is
/// set, and parks it while [RigDispatcher.hold] is set (a call "in flight").
/// Packages are built with TEST ONLY keys (tools/plugin-fixtures labels).
///
/// [ManagementRig.start] with `bundled: true` installs through the bundled
/// route both flavours share (add-open-distribution task 1.18): [install]
/// and [source] hand the installer a [BundledPluginSource] and [package]
/// signs with the TEST ONLY first-party key, so the same scenarios run in
/// the store flavour, which refuses every other install source.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, Variable, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:plugin_fixtures/generator.dart'
    show firstPartyLabel, pinnedLabel;

import 'package_signer.dart';
import 'zip_builder.dart';

const _endless = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 120),
);

/// The API the rig's host supports unless a restart says otherwise.
const rigHostApi = HostApiSupport(major: 1, minor: 5);

const _token = 'tok-SECRET-value-0123456789';
const _cookie = 'COOKIE-SECRET-value-0123456789';

/// One plugin that searches (`wait` makes two host requests), reports a
/// signed-in account and signs out through a host request, so a sign-out
/// fails exactly when the dispatcher is offline. The first item's id names
/// the version, so a result shows which version ran.
String rigPluginSource(String version) =>
    '''
async function search(q, page) {
  if (q.text === 'wait') { await host.fetch('first'); await host.fetch('after'); }
  return { items: [{ id: 'v$version', title: 'T', authors: ['A'], availability: 'free' }] };
}
async function getDetails(id) { return null; }
async function getAccount() {
  return { signedIn: true, displayName: 'Ann', ownedCount: 1 };
}
async function signIn() { return undefined; }
async function acquire() { return { status: 'owned' }; }
async function signOut() { await host.fetch('logout'); return null; }
''';

/// Answers host requests as the scenario's network allows.
final class RigDispatcher implements HostDispatcher {
  /// Fail every request with a network error.
  bool offline = false;

  /// Park every request (never answered).
  bool hold = false;

  final requests = <HostRequest>[];
  final _arrived = StreamController<HostRequest>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    _arrived.add(request);
    if (hold) return Completer<Object?>().future;
    if (offline) {
      return Future<Object?>.error(const HostCallError('network', 'offline'));
    }
    return Future<Object?>.value();
  }

  List<HostRequest> of(String id) => [
    for (final r in requests)
      if (r.pluginId == id) r,
  ];

  /// Completes when plugin [id] has made [count] requests.
  Future<HostRequest> waitFor(String id, [int count = 1]) async {
    if (of(id).length < count) {
      await _arrived.stream.firstWhere((_) => of(id).length >= count);
    }
    return of(id)[count - 1];
  }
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

/// The rig. Call [close] at the end.
final class ManagementRig {
  ManagementRig._(
    this.tmp,
    this.root,
    this.db,
    this.firstPartyKey,
    this.publisher,
    this.firstParty, {
    required this.bundled,
  });

  /// [bundled]: install through the bundled route (see the library comment).
  static Future<ManagementRig> start({bool bundled = false}) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final tmp = Directory.systemTemp.createTempSync('golpo-management-');
    final root = Directory('${tmp.path}/root')..createSync();
    final db = LibraryDatabase(NativeDatabase.memory());
    for (final step in pluginLibraryFeature().steps) {
      await step.apply(_Ctx(db));
    }
    final fp = await TestSigningKey.fromLabel(firstPartyLabel);
    final rig = ManagementRig._(
      tmp,
      root,
      db,
      fp,
      await TestSigningKey.fromLabel(pinnedLabel),
      FirstPartyKeys.of([fp.key], productBuild: false),
      bundled: bundled,
    );
    rig._build(rigHostApi);
    return rig;
  }

  final Directory tmp;
  final Directory root;
  final LibraryDatabase db;
  final TestSigningKey firstPartyKey;

  /// The TEST ONLY key the plugins are published with.
  final TestSigningKey publisher;
  final FirstPartyKeys firstParty;

  /// Whether [install] and [source] use the bundled route.
  final bool bundled;

  final keychain = InMemorySecureKeyValueStore();
  final dispatcher = RigDispatcher();
  final syncState = InMemoryProgressSyncState();
  late final LibraryPluginSettingsStore settings = LibraryPluginSettingsStore(
    db,
    declarations: (_) => [
      SettingField(
        key: 'quality',
        label: 'Quality',
        type: SettingType.enumeration,
        defaultValue: 'high',
        options: const [
          SettingOption(value: 'high', label: 'High'),
          SettingOption(value: 'low', label: 'Low'),
        ],
      ),
    ],
  );

  late InMemorySecretRegistry secrets;
  late PluginScheduler scheduler;
  late LibrarySuspensionStore suspensionStore;
  late LibraryPluginAccountCache accountCache;
  late PluginStateService state;
  late PluginGateway gateway;
  late PluginSecureStorageService secure;
  late PluginStorageService storage;
  late PluginCookieStore cookies;
  late PluginLogStore logs;
  late TrustStore trust;
  late PluginUpdater updater;
  late PluginAccountService accounts;
  late LibraryCreditLedgerStore creditStore;
  late CreditLedger credits;
  late PluginRemover remover;
  late HostApiSupport hostApi;

  PluginInstaller get installer => updater.installer;
  InstalledPluginStore get installed => installer.installed;

  void _build(HostApiSupport api) {
    hostApi = api;
    secrets = InMemorySecretRegistry();
    suspensionStore = LibrarySuspensionStore(db);
    accountCache = LibraryPluginAccountCache(db);
    scheduler = PluginScheduler(
      store: suspensionStore,
      runtimeFactory: (bundle, observer) => PluginRuntime(
        bundle,
        limits: _endless,
        hostDispatcher: dispatcher,
        observer: observer,
        signInFlavour: SignInFlavour.open,
      ),
      signInFlavour: SignInFlavour.open,
    );
    state = PluginStateService(
      store: InstalledPluginStore(db),
      layout: InstallLayout(root),
      scheduler: scheduler,
      hostApi: api,
    );
    gateway = PluginGateway(scheduler: scheduler, plugins: state);
    secure = PluginSecureStorageService(store: keychain, secrets: secrets);
    storage = PluginStorageService(db);
    cookies = PluginCookieStore(db, secrets: secrets);
    logs = PluginLogStore(db, secrets: secrets);
    trust = TrustStore(db, firstParty: firstParty);
    updater = PluginUpdater(
      db: db,
      trustStore: trust,
      root: root,
      hostApi: api,
      hooks: [
        PluginUpdateHook('state', (event) async {
          await state.refresh(event.pluginId);
        }),
      ],
    );
    accounts = PluginAccountService(
      gateway: gateway,
      cache: accountCache,
      wipers: [
        PluginSessionWiper('secure-storage', secure.clear),
        PluginSessionWiper('cookies', (id) async {
          await cookies.deleteForPlugin(id);
        }),
      ],
    );
    creditStore = LibraryCreditLedgerStore(db);
    credits = CreditLedger(suspender: scheduler.suspend, store: creditStore);
    remover = PluginRemover(
      db: db,
      root: root,
      trustStore: trust,
      scheduler: scheduler,
      wipes: standardWipes(
        secureStorage: secure,
        storage: storage,
        cookies: cookies,
        settings: settings,
        logs: logs,
        progressSync: syncState,
        secrets: secrets,
        credits: credits,
        suspensions: suspensionStore,
        bookMetadata: LibraryBookMetadataStore(db),
      ),
      accounts: accounts,
      signOutBound: const Duration(milliseconds: 400),
    );
  }

  Future<void> _dispose() async {
    await state.dispose();
    await accounts.dispose();
    await logs.dispose();
    await scheduler.dispose();
  }

  /// The app quits and starts again, supporting [api]: the services are built
  /// anew over the same database and files and every plugin is evaluated.
  Future<Map<String, PluginState>> restart({HostApiSupport? api}) async {
    await _dispose();
    _build(api ?? hostApi);
    return state.reconcile();
  }

  Future<void> close() async {
    await _dispose();
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  }

  /// The package of [id] at [version] signed by [signer] (default: the
  /// publisher key, or the first-party key on the bundled route; none when
  /// [unsigned]).
  Future<Uint8List> package(
    String id, {
    String version = '1.2.0',
    TestSigningKey? signer,
    bool unsigned = false,
    String api = '1.0',
    List<String> network = const ['*.mockstore.test'],
  }) async => buildZip(
    await signedPackageEntries(
      unsigned ? null : signer ?? (bundled ? firstPartyKey : publisher),
      bundle: utf8.encode(rigPluginSource(version)),
      overrides: {
        'id': id,
        'apiVersion': api,
        'version': version,
        'capabilities': ['search', 'account'],
        'permissions': {
          'network': network,
          'signIn': ['login.mockstore.test'],
          'secureStorage': true,
        },
      },
    ),
  );

  /// A package of [id] whose stored bundle has one byte changed after the
  /// manifest's hash was computed.
  Future<Uint8List> damagedPackage(String id) async {
    final bundle = utf8.encode(rigPluginSource('1.2.0'));
    return buildZip(
      await signedPackageEntries(
        bundled ? firstPartyKey : publisher,
        bundle: bundle,
        storedBundle: [...bundle]..[0] ^= 0x01,
        overrides: {
          'id': id,
          'apiVersion': '1.0',
          'version': '1.2.0',
          'capabilities': ['search', 'account'],
          'permissions': {
            'network': ['*.mockstore.test'],
            'signIn': ['login.mockstore.test'],
            'secureStorage': true,
          },
        },
      ),
    );
  }

  /// What is left under the installer's `staging/` and `plugins/`.
  List<String> installResidue() => [
    for (final dir in [
      installer.layout.stagingDir,
      installer.layout.pluginsDir,
    ])
      if (dir.existsSync())
        for (final e in dir.listSync(recursive: true))
          e.path.substring(root.path.length),
  ];

  /// [bytes] as the rig's install source for plugin [id] at [version]: a
  /// package file, or on the bundled route the app build's bundled package.
  InstallSource source(String id, List<int> bytes, {String version = '1.2.0'}) {
    if (!bundled) return PackageBytesSource(bytes, name: '$id.golpo');
    final copy = Uint8List.fromList(bytes);
    return BundledPluginSource(
      BundledPluginPackage(
        id: id,
        version: version,
        open: () => Stream.value(Uint8List.fromList(copy)),
      ),
    );
  }

  /// Installs plugin [id] (accepting the consent) and starts it.
  Future<InstalledPlugin> install(
    String id, {
    String version = '1.2.0',
    String api = '1.0',
  }) async {
    final outcome = await installer.install(
      source(
        id,
        await package(id, version: version, api: api),
        version: version,
      ),
      consent: (_) async => ConsentDecision.accept,
    );
    if (outcome is! Installed) throw StateError('Not installed: $outcome');
    await state.refresh(id);
    return outcome.plugin;
  }

  /// Reads the account through the plugin, so it is known as signed in.
  Future<PluginAccountSnapshot> signIn(String id) async {
    final result = await accounts.refresh(id, force: true);
    if (result is! GatewaySuccess<PluginAccountSnapshot>) {
      throw StateError('The account could not be read: $result');
    }
    return result.value;
  }

  /// Writes something of [id] into every per-plugin store that a removal
  /// must wipe.
  Future<void> seed(String id) async {
    await storage.set(id, 'k', 'value-of-$id');
    await secure.set(id, 'token', '$_token-$id');
    await cookies.jarFor(id).setFromSignIn(
      Uri.parse('https://login.mockstore.test/'),
      [
        CapturedCookie(
          name: 'sid',
          value: '$_cookie-$id',
          expires: DateTime.now().toUtc().add(const Duration(days: 30)),
          secure: true,
        ),
      ],
    );
    await cookies.jarFor(id).flush();
    await settings.set(id, 'quality', 'high');
    logs.add(
      PluginLogEntry(
        pluginId: id,
        time: DateTime.now().toUtc(),
        level: PluginLogLevel.info,
        message: 'hello from $id',
      ),
    );
    await logs.flush();
  }

  /// What the stores that [seed] fills still hold for [id] (empty: clean).
  Future<List<String>> leftovers(String id) async {
    final left = <String>[];
    if ((await storage.keys(id)).isNotEmpty) left.add('storage');
    final items = keychain.items;
    if (items.containsKey('golpo.pluginindex.$id') ||
        items.containsKey('golpo.plugin.$id.token')) {
      left.add('keychain');
    }
    if (await cookies.jarFor(id).count() != 0) left.add('cookies');
    if ((await settings.valuesFor(id)).isNotEmpty) left.add('settings');
    if ((await logs.stats(id)).entries != 0) left.add('logs');
    if (secrets.matcherFor(id) != SecretMatcher.empty) left.add('secrets');
    if (await accountCache.load(id) != null) left.add('account-cache');
    return left;
  }

  /// Adds two downloaded books of plugin [id] to the library, and the
  /// host-owned content key of the first.
  Future<void> addBooks(String id) async {
    final now = DateTime.utc(2026, 12, 10);
    for (final book in ['book-1', 'book-2']) {
      await db
          .into(db.items)
          .insert(
            ItemsCompanion.insert(
              id: book,
              kind: ItemKind.book,
              title: 'Dracula $book',
              addedAt: now,
              sourceId: Value(id),
            ),
          );
      await db
          .into(db.bookParts)
          .insert(
            BookPartsCompanion.insert(
              id: '$book-part',
              bookId: book,
              partIndex: 0,
              relativePath: '$book/part1.mp3',
              durationMs: const Value(1000),
            ),
          );
    }
    keychain.seed('golpo.book.book-1.key', 'content-key-bytes');
  }

  /// Every row of every table that is not a plugin table (the library).
  Future<Map<String, String>> libraryTables() async {
    final names = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'plugin\\_%' ESCAPE '\\' "
          "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\' ORDER BY name",
        )
        .get();
    final out = <String, String>{};
    for (final n in names) {
      final name = n.read<String>('name');
      final rows = await db.customSelect('SELECT * FROM "$name"').get();
      out[name] = ([
        for (final r in rows) r.data.toString(),
      ]..sort()).join('\n');
    }
    return out;
  }

  /// The key-value rows of [id].
  Future<int> kvRows(String id) async =>
      (await db
              .customSelect(
                'SELECT 1 FROM plugin_kv WHERE plugin_id = ?',
                variables: [Variable<String>(id)],
              )
              .get())
          .length;

  /// Removes [id] the way the app does: the remover, then the state refresh.
  Future<RemoveOutcome> remove(String id) async {
    final outcome = await remover.remove(id);
    await state.refresh(id);
    return outcome;
  }
}
