/// The plugin host as one object: composition from injected platform pieces,
/// the start sequence and disposal (task 8.4 of add-plugin-runtime; design
/// "App wiring", W1, W2 and W5).
///
/// **Composition (W1).** [PluginHost] builds every host object itself from
/// what only the platform can provide: the library database, the install
/// root, the first-party keys loader, the shipped revocation list loader, the
/// bundled-plugin catalog, the secure key-value store, the sign-in presenter,
/// the connectivity probe, the app version and the sign-in flavour. It is pure
/// Dart (no Flutter), so the whole start sequence runs headless in tests.
/// The stores that survive a restart are the database ones: suspensions
/// (`LibrarySuspensionStore`), the account cache
/// (`LibraryPluginAccountCache`), settings (`LibraryPluginSettingsStore`),
/// the credit ledger, cookies, storage, logs and the seeding marker.
///
/// **Start ([start], W2).** In this order, once (later calls return the same
/// future):
///
/// 1. Load the first-party keys. A product build holding the TEST ONLY
///    development key (whether the loader refused it with
///    [PlaceholderFirstPartyKeyError] or handed it over) stops here as
///    [PluginHostUnavailable] with [releaseKeyRefusedReason]: nothing is
///    recovered, installed, seeded or loaded (W5). Any other key failure is
///    [PluginHostUnavailable] with [keysUnreadableReason].
/// 2. Load the shipped revocation list bytes (a failure loads null, which the
///    revocation service treats as "no list": every plugin is blocked rather
///    than run unchecked).
/// 3. Compose the objects, then `startPluginHost`: installer `recover()`,
///    remover `finishPendingRemovals()`, revocation load and enforce, state
///    `reconcile()` (only now is any plugin registered with the scheduler).
///    A failure here is [PluginHostUnavailable] with [startFailedReason].
/// 4. Bundled seeding (W5): `seedOnFirstLaunch()` on every start, then a
///    state refresh of every plugin it installed or updated. With
///    [BundledPluginMode.offer] it only updates installed bundled plugins
///    and installs none; [PluginHost.installOffered] does, one at a time. A failure or a
///    problem is reported to the `onProblem` sink (the app log) and does not
///    fail the start.
///
/// **Gateway calls wait for the start.** Nothing outside this object can
/// reach the gateway (or any other host object) before [start] has
/// completed: the getters throw [StateError] until then, and the app
/// obtains the host only through the [PluginHostReady] handle that [start]
/// completes with, so a call made while the host starts waits for that
/// future.
///
/// **Removal.** [remove] runs the remover (whose `unpublish` is the services
/// directory's `forget`) and then refreshes the state. Each removal wipe
/// first waits, bounded by [removeSignOutGrace] (the removal's own grace),
/// until the host-service work of every request the plugin made before it
/// was forgotten has ended (`HostServicesDirectory.settled`), so a shared-service write in flight
/// cannot land after the wipe.
///
/// **Dispose ([dispose]).** Waits for a running start, then fails every host
/// request in flight, stops following revocation changes, cancels the
/// account and credit sequences, closes the state stream, cancels every call
/// and unloads every runtime (scheduler), and flushes and closes the stores.
/// The database, the secure store and the presenter are the caller's.
library;

import 'dart:async';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';

import 'enrichment/book_enrichment_service.dart';
import 'enrichment/book_metadata_store.dart';
import 'enrichment/enrichment_cover_fetcher.dart';
import 'gateway/account_service.dart';
import 'gateway/content_key_store.dart';
import 'gateway/credit_ledger.dart';
import 'gateway/library_account_cache.dart';
import 'gateway/plugin_gateway.dart';
import 'install/bundled_plugins.dart';
import 'install/consent_request.dart';
import 'install/install_layout.dart';
import 'install/install_outcome.dart';
import 'install/install_source.dart';
import 'install/installed_plugins.dart';
import 'install/installer.dart';
import 'install/plugin_state.dart';
import 'install/remove.dart';
import 'install/secret_settings_update.dart';
import 'install/update.dart';
import 'logging/log_store.dart';
import 'logging/request_log.dart';
import 'logging/secret_registry.dart';
import 'policy.dart';
import 'runtime/host_bridge.dart';
import 'runtime/library_suspension_store.dart';
import 'runtime/plugin_scheduler.dart';
import 'samples/sample_fetcher.dart';
import 'services/host_service_router.dart';
import 'services/host_services_directory.dart';
import 'services/library_plugin_settings_store.dart';
import 'services/plugin_cookie_jar.dart';
import 'services/plugin_crypto_service.dart';
import 'services/plugin_fetch_service.dart';
import 'services/plugin_settings_service.dart';
import 'services/plugin_storage_service.dart';
import 'services/secret_settings_store.dart';
import 'services/secure_key_value_store.dart';
import 'services/secure_storage_service.dart';
import 'services/sign_in_callback.dart';
import 'services/sign_in_presenter.dart';
import 'services/sign_in_service.dart';
import 'trust/first_party_keys.dart';
import 'trust/plugin_locks.dart';
import 'trust/revocation_enforcer.dart';
import 'trust/revocation_service.dart';
import 'trust/trust_store.dart';

