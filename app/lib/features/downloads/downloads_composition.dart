/// The download pipeline in the app (task 3.37 of add-search-and-downloads;
/// design D8 to D14): ONE `DownloadManager` per provider scope, built once
/// the library database, the storage root, the network settings and the
/// plugin host are settled, launched once (reconcile, sweep, schedule) and
/// disposed with its provider.
///
/// What runs where: on Android every transfer runs in the WorkManager engine
/// ([AndroidTransferEngine], task 3.16, chosen by
/// [nativeTransferEngineBuilderProvider]), which goes on in the background
/// and is also the reconciler's [TransferRecoverySource] (work that finished
/// or still runs after the process died). Elsewhere (iOS until task 3.17,
/// hosts, tests) the foreground Dart engine ([HttpRangeEngine] with the
/// production [SecureTransferPolicy]) runs it and the reconciler gets no
/// recovery source: a transfer dies with the process and resumes from its
/// part file at the next launch.
///
/// Seams tests replace: [downloadsPluginSideProvider] (the gateway side) and
/// [downloadsOptionsProvider] (connection policy, connectivity, clock).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/companion_text/companion_text_composition.dart';
import 'package:golpo/features/downloads/android_progress_notification_providers.dart';
import 'package:golpo/features/downloads/download_notifier.dart';
import 'package:golpo/features/downloads/download_notifier_providers.dart';
import 'package:golpo/features/downloads/download_outcome_notifications_providers.dart';
import 'package:golpo/features/downloads/downloads_fix_actions.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/downloads_options.dart';
import 'package:golpo/features/downloads/live_activity_providers.dart';
import 'package:golpo/features/downloads/manager_downloads_controller.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/downloads/pending_downloads_providers.dart';
import 'package:golpo/features/downloads/transfer_engine_selection.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/download_handover_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/plugins/providers/plugin_host_port.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/downloads/android_transfer_engine.dart';
import 'package:golpo/platform/downloads/native_transfer_engine.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

export 'package:golpo/features/downloads/downloads_options.dart';

/// Writes a downloads problem to the app log (fixed text; no URL, header or
/// key ever reaches it).
void logDownloadsProblem(String message, [Object? error]) {
  debugPrint(
    error == null
        ? 'Golpo: downloads: $message'
        : 'Golpo: downloads: $message: ${error.runtimeType}',
  );
}

// ------------------------------------------------------------ plugin side

/// What the pipeline needs from the plugin host.
abstract interface class DownloadsPluginSide {
  /// `getDownload` for a refresh and for an entry after a restart (no book
  /// id: the gateway stores nothing).
  DescriptorSource get descriptors;

  /// `getDownload` for the first enqueue of an owned title (no book id).
  Future<StartDescriptorResult> startDescriptor(
    PluginTitle title,
    CancelToken cancel,
  );

  /// `getTextDownload` for a text the user chose (add-companion-texts
  /// task 1.17): fetched and validated by the same gateway the audiobooks
  /// use, then mapped for the manager.
  TextDescriptorPort get textDescriptors;

  /// Host-owned content keys, `golpo.book.<bookId>.key`.
  ContentKeyStore get contentKeys;

  /// The plugin's network allowlist from its manifest, or null.
  Future<DomainAllowlist?> allowlistOf(String pluginId);

  /// The id of each installed plugin whose record changed (an update, say):
  /// [allowlistOf] may answer something else now.
  Stream<String> get recordChanges;

  /// The plugin's display name, or null (the tab shows the id).
  Future<String?> displayNameOf(String pluginId);

  /// Gives the library book [bookId] the cover at [url] of [pluginId]
  /// through the host's checked cover fetcher (the plugin's allowlist, HTTPS,
  /// size and type limits). A cover never fails anything: no throw.
  Future<void> fillCover(String bookId, String pluginId, Uri url);

  /// Where the entries of the files' requests go (each plugin's activity
  /// log), or null.
  PluginRequestLog? get requestLog;
}

/// The plugin side over a running [PluginHost].
final class HostDownloadsPluginSide implements DownloadsPluginSide {
  HostDownloadsPluginSide(this._host)
    : descriptors = GatewayDescriptorSource(
        _host.gateway,
        hasAccount: (id) async => _hasAccount(_host, id),
      );