/// Loads the shipped first-party keys (the app parses its asset with
/// `FirstPartyKeys.ofApp`). May throw; [PlaceholderFirstPartyKeyError] means
/// a product build was given the TEST ONLY key.
typedef FirstPartyKeysLoader = Future<FirstPartyKeys> Function();

/// Loads the shipped `revoked.json` bytes; null (or a throw) when they
/// cannot be read.
typedef ShippedRevocationLoader = Future<List<int>?> Function();

/// Receives what the host reports for the app log: a fixed [message] and,
/// when there is one, the error behind it.
typedef PluginHostProblemSink = void Function(
  String message, [
  Object? error,
  StackTrace? stack,
]);

/// The reason of a product build whose first-party key is the TEST ONLY
/// development placeholder (W5).
const String releaseKeyRefusedReason =
    'Built-in plugins are not signed for release';

/// The reason when the first-party keys could not be loaded.
const String keysUnreadableReason = 'The plugin signing keys could not be read';

/// The reason when the start sequence failed before seeding (database,
/// install root).
const String startFailedReason = 'Plugin storage could not be opened';

/// The reason of a host disposed before its start finished.
const String hostClosedReason = 'The plugin host was closed';

/// What [PluginHost.start] produced: a running host or why there is none.
/// A failed start is data, never an exception thrown into a screen.
sealed class PluginHostHandle {
  const PluginHostHandle();
}

/// The host started; [host]'s objects may be used.
final class PluginHostReady extends PluginHostHandle {
  const PluginHostReady(this.host, {required this.revocation, this.seeding});

  final PluginHost host;

  /// The revocation load and the state of every installed plugin after it.
  final RevocationStart revocation;

  /// What bundled seeding did; null when it failed as a whole (reported).
  final BundledSeedReport? seeding;

  @override
  String toString() => 'PluginHostReady($seeding)';
}

/// The host could not start; [reason] is fixed text for the screens,
/// [error] the cause for the app log.
final class PluginHostUnavailable extends PluginHostHandle {
  const PluginHostUnavailable(this.reason, {this.error});

  final String reason;
  final Object? error;

  @override
  String toString() => 'PluginHostUnavailable($reason)';
}

/// The plugin host. See the library documentation.
final class PluginHost implements EnrichmentPlugins {
  /// [root] is the install root (`<application support>/plugins/`; created
  /// when missing). [productBuild] defaults to whether this is a release
  /// build; [httpClientFor] to the system resolver and pinned connector (tests
  /// replace it).
  /// [bundledUpdateConsent] is what the update path asks for a newer bundled
  /// version that needs approval (default: decline, so it is held for the
  /// Plugins screens). [signInFlavour] is the app's flavour: it picks the
  /// callback scheme of every sign-in, which must be the one the app's
  /// platform build registers. [bundledPlugins] says whether a start installs the
  /// bundled plugins (the default) or only offers them.
  PluginHost({
    required LibraryDatabase database,
    required this._root,
    required FirstPartyKeysLoader firstPartyKeys,
    required ShippedRevocationLoader revocationList,
    required this.catalog,
    required this._secureStore,
    required SignInPresenter signInPresenter,
    required this._appVersion,
    this._connectivity = const AlwaysOnline(),
    required SignInFlavour signInFlavour,
    this._productBuild = isProductBuild,
    PluginHttpClientFactory? httpClientFor,
    ConsentHook? bundledUpdateConsent,
    this.bundledPlugins = BundledPluginMode.seed,
    this._library,
    this._storageRoot,
    this._onProblem,
  }) : _db = database,
       _loadKeys = firstPartyKeys,
       _loadRevocation = revocationList,
       _presenter = signInPresenter,
       _flavour = signInFlavour,
       _clientFor = httpClientFor,
       _updateConsent = bundledUpdateConsent;

  final LibraryDatabase _db;
  final Directory _root;
  final FirstPartyKeysLoader _loadKeys;
  final ShippedRevocationLoader _loadRevocation;
  final SecureKeyValueStore _secureStore;
  final SignInPresenter _presenter;
  final String _appVersion;
  final ConnectivityProbe _connectivity;
  final SignInFlavour _flavour;
  final bool _productBuild;
  final PluginHttpClientFactory? _clientFor;
  final ConsentHook? _updateConsent;
  final LibraryRepository? _library;
  final StorageRoot? _storageRoot;
  final PluginHostProblemSink? _onProblem;

  /// The bundled packages of this build.
  final BundledPluginCatalog catalog;

  /// Whether a start installs the bundled plugins or only offers them.
  final BundledPluginMode bundledPlugins;

  Future<PluginHostHandle>? _start;
  _Parts? _parts;
  var _ready = false;
  var _disposed = false;

  // -------------------------------------------------------------------------
  // The objects the app uses (after a successful start only).

  _Parts get _p {
    final parts = _parts;
    if (!_ready || parts == null || _disposed) {
      throw StateError('The plugin host is not running');
    }
    return parts;
  }

  /// Typed, capability-gated plugin calls.
  PluginGateway get gateway => _p.gateway;

  /// The state of every installed plugin, enable and disable.
  PluginStateService get state => _p.state;

  /// The install records.
  InstalledPluginStore get installed => _p.installed;

  /// The installer (its same-id installs go through the update path).
  PluginInstaller get installer => _p.updater.installer;

  /// The update path.
  PluginUpdater get updater => _p.updater;

  /// The remover; prefer [remove], which also refreshes the state.
  PluginRemover get remover => _p.remover;

  /// The bundled seeder; prefer [restoreBuiltIns], which refreshes.
  BundledPluginSeeder get seeder => _p.seeder;

  /// The bundled seeding marker.
  BundledSeedStore get seeds => _p.seeds;

  /// Host-owned content keys of downloaded books, stored under
  /// `golpo.book.<bookId>.key`, for the downloader and the player; plugins
  /// never reach them.
  ContentKeyStore get contentKeys => _p.gateway.contentKeys!;

  /// Accounts of account plugins.
  PluginAccountService get accounts => _p.accounts;

  /// Credit balance monitoring and alerts.
  CreditLedger get creditLedger => _p.creditLedger;

  /// Plugin settings (read, write, change stream).
  LibraryPluginSettingsStore get settings => _p.settings;

  /// The `secret` setting values in the platform keychain (the settings
  /// screen's Set, Replace and Remove; removal and update wipes).
  SecretSettingsStore get secretSettings => _p.secretSettings;

  /// Plugin logs.
  PluginLogStore get logs => _p.logs;

  /// Writes the entries of requests made for a plugin. The app uses it for
  /// the ones its own engines make (samples it streams, downloads).
  PluginRequestLog get requests => _p.requests;

  /// The runtimes (suspensions, resume).
  PluginScheduler get scheduler => _p.scheduler;

  /// The revocation list in force.
  RevocationService get revocation => _p.revocation;

  /// The per-plugin host services directory.
  HostServicesDirectory get services => _p.directory;

  /// Every secret registered for redaction.
  SecretRegistry get secrets => _p.secrets;

  /// The import-time enrichment service (design W10); null when the host was
  /// built without a library repository (tests).
  BookEnrichmentService? get enrichment => _p.enrichment;

  /// A search result's cover, downloaded by the host under [pluginId]'s own
  /// allowlist (HTTPS, no cookies, at most [SearchCoverLimits.maxBytes]) and
  /// re-encoded; null for anything else (off the allowlist, failed, too
  /// large, not an image, host not running or built without a storage
  /// root). Never throws, and never requests a host outside the allowlist.
  Future<CoverImage?> downloadResultCover(String pluginId, Uri url) async {
    final p = _parts;
    if (!_ready || p == null || _disposed) return null;
    return p.resultCovers?.download(pluginId, url);
  }