  /// Whether the plugin declares the `account` capability; true when it is
  /// not found (today's handling).
  static Future<bool> _hasAccount(PluginHost host, String pluginId) async {
    final record = await host.installed.byId(pluginId);
    return record == null ||
        record.manifest.capabilities.contains(PluginCapability.account);
  }

  final PluginHost _host;

  @override
  final DescriptorSource descriptors;

  @override
  late final TextDescriptorPort textDescriptors = GatewayTextDescriptorPort(
    _host.gateway,
  );

  @override
  ContentKeyStore get contentKeys => _host.contentKeys;

  @override
  Future<StartDescriptorResult> startDescriptor(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    final cancellation = CallCancellation();
    if (cancel.isCancelled) cancellation.cancel();
    cancel.onCancel(cancellation.cancel);
    // No book id: the gateway validates and stores nothing; the enqueuer
    // saves the key under the entry's book id (DownloadKeyWriter).
    final result = await _host.gateway.getDownload(
      title.pluginId,
      title.sourceId,
      cancellation: cancellation,
    );
    return switch (result) {
      GatewaySuccess(:final value) => StartDescriptorFetched(value),
      GatewayFailure(:final error) => StartDescriptorFailed(
        error.code.wireName,
        reason: error.reason,
        // A `rate-limited` retry time starts "Preparing download".
        retryAfterSeconds: error.retryAfterSeconds,
        // A plugin without an account is fixed in its settings.
        pluginHasAccount: await _hasAccount(_host, title.pluginId),
        // The validated provider and progress of a preparing answer (D15).
        preparing: error.preparing,
      ),
    };
  }

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async {
    final record = await _host.installed.byId(pluginId);
    return record == null
        ? null
        : DomainAllowlist.fromManifest(record.manifest);
  }

  @override
  Stream<String> get recordChanges => _host.state.changes
      .where((change) => change.status != null)
      .map((change) => change.pluginId);

  @override
  Future<String?> displayNameOf(String pluginId) async =>
      (await _host.installed.byId(pluginId))?.manifest.name;

  @override
  Future<void> fillCover(String bookId, String pluginId, Uri url) async {
    await _host.fillBookCover(bookId, pluginId, url);
  }

  @override
  PluginRequestLog? get requestLog => _host.requests;
}

/// The plugin side while plugins are unavailable: nothing can be fetched;
/// stored keys stay readable (same secure storage the host uses).
final class UnavailableDownloadsPluginSide implements DownloadsPluginSide {
  UnavailableDownloadsPluginSide({SecureKeyValueStore? secureStore})
    : contentKeys = ContentKeyStore(
        store: secureStore ?? FlutterSecureKeyValueStore(),
      );

  @override
  final ContentKeyStore contentKeys;

  @override
  DescriptorSource get descriptors => const _NoDescriptors();

  @override
  TextDescriptorPort get textDescriptors => const _NoTextDescriptors();

  @override
  Future<StartDescriptorResult> startDescriptor(
    PluginTitle title,
    CancelToken cancel,
  ) async => const StartDescriptorFailed('unavailable');

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async => null;

  @override
  Stream<String> get recordChanges => const Stream.empty();

  @override
  Future<void> fillCover(String bookId, String pluginId, Uri url) async {}

  @override
  PluginRequestLog? get requestLog => null;

  @override
  Future<String?> displayNameOf(String pluginId) async => null;
}

final class _NoTextDescriptors implements TextDescriptorPort {
  const _NoTextDescriptors();

  @override
  Future<StartDescriptorResult> fetch(
    TextDownloadChoice choice,
    CancelToken cancel,
  ) async => const StartDescriptorFailed('unavailable');
}

final class _NoDescriptors implements DescriptorSource {
  const _NoDescriptors();

  @override
  Future<DescriptorFetch> fetch(
    DownloadEntry entry,
    CancelToken cancel,
  ) async => const DescriptorFetchFailed(DescriptorFetchError.refused);
}

/// The plugin side of this scope: over the host once it started, else
/// [UnavailableDownloadsPluginSide]. Tests override it.
final downloadsPluginSideProvider = FutureProvider<DownloadsPluginSide>((
  ref,
) async {
  final handle = await ref.watch(pluginHostProvider.future);
  return handle is PluginHostReady
      ? HostDownloadsPluginSide(handle.host)
      : UnavailableDownloadsPluginSide();
});

/// Adapts the platform [DeviceFreeSpace] to the download manager's probe,
/// measuring [path]. An unknown figure throws, which the manager and the
/// footer both read as "unknown".
final class PathDownloadFreeSpace implements DownloadFreeSpaceProbe {
  PathDownloadFreeSpace(this._probe, this._path);

  final DeviceFreeSpace _probe;
  final String _path;

  @override
  Future<int> freeBytes() async {
    // Every reading is fresh: the platform probe reuses an answer for a few
    // seconds, which showed 199 GB free on a tablet with 64 MB left.
    _probe.forget();
    final bytes = await _probe.freeBytes(_path);
    if (bytes == null) throw StateError('free space unknown');
    return bytes;
  }

  @override
  Stream<void> get changes => _probe.changes;
}

// ------------------------------------------------------------- composition

/// Everything of the download pipeline, built once.
final class DownloadsComposition {
  DownloadsComposition._({
    required this.store,
    required this.manager,
    required this.controller,
    required this.plugins,
    required this.networkSettings,
    required this.textStarter,
    required this._closeEngine,
    required this._reconciler,
    required this._allowlists,
  }) {
    // An update may have added or removed hosts: a transfer that starts from
    // now on, also of a queued download, follows the new manifest.
    _recordChanges = plugins.recordChanges.listen((id) {
      if (_allowlists.containsKey(id)) {
        unawaited(_loadAllowlist(plugins, _allowlists, id));
      }
    });
  }