  /// Gives library book [bookId] the cover at [url] of plugin [pluginId] when
  /// the book has none, through the same checked fetcher as
  /// [downloadResultCover] (the plugin's allowlist, HTTPS, 2 MB, image
  /// check, re-encode). False when nothing was set. Never throws.
  Future<bool> fillBookCover(String bookId, String pluginId, Uri url) async {
    final p = _parts;
    final library = _library;
    if (!_ready || p == null || _disposed || library == null) return false;
    return await p.resultCovers?.fillCover(library, bookId, pluginId, url) ??
        false;
  }

  /// The sample at [url] of plugin [pluginId] as a temporary file, downloaded
  /// under the plugin's own allowlist with every rule of `host.fetch` and
  /// within [SampleLimits]; null when it was refused or failed, or when the
  /// host is not running. Remove the file with [SampleFetcher.discard].
  /// Never throws.
  Future<File?> downloadSample(
    String pluginId,
    Uri url, {
    Future<void>? cancelled,
  }) async {
    final p = _parts;
    if (!_ready || p == null || _disposed) return null;
    return p.samples.download(pluginId, url, cancelled: cancelled);
  }

  /// Logs that the device's player streamed the sample at [url] of
  /// [pluginId] by itself ([played]) or could not. Golpo sees no status and
  /// no sizes of such a request. Never throws.
  void logStreamedSample(String pluginId, Uri url, {required bool played}) {
    final p = _parts;
    if (!_ready || p == null || _disposed) return;
    p.requests
        .begin(pluginId: pluginId, purpose: RequestPurpose.sample, url: '$url')
        .handedToSystem(
          played
              ? 'The device\'s player opened the sample by itself; Golpo does '
                    'not see the answer'
              : 'The device\'s player opened the sample by itself and could '
                    'not play it',
          stage: played ? null : RequestStage.reading,
          cause: played ? null : 'player-failed',
        );
  }

  /// Ids of the installed plugins that declare `metadata` and are enabled and
  /// not suspended now, in display-name order; empty before the host runs.
  @override
  Future<List<String>> metadataPluginIds() async {
    final p = _parts;
    if (!_ready || p == null || _disposed) return const [];
    final found = <(String name, String id)>[];
    for (final status in p.state.all()) {
      if (status.state is! PluginEnabled || status.suspension != null) {
        continue;
      }
      final manifest = p.state.manifestOf(status.pluginId);
      if (manifest == null ||
          !manifest.capabilities.contains(PluginCapability.metadata)) {
        continue;
      }
      found.add((manifest.name, status.pluginId));
    }
    found.sort((a, b) {
      final byName = a.$1.toLowerCase().compareTo(b.$1.toLowerCase());
      return byName != 0 ? byName : a.$2.compareTo(b.$2);
    });
    return [for (final f in found) f.$2];
  }

  // -------------------------------------------------------------------------
  // Operations that keep the state service in step.

  /// Installs from [source] and re-evaluates the plugin's state.
  Future<InstallOutcome> install(
    InstallSource source, {
    required ConsentHook consent,
    InstallCancellation? cancellation,
  }) async {
    final p = _p;
    final outcome = await p.updater.installer.install(
      source,
      consent: consent,
      cancellation: cancellation,
    );
    switch (outcome) {
      case Installed(:final plugin):
        await p.state.refresh(plugin.pluginId);
      case Updated(:final plugin):
        await p.state.refresh(plugin.pluginId);
      default:
        break;
    }
    return outcome;
  }

  /// Removes [pluginId] (see `PluginRemover`) and drops it from the state.
  Future<RemoveOutcome> remove(String pluginId) async {
    final p = _p;
    final outcome = await p.remover.remove(pluginId);
    await p.state.refresh(pluginId);
    return outcome;
  }

  /// "Restore built-in plugins": installs every bundled plugin that is not
  /// installed now, and re-evaluates those.
  Future<BundledSeedReport> restoreBuiltIns() async {
    final p = _p;
    final report = await p.seeder.restoreBuiltIns();
    await _refreshSeeded(p, report);
    return report;
  }