  /// Builds the pipeline over [database] with its files under
  /// `<storageRoot>/Downloads`; nothing runs until [launch].
  factory DownloadsComposition.build({
    required LibraryDatabase database,
    required StorageRoot storageRoot,
    required LibraryRepository repository,
    required DownloadNetworkSettings networkSettings,
    required DownloadsPluginSide plugins,
    required NetworkConnectivity connectivity,
    required void Function(String bookId) openBook,
    DownloadsOptions options = const DownloadsOptions(),
    ObservedDownloadStore? observedStore,
    LibraryCommitted? onLibraryCommitted,
    HandoffHandler? textHandoff,
    NativeTransferEngineBuilder? nativeEngine,
  }) {
    const fs = IoImportFileSystem();
    final clock = options.clock;
    final paths = DownloadPaths(
      p.join(storageRoot.path, downloadsDirectoryName),
    );
    final store =
        observedStore ??
        ObservedDownloadStore(DriftDownloadStore(database, clock: clock));
    final cleanup = DownloadCleanup(fs, paths);
    final allowlists = <String, DomainAllowlist>{};
    late final DownloadManager manager;
    final vault = ContentKeyVault(
      keys: plugins.contentKeys,
      descriptorFor: (entry) async => manager.descriptorOf(entry.id),
    );
    final importer = CompletedDownloadImporter(
      pipeline: ImportPipeline(
        repository: repository,
        metadataReader: options.metadataReader,
        storageRoot: storageRoot,
        fileSystem: fs,
        copyEngine: const IsolateCopyEngine(),
        hooks: ImportHooks(
          validateFile: ImportPreflight(
            fileSystem: fs,
            metadataReader: options.metadataReader,
          ).check,
        ),
      ),
      repository: repository,
      settings: DriftSettingsStore(database),
      fileSystem: fs,
    );
    final AddCompletedDownload addToLibrary = importer.addCompletedDownload;
    final handoff = HandoffRegistry()
      ..register(
        DownloadKind.audiobook,
        AudiobookHandoffHandler(
          addCompletedDownload:
              options.interceptHandoff?.call(addToLibrary) ?? addToLibrary,
          onLibraryCommitted: onLibraryCommitted,
          fillCover: plugins.fillCover,
        ),
      );
    // Companion texts (add-companion-texts 1.18, wired by 1.28).
    if (textHandoff != null) handoff.register(DownloadKind.text, textHandoff);
    // The platform's background engine when there is one (Android), else
    // the foreground Dart engine.
    final native = nativeEngine?.call(
      NativeEngineInputs(
        paths: paths,
        store: store,
        networkSettings: networkSettings,
      ),
    );
    final dartEngine = native == null
        ? HttpRangeEngine(
            policy: options.transferPolicy,
            clock: clock,
            files: options.partFiles,
            progressBytes: options.progressBytes,
          )
        : null;
    // Every transfer leaves an entry in its plugin's activity log.
    final requestLog = plugins.requestLog;
    final logged = requestLog == null
        ? null
        : LoggedTransferEngine(native ?? dartEngine!, requestLog);
    final TransferEngine engine = logged ?? native ?? dartEngine!;
    final recovery = native == null || requestLog == null
        ? null
        : LoggedTransferRecovery(native, requestLog, (id) async {
            final entry = (await store.find(id))?.entry;
            return entry == null
                ? null
                : (
                    pluginId: entry.pluginId,
                    isText: entry.kind == DownloadKind.text,
                  );
          });
    if (native is ChannelTransferEngine) {
      native.onFailedWhileAway = recovery?.failedWhileAway;
    }
    final source = plugins.descriptors;
    final probe = options.freeSpaceProbe;
    final freeSpace =
        options.freeSpace ??
        (probe == null ? null : PathDownloadFreeSpace(probe, storageRoot.path));
    manager = DownloadManager(
      store: store,
      engine: engine,
      clock: clock,
      paths: paths,
      finisher: VerifyingFileFinisher(paths: paths, keys: vault),
      handoff: handoff,
      // Unknown plugin: an empty allowlist, so every link is refused.
      allowlistFor: (pluginId) =>
          allowlists[pluginId] ?? DomainAllowlist.parse(const []),
      descriptorLookup: (entry) async {
        await _loadAllowlist(plugins, allowlists, entry.pluginId);
        final DescriptorFetch fetched;
        try {
          fetched = await source.fetch(entry, CancelToken());
        } on Object catch (e) {
          logDownloadsProblem('A descriptor could not be fetched', e);
          return null;
        }
        switch (fetched) {
          case DescriptorFetched(:final descriptor):
            return descriptor;
          case DescriptorFetchFailed():
            // An expired sign-in needs "Sign in", also after a restart.
            final account = accountAttentionOf(fetched);
            if (account != null) throw DescriptorLookupRefused(account);
            return null;
        }
      },
      // The tab asks before it cancels or removes; never a second time.
      confirmCancel: (_) async => true,
      cleanup: cleanup,
      keyVault: vault,
      descriptorRefresher: DescriptorRefresher(source, clock: clock),
      connectivity: connectivity,
      networkSettings: networkSettings,
      freeSpace: freeSpace,
    );
    final controller = ManagerDownloadsController(
      manager: manager,
      store: store,
      clock: clock,
      openBook: openBook,
      sourceName: plugins.displayNameOf,
      freeSpace: freeSpace,
    );
    final textStarter = TextDownloadStarter(
      descriptors: _AllowlistedTextDescriptors(plugins, allowlists),
      manager: DownloadManagerSink(manager),
    );
    return DownloadsComposition._(
      textStarter: textStarter,
      store: store,
      manager: manager,
      controller: controller,
      plugins: plugins,
      networkSettings: networkSettings,
      closeEngine: () async {
        await (native?.close ?? dartEngine!.close)();
        await logged?.close();
      },
      reconciler: DownloadReconciler(
        store: store,
        paths: paths,
        fileSystem: fs,
        fileRemover: cleanup,
        recovery: recovery ?? native,
      ),
      allowlists: allowlists,
    );
  }

  final DownloadStore store;
  final DownloadManager manager;
  final ManagerDownloadsController controller;
  final DownloadsPluginSide plugins;

  /// Starts a text download for a book (task 1.17): the descriptor through
  /// the gateway, then one `text` entry in [manager].
  final TextDownloadStarter textStarter;

  /// The manager's settings: the same object as
  /// `downloadNetworkSettingsProvider`, so a change in Settings re-runs the
  /// scheduler at once.
  final DownloadNetworkSettings networkSettings;

  /// Closes the engine: the Dart engine stops its transfers (part files
  /// kept); the native one only stops listening (its work goes on and is
  /// reconciled at the next launch).
  final Future<void> Function() _closeEngine;
  final DownloadReconciler _reconciler;
  final Map<String, DomainAllowlist> _allowlists;
  late final StreamSubscription<String> _recordChanges;
  Future<DownloadLaunchReport?>? _launch;

  /// Runs the launch sequence once (later calls share it): loads the
  /// allowlists of the plugins with entries, then reconcile, sweep and
  /// schedule. Never throws: a failure is logged and leaves the queue as
  /// stored (the tab still lists it).
  Future<DownloadLaunchReport?> launch() => _launch ??= () async {
    try {
      final pluginIds = {for (final e in await store.queue()) e.pluginId};
      for (final id in pluginIds) {
        await _loadAllowlist(plugins, _allowlists, id);
      }
      return await manager.launch(_reconciler);
    } on Object catch (e) {
      logDownloadsProblem('The download queue could not start', e);
      return null;
    }
  }();

  /// The descriptor of an owned title for its first enqueue; loads the
  /// plugin's allowlist first, so the transfer that follows has it.
  Future<StartDescriptorResult> startDescriptor(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    await _loadAllowlist(plugins, _allowlists, title.pluginId);
    return plugins.startDescriptor(title, cancel);
  }

  /// Stops the manager (after the launch, if one runs), then the engine
  /// (part files are kept) and the controller.
  Future<void> dispose() async {
    await _launch;
    await _recordChanges.cancel();
    await manager.dispose();
    await _closeEngine();
    controller.dispose();
  }
}

/// Loads the plugin's allowlist before its first text descriptor is used, so
/// the transfer that follows has it.
final class _AllowlistedTextDescriptors implements TextDescriptorPort {
  const _AllowlistedTextDescriptors(this._plugins, this._allowlists);

  final DownloadsPluginSide _plugins;
  final Map<String, DomainAllowlist> _allowlists;

  @override
  Future<StartDescriptorResult> fetch(
    TextDownloadChoice choice,
    CancelToken cancel,
  ) async {
    await _loadAllowlist(_plugins, _allowlists, choice.pluginId);
    return _plugins.textDescriptors.fetch(choice, cancel);
  }
}

Future<void> _loadAllowlist(
  DownloadsPluginSide plugins,
  Map<String, DomainAllowlist> into,
  String pluginId,
) async {
  try {
    final allowlist = await plugins.allowlistOf(pluginId);
    if (allowlist != null) into[pluginId] = allowlist;
  } on Object catch (e) {
    logDownloadsProblem('A plugin allowlist could not be read', e);
  }
}

/// [DownloadDescriptorPort] over the (future) composition.
final class _CompositionDescriptors implements DownloadDescriptorPort {
  const _CompositionDescriptors(this._composition);

  final Future<DownloadsComposition> _composition;

  @override
  Future<StartDescriptorResult> fetch(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    try {
      return await (await _composition).startDescriptor(title, cancel);
    } on Object catch (e) {
      logDownloadsProblem('Downloads are not available', e);
      return const StartDescriptorFailed('unavailable');
    }
  }
}

/// [DownloadEnqueueSink] over the (future) composition.
final class _CompositionSink implements DownloadEnqueueSink {
  const _CompositionSink(this._composition);

  final Future<DownloadsComposition> _composition;

  @override
  Future<EnqueueOutcome> enqueue(DownloadRequest request) async =>
      (await _composition).manager.enqueue(request);
}

/// [PreparingEntries] over the (future) composition: the preparing entries
/// of the app's one download queue. The first attach of a session tells the
/// notifier a download starts (the permission request), as an enqueue does.
final class _CompositionPreparing implements PreparingEntries {
  const _CompositionPreparing(this._composition, this._onAttach);

  final Future<DownloadsComposition> _composition;
  final void Function() _onAttach;

  Future<PreparingEntries> get _entries async =>
      ManagerPreparingEntries((await _composition).manager);

  @override
  Stream<void> get changes =>
      Stream.fromFuture(_composition)
          .asyncExpand((c) => c.manager.changes)
          .handleError((Object _) {});

  @override
  Future<PreparingEntry?> openEntryOf(PluginTitle title) async =>
      (await _entries).openEntryOf(title);

  @override
  Future<List<PreparingEntry>> preparing() async =>
      (await _entries).preparing();

  @override
  Future<PreparingEntry> begin(
    PluginTitle title, {
    required String bookTitle,
    String? author,
    PreparingDetail? detail,
    Uri? coverUrl,
    required DateTime at,
  }) async => (await _entries).begin(
    title,
    bookTitle: bookTitle,
    author: author,
    detail: detail,
    coverUrl: coverUrl,
    at: at,
  );