  /// The newer bundled version of each installed plugin, by plugin id. A
  /// version with no new access is applied at launch, so what stays here waits
  /// for the user's approval. Empty when the catalog cannot be read.
  Future<Map<String, String>> bundledUpdates() async {
    final List<BundledPluginPackage> packages;
    try {
      packages = await catalog.packages();
    } on Object {
      return const {};
    }
    final installed = {
      for (final (id, v) in await _p.installed.idsAndVersions()) id: v,
    };
    return {
      for (final package in packages)
        if (installed[package.id] case final have?
            when BundledPluginSeeder.isNewerBundled(package.version, have))
          package.id: package.version,
    };
  }

  /// Updates [pluginId] to its newer bundled version, asking [consent] (see
  /// [BundledPluginSeeder.updateBundled]). Null when nothing newer is bundled.
  Future<InstallOutcome?> updateBundled(
    String pluginId, {
    required ConsentHook consent,
  }) async {
    final p = _p;
    final result = await p.seeder.updateBundled(pluginId, consent: consent);
    if (result == null) return null;
    await p.state.refresh(pluginId);
    return result.outcome;
  }

  /// Installs the bundled plugin [pluginId] after [consent] accepted it, and
  /// re-evaluates its state (see [BundledPluginSeeder.installOffered]).
  Future<BundledSeedResult> installOffered(
    String pluginId, {
    required ConsentHook consent,
    InstallCancellation? cancellation,
  }) async {
    final p = _p;
    final result = await p.seeder.installOffered(
      pluginId,
      consent: consent,
      cancellation: cancellation,
    );
    await _refreshSeeded(p, BundledSeedReport([result]));
    return result;
  }

  // -------------------------------------------------------------------------
  // Start and dispose.

  /// Runs the start sequence once. See the library documentation.
  Future<PluginHostHandle> start() => _start ??= _run();

  Future<PluginHostHandle> _run() async {
    if (_disposed) return const PluginHostUnavailable(hostClosedReason);
    final FirstPartyKeys keys;
    try {
      keys = await _loadKeys();
    } on PlaceholderFirstPartyKeyError catch (e) {
      return PluginHostUnavailable(releaseKeyRefusedReason, error: e);
    } on Object catch (e, s) {
      _report('The first-party keys could not be loaded', e, s);
      return PluginHostUnavailable(keysUnreadableReason, error: e);
    }
    // Defence in depth: keys built without the product check must not be
    // trusted by a release build either.
    if (_productBuild && keys.isDevelopmentPlaceholder) {
      return PluginHostUnavailable(
        releaseKeyRefusedReason,
        error: PlaceholderFirstPartyKeyError(),
      );
    }
    List<int>? shipped;
    try {
      shipped = await _loadRevocation();
    } on Object catch (e, s) {
      _report('The shipped revocation list could not be read', e, s);
    }
    if (_disposed) return const PluginHostUnavailable(hostClosedReason);

    final _Parts parts;
    final RevocationStart revocation;
    try {
      if (!_root.existsSync()) _root.createSync(recursive: true);
      parts = _parts = _compose(keys);
      revocation = await startPluginHost(
        installer: parts.updater.installer,
        remover: parts.remover,
        enforcer: parts.enforcer,
        shippedList: shipped,
      );
      await parts.logs.detail.load();
    } on Object catch (e, s) {
      _report('The plugin host could not start', e, s);
      await _teardown();
      return PluginHostUnavailable(startFailedReason, error: e);
    }
    for (final failure in revocation.load.failures) {
      _report('Revocation list: ${failure.name}');
    }

    BundledSeedReport? seeding;
    try {
      seeding = await parts.seeder.seedOnFirstLaunch();
      await _refreshSeeded(parts, seeding);
      for (final problem in seeding.problems) {
        _report(
          'Bundled plugin ${problem.pluginId} was not seeded: '
          '${problem.status.name}',
          seeding.catalogError,
        );
      }
    } on Object catch (e, s) {
      _report('Bundled plugins could not be seeded', e, s);
    }

    if (_disposed) return const PluginHostUnavailable(hostClosedReason);
    _ready = true;
    return PluginHostReady(this, revocation: revocation, seeding: seeding);
  }