  @override
  Future<bool> update(
    String entryId,
    PreparingDetail? detail, {
    DateTime? figureSince,
  }) async =>
      (await _entries).update(entryId, detail, figureSince: figureSince);

  @override
  Future<EnqueueOutcome?> attach(
    String entryId,
    DownloadRequest request,
  ) async {
    _onAttach();
    return (await _entries).attach(entryId, request);
  }

  @override
  Future<bool> fail(
    String entryId, {
    required String reason,
    required String fix,
  }) async => (await _entries).fail(entryId, reason: reason, fix: fix);

  @override
  Future<bool> restart(String entryId, {required DateTime at}) async =>
      (await _entries).restart(entryId, at: at);

  @override
  Future<bool> remove(String entryId) async => (await _entries).remove(entryId);
}

/// [DownloadKeyWriter] over the host's [ContentKeyStore].
final class _ContentKeyWriter implements DownloadKeyWriter {
  const _ContentKeyWriter(this._composition);

  final Future<DownloadsComposition> _composition;

  @override
  Future<void> save(
    String bookId,
    PluginTitle title,
    DownloadDescriptor descriptor,
  ) async {
    final key = descriptor.contentKey;
    if (key == null) return;
    await (await _composition).plugins.contentKeys.save(
      bookId,
      key,
      pluginId: title.pluginId,
    );
  }
}

// --------------------------------------------------------------- providers

/// Opens a library book on the root navigator (`/library/book/:id`).
final downloadsOpenBookProvider = Provider<void Function(String bookId)>((ref) {
  final key = ref.watch(rootNavigatorKeyProvider);
  return (bookId) {
    final context = key.currentContext;
    if (context == null) return;
    unawaited(
      GoRouter.of(context)
          .pushNamed(libraryBookRouteName, pathParameters: {'id': bookId}),
    );
  };
});

/// Every change of any plugin's account: the one place the app learns that a
/// sign-in happened, whichever screen started it (the plugin detail screen,
/// Search, a book's page, the acquisition flow or the Downloads tab all end
/// in the account service of the host, which this is the stream of). Tests
/// override it.
final downloadsAccountChangesProvider = Provider<Stream<PluginAccountChange>>(
  (ref) => ref.read(pluginHostPortProvider).accountChanges,
);

/// Resumes the entries of a plugin that wait for sign-in whenever its
/// account becomes signed in: [PluginAccountState.signedIn], or
/// [PluginAccountState.unknown] (signed in, not yet confirmed, which is what
/// a sign-in whose `getAccount` read failed leaves). A sign-out or a lost
/// session changes nothing here: downloads are never cancelled by it, and an
/// entry whose next request is refused waits for sign-in as before.
/// A plugin in [handledElsewhere] is skipped. [resume] is the manager's
/// `resumeAfterSignIn`. Returns the subscription.
StreamSubscription<PluginAccountChange> resumeDownloadsOnSignIn(
  Stream<PluginAccountChange> changes,
  Future<int> Function(String pluginId) resume, {
  Set<String> handledElsewhere = const {},
}) => changes.listen((change) {
  if (handledElsewhere.contains(change.pluginId)) return;
  final state = change.snapshot.state;
  if (state != PluginAccountState.signedIn &&
      state != PluginAccountState.unknown) {
    return;
  }
  unawaited(
    resume(change.pluginId).then<void>(
      (_) {},
      onError: (Object e) =>
          logDownloadsProblem('Downloads could not resume after sign-in', e),
    ),
  );
});

/// The pipeline of this scope, built and launched once its inputs are
/// settled (after the first frame: the library database waits for it). The
/// launch runs in the background; its failure is logged, never thrown.
final downloadsCompositionProvider = FutureProvider<DownloadsComposition>((
  ref,
) async {
  final database = await ref.watch(libraryDatabaseProvider.future);
  final observedStore = await ref.watch(downloadsObservedStoreProvider.future);
  final storageRoot = await ref.watch(storageRootProvider.future);
  final repository = await ref.watch(libraryRepositoryProvider.future);
  final settings = await ref.watch(downloadNetworkSettingsProvider.future);
  final plugins = await ref.watch(downloadsPluginSideProvider.future);
  HandoffHandler? textHandoff;
  try {
    textHandoff = (await ref.watch(companionTextCompositionProvider.future))
        .textHandoff;
  } on Object catch (e) {
    logDownloadsProblem('Text downloads are not available', e);
  }
  final composition = DownloadsComposition.build(
    database: database,
    storageRoot: storageRoot,
    repository: repository,
    networkSettings: settings,
    plugins: plugins,
    connectivity: ref.watch(platformConnectivityProvider),
    openBook: ref.watch(downloadsOpenBookProvider),
    options: ref.watch(downloadsOptionsProvider),
    observedStore: observedStore,
    onLibraryCommitted: ref.read(downloadLibraryCommittedProvider),
    textHandoff: textHandoff,
    nativeEngine: ref.watch(nativeTransferEngineBuilderProvider),
  );
  final signIns = resumeDownloadsOnSignIn(
    ref.read(downloadsAccountChangesProvider),
    composition.manager.resumeAfterSignIn,
    handledElsewhere: ref.read(downloadsTabSignInsProvider),
  );
  ref.onDispose(() {
    unawaited(signIns.cancel());
    unawaited(composition.dispose());
  });
  unawaited(composition.launch());
  return composition;
});

/// The acquisition flow's download step, over [downloadsCompositionProvider]
/// (awaited per call, so the wiring exists before the pipeline does).
DownloadStartWiring downloadStartWiringFor(Ref ref) {
  final composition = ref.read(downloadsCompositionProvider.future);
  // A failed build is reported by each call, not here.
  unawaited(composition.then<void>((_) {}, onError: (Object _) {}));
  return DownloadStartWiring(
    descriptors: _CompositionDescriptors(composition),
    // The first audiobook download asks for the notification permission.
    manager: NotifyingEnqueueSink(
      _CompositionSink(composition),
      () => ref.read(downloadNotifierProvider.future),
    ),
    keys: _ContentKeyWriter(composition),
    preparing: _CompositionPreparing(composition, () {
      unawaited(
        ref
            .read(downloadNotifierProvider.future)
            .then<void>(
              (notifier) => notifier.onDownloadStarted(),
              onError: (Object e) => debugPrint(
                'Download notifications not prepared: ${e.runtimeType}',
              ),
            ),
      );
    }),
    pluginNameOf: (pluginId) async =>
        (await composition).plugins.displayNameOf(pluginId),
  );
}

/// What the Downloads tab says once (a cancel that came too late).
final downloadsNoticesProvider = Provider<Stream<String>>((ref) {
  final controller = ref.watch(downloadsControllerProvider);
  return controller is ManagerDownloadsController
      ? controller.notices
      : const Stream<String>.empty();
});

/// Builds the pipeline at launch in the background: reads
/// [downloadsCompositionProvider] once and keeps it listened while mounted.
class DownloadsStarter extends ConsumerStatefulWidget {
  const DownloadsStarter({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<DownloadsStarter> createState() => _DownloadsStarterState();
}

class _DownloadsStarterState extends ConsumerState<DownloadsStarter> {
  ProviderSubscription<AsyncValue<DownloadsComposition>>? _sub;
  ProviderSubscription<AsyncValue<PendingDownloads>>? _pending;
  ProviderSubscription<Object?>? _progressNotification;
  ProviderSubscription<Object?>? _liveActivity;
  ProviderSubscription<Object?>? _outcomeNotifications;

  @override
  void initState() {
    super.initState();
    _sub = ref.listenManual(downloadsCompositionProvider, (_, next) {
      if (next case AsyncError(:final error)) {
        logDownloadsProblem('Downloads could not be set up', error);
      }
    });
    // Keeps checking the pending acquisitions from launch (task SRD-334).
    _pending = ref.listenManual(pendingDownloadsProvider, (_, _) {});
    // The Android queue-summary notification (task 3.27; native engine only).
    _progressNotification = ref.listenManual(
      androidProgressNotificationProvider,
      (_, _) {},
    );
    // The iOS Live Activity (task 3.32; iOS only).
    _liveActivity = ref.listenManual(liveActivityProvider, (_, _) {});
    // The finished and attention notifications (task 3.29).
    _outcomeNotifications = ref.listenManual(
      downloadOutcomeNotificationsProvider,
      (_, _) {},
    );
  }

  @override
  void dispose() {
    _sub?.close();
    _pending?.close();
    _progressNotification?.close();
    _liveActivity?.close();
    _outcomeNotifications?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