  Future<void> _refreshSeeded(_Parts p, BundledSeedReport report) async {
    for (final r in report.results) {
      if (r.status == BundledSeedStatus.installed ||
          r.status == BundledSeedStatus.updateHandled) {
        await p.state.refresh(r.pluginId);
      }
    }
  }

  /// Stops the host. See the library documentation. Idempotent.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final start = _start;
    if (start != null) await start;
    _ready = false;
    await _teardown();
  }

  Future<void> _teardown() async {
    final p = _parts;
    _parts = null;
    if (p == null) return;
    Future<void> step(String name, Future<void> Function() body) async {
      try {
        await body();
      } on Object catch (e, s) {
        _report('Plugin host shutdown: $name failed', e, s);
      }
    }

    await step('services', p.directory.dispose);
    await step('revocation', p.enforcer.dispose);
    await step('accounts', p.accounts.dispose);
    await step('credits', p.creditLedger.dispose);
    await step('state', p.state.dispose);
    await step('scheduler', p.scheduler.dispose);
    await step('settings', p.settings.close);
    await step('logs', p.logs.dispose);
    await step('revocation list', p.revocation.close);
  }

  void _report(String message, [Object? error, StackTrace? stack]) =>
      _onProblem?.call(message, error, stack);

  _Parts _compose(FirstPartyKeys keys) {
    final db = _db;
    final secrets = InMemorySecretRegistry();
    final logs = PluginLogStore(db, secrets: secrets);
    final requests = PluginRequestLog(logs);
    final suspensions = LibrarySuspensionStore(db);
    final dispatcher = _ForwardingDispatcher();
    // Made below; the scheduler only calls the hook once a plugin loads.
    late final PluginSecureStorageService secureStorage;
    late final SecretSettingsStore secretSettings;
    final scheduler = PluginScheduler(
      hostDispatcher: dispatcher,
      logSink: logs,
      secrets: secrets,
      signInFlavour: _flavour,
      store: suspensions,
      // Log redaction knows the plugin's stored secrets before its code
      // runs (secure storage and secret settings; both never throw).
      beforeLoad: (id) async {
        await secureStorage.preloadSecrets(id);
        await secretSettings.preloadSecrets(id);
        // Finishes an update's deletion that failed (never throws).
        try {
          await secretSettings.deleteUndeclared(id);
        } on Object {
          // Tried again at the next load.
        }
      },
    );
    final revocation = RevocationService(
      db,
      firstParty: keys,
      refusedKeyIds: _productBuild ? testOnlyKeyIds : const {},
    );
    final trust = TrustStore(
      db,
      firstParty: keys,
      isRevoked: revocation.isKeyRevoked,
    );
    final installed = InstalledPluginStore(db);
    final state = PluginStateService(
      store: installed,
      layout: InstallLayout(_root),
      scheduler: scheduler,
      revocation: RevocationPolicy(
        service: revocation,
        locks: PluginLockStore(db),
      ),
    );
    final settings = LibraryPluginSettingsStore(
      db,
      declarations: (id) => state.manifestOf(id)?.settings,
    );
    final storage = PluginStorageService(db);
    secureStorage = PluginSecureStorageService(
      store: _secureStore,
      secrets: secrets,
    );
    secretSettings = SecretSettingsStore(
      store: _secureStore,
      secrets: secrets,
      declarations: (id) => state.manifestOf(id)?.settings,
    );
    final cookies = PluginCookieStore(db, secrets: secrets);
    final shared = HostServiceRouter()
      ..addAll(storage.hostMembers)
      ..addAll(secureStorage.handlers)
      ..addAll(
        PluginSettingsService(
          store: settings,
          declarations: (id) => state.manifestOf(id)?.settings,
          secrets: secretSettings,
        ).hostMembers,
      )
      ..addAll(PluginCryptoService().hostMembers)
      ..addAll(
        SignInService(
          presenter: _presenter,
          manifests: state.manifestOf,
          trust: installedTrustLookup(installed),
          flavour: _flavour,
          secrets: secrets,
          cookieStore: cookies,
          requests: requests,
          onCompleted: (id) =>
              scheduler.raiseGeneration(id, PluginGenerationCause.account),
        ).hostMembers,
      );
    final clientFor = _clientFor;
    final directory = clientFor == null
        ? HostServicesDirectory(
            plugins: state,
            records: installed.byId,
            changes: state.changes,
            shared: shared,
            appVersion: _appVersion,
            cookies: cookies,
            connectivity: _connectivity,
            secrets: secrets,
            requests: requests,
          )
        : HostServicesDirectory(
            plugins: state,
            records: installed.byId,
            changes: state.changes,
            shared: shared,
            appVersion: _appVersion,
            cookies: cookies,
            clientFor: clientFor,
            connectivity: _connectivity,
            secrets: secrets,
            requests: requests,
          );
    dispatcher.target = directory;
    final creditLedger = CreditLedger(
      suspender: scheduler.suspend,
      store: LibraryCreditLedgerStore(db),
      logSink: logs,
    );
    final gateway = PluginGateway(
      scheduler: scheduler,
      plugins: state,
      logSink: logs,
      secrets: secrets,
      creditLedger: creditLedger,
      contentKeys: ContentKeyStore(store: _secureStore, secrets: secrets),
    );
    final accounts = PluginAccountService(
      gateway: gateway,
      cache: LibraryPluginAccountCache(db),
      wipers: [
        PluginSessionWiper(removeStepSecureStorage, secureStorage.clear),
        PluginSessionWiper(removeStepCookies, (id) async {
          await cookies.deleteForPlugin(id);
        }),
      ],
    );
    final updater = PluginUpdater(
      db: db,
      trustStore: trust,
      root: _root,
      isPackageRevoked: revocation.isPackageRevoked,
      isPluginRevoked: revocation.isPluginRevoked,
      reservedIds: catalog.reservedIds,
      wipeLeftoverSecrets: (manifest) async {
        await secureStorage.deleteForPlugin(manifest.id);
        await secretSettings.deleteAll(
          manifest.id,
          // A keychain that cannot list its items relies on these.
          knownKeys: [
            for (final f in manifest.settings)
              if (f.type == SettingType.secret) f.key,
          ],
        );
      },
      hooks: [
        PluginUpdateHook('state', (event) async {
          await state.refresh(event.pluginId);
        }),
        secretSettingsUpdateHook(
          secretSettings: secretSettings,
          settings: settings,
        ),
      ],
    );
    final bookMetadata = LibraryBookMetadataStore(db);
    final wipes = [
      for (final wipe in standardWipes(
        secureStorage: secureStorage,
        storage: storage,
        cookies: cookies,
        settings: settings,
        logs: logs,
        secretSettings: secretSettings,
        secrets: secrets,
        credits: creditLedger,
        suspensions: suspensions,
        bookMetadata: bookMetadata,
      ))
        RemovalWipe(wipe.name, (id) async {
          await directory
              .settled(id)
              .timeout(removeSignOutGrace, onTimeout: () {});
          await wipe.wipe(id);
        }),
    ];
    final remover = PluginRemover(
      db: db,
      root: _root,
      trustStore: trust,
      scheduler: scheduler,
      wipes: wipes,
      accounts: accounts,
      unpublish: directory.forget,
    );
    final seeds = BundledSeedStore(db);
    final updateConsent = _updateConsent;
    final seeder = updateConsent == null
        ? BundledPluginSeeder(
            installer: updater.installer,
            catalog: catalog,
            store: seeds,
            mode: bundledPlugins,
          )
        : BundledPluginSeeder(
            installer: updater.installer,
            catalog: catalog,
            store: seeds,
            mode: bundledPlugins,
            updateConsent: updateConsent,
          );
    final enforcer = RevocationEnforcer(
      revocation: revocation,
      state: state,
      onError: (e, s) => _report('Revocation could not be applied', e, s),
    );
    final library = _library;
    final storageRoot = _storageRoot;
    final BookEnrichmentService? enrichment = library == null
        ? null
        : BookEnrichmentService(
            library: library,
            plugins: this,
            lookup: gateway.lookupMetadata,
            store: bookMetadata,
            covers: storageRoot == null
                ? null
                : _coverFetcher(installed, storageRoot, requests),
            onError: (e, s) => _report('Metadata lookup failed', e, s),
          );
    return _Parts(
      resultCovers: storageRoot == null
          ? null
          : _coverFetcher(
              installed,
              storageRoot,
              requests,
              SearchCoverLimits.maxBytes,
            ),
      enrichment: enrichment,
      samples: _sampleFetcher(installed, requests),
      secrets: secrets,
      logs: logs,
      requests: requests,
      scheduler: scheduler,
      revocation: revocation,
      installed: installed,
      state: state,
      settings: settings,
      secretSettings: secretSettings,
      cookies: cookies,
      directory: directory,
      creditLedger: creditLedger,
      gateway: gateway,
      accounts: accounts,
      updater: updater,
      remover: remover,
      seeds: seeds,
      seeder: seeder,
      enforcer: enforcer,
    );
  }
}

/// Downloads covers through each plugin's own allowlisted client (W11).
extension on PluginHost {
  EnrichmentCoverFetcher _coverFetcher(
    InstalledPluginStore installed,
    StorageRoot storageRoot,
    PluginRequestLog requests, [
    int maxBytes = enrichmentCoverMaxBytes,
  ]) {
    final allowlistOf = _allowlistsOf(installed);
    final clientFor = _clientFor;
    return clientFor == null
        ? EnrichmentCoverFetcher(
            allowlistOf: allowlistOf,
            storageRoot: storageRoot,
            maxBytes: maxBytes,
            requests: requests,
          )
        : EnrichmentCoverFetcher(
            allowlistOf: allowlistOf,
            storageRoot: storageRoot,
            clientFor: clientFor,
            maxBytes: maxBytes,
            requests: requests,
          );
  }

  SampleFetcher _sampleFetcher(
    InstalledPluginStore installed,
    PluginRequestLog requests,
  ) {
    final allowlistOf = _allowlistsOf(installed);
    final clientFor = _clientFor;
    return clientFor == null
        ? SampleFetcher(allowlistOf: allowlistOf, requests: requests)
        : SampleFetcher(
            allowlistOf: allowlistOf,
            clientFor: clientFor,
            requests: requests,
          );
  }

  static PluginAllowlistLookup _allowlistsOf(InstalledPluginStore installed) =>
      (id) async {
        final record = await installed.byId(id);
        return record == null
            ? null
            : DomainAllowlist.fromManifest(record.manifest);
      };
}

/// Lets the scheduler be built before the directory it dispatches to (the
/// directory needs the state service, which needs the scheduler). Nothing
/// is registered with the scheduler before the target is set.
final class _ForwardingDispatcher implements HostDispatcher {
  HostDispatcher? target;

  @override
  Future<Object?> dispatch(HostRequest request) {
    final to = target;
    if (to == null) {
      return Future.error(
        const HostCallError(
          'plugin-fault',
          'the plugin cannot use the host now',
          reason: directoryClosedReason,
        ),
      );
    }
    return to.dispatch(request);
  }
}

/// Every object of one running host.
final class _Parts {
  _Parts({
    required this.resultCovers,
    required this.enrichment,
    required this.samples,
    required this.secrets,
    required this.logs,
    required this.requests,
    required this.scheduler,
    required this.revocation,
    required this.installed,
    required this.state,
    required this.settings,
    required this.secretSettings,
    required this.cookies,
    required this.directory,
    required this.creditLedger,
    required this.gateway,
    required this.accounts,
    required this.updater,
    required this.remover,
    required this.seeds,
    required this.seeder,
    required this.enforcer,
  });

  final EnrichmentCoverFetcher? resultCovers;
  final BookEnrichmentService? enrichment;
  final SampleFetcher samples;
  final SecretRegistry secrets;
  final PluginLogStore logs;
  final PluginRequestLog requests;
  final PluginScheduler scheduler;
  final RevocationService revocation;
  final InstalledPluginStore installed;
  final PluginStateService state;
  final LibraryPluginSettingsStore settings;
  final SecretSettingsStore secretSettings;
  final PluginCookieStore cookies;
  final HostServicesDirectory directory;
  final CreditLedger creditLedger;
  final PluginGateway gateway;
  final PluginAccountService accounts;
  final PluginUpdater updater;
  final PluginRemover remover;
  final BundledSeedStore seeds;
  final BundledPluginSeeder seeder;
  final RevocationEnforcer enforcer;
}
