/// The download pipeline in the app (task 3.37 of add-search-and-downloads;
/// design D8 to D14): ONE `DownloadManager` per provider scope, built once
/// the library database, the storage root, the network settings and the
/// plugin host are settled, launched once (reconcile, sweep, schedule) and
/// disposed with its provider.
///
/// What runs where today: every transfer runs in the foreground Dart engine
/// ([HttpRangeEngine] with the production [SecureTransferPolicy]) on every
/// platform. The native background engines (tasks 3.16 and 3.17) do not
/// exist yet, so the reconciler gets no [TransferRecoverySource]: a transfer
/// dies with the process and resumes from its part file at the next launch.
///
/// Seams tests replace: [downloadsPluginSideProvider] (the gateway side) and
/// [downloadsOptionsProvider] (connection policy, connectivity, clock).
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:golpo/features/book_detail/library_book_route.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/manager_downloads_controller.dart';
import 'package:golpo/features/downloads/network_settings_providers.dart';
import 'package:golpo/features/library/import/library_importer.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/platform/secure_storage/flutter_secure_key_value_store.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo/platform/storage/free_space_provider.dart';
import 'package:golpo/shell/root_navigator.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// The downloads directory inside the storage root, beside `Books/` and
/// `Covers/` (so it is private and excluded from platform backups).
const downloadsDirectoryName = 'Downloads';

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

  /// Host-owned content keys, `golpo.book.<bookId>.key`.
  ContentKeyStore get contentKeys;

  /// The plugin's network allowlist from its manifest, or null.
  Future<DomainAllowlist?> allowlistOf(String pluginId);

  /// The plugin's display name, or null (the tab shows the id).
  Future<String?> displayNameOf(String pluginId);
}

/// The plugin side over a running [PluginHost].
final class HostDownloadsPluginSide implements DownloadsPluginSide {
  HostDownloadsPluginSide(this._host)
    : descriptors = GatewayDescriptorSource(_host.gateway);

  final PluginHost _host;

  @override
  final DescriptorSource descriptors;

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
  Future<String?> displayNameOf(String pluginId) async =>
      (await _host.installed.byId(pluginId))?.manifest.name;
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
  Future<StartDescriptorResult> startDescriptor(
    PluginTitle title,
    CancelToken cancel,
  ) async => const StartDescriptorFailed('unavailable');

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async => null;

  @override
  Future<String?> displayNameOf(String pluginId) async => null;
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

// ------------------------------------------------------------ connectivity

/// The connectivity the manager gets until a platform probe exists (a later
/// task): online, with the kind of network unknown. Unknown is treated as
/// metered, the design's safe side (D11: metered counts as cellular), so
/// with "Download over Wi-Fi only" on (the default) titles wait for Wi-Fi
/// and offer "Download now on cellular"; with it off they download.
final class UnknownNetworkConnectivity implements NetworkConnectivity {
  const UnknownNetworkConnectivity();

  @override
  bool get isOnline => true;

  @override
  Stream<bool> get changes => const Stream<bool>.empty();

  @override
  NetworkKind get kind => NetworkKind.metered;

  @override
  Stream<NetworkKind> get kindChanges => const Stream<NetworkKind>.empty();
}

// ----------------------------------------------------------------- options

/// What tests replace; production uses the defaults.
final class DownloadsOptions {
  const DownloadsOptions({
    this.transferPolicy = const SecureTransferPolicy(),
    this.connectivity = const UnknownNetworkConnectivity(),
    this.clock = const SystemClock(),
    this.freeSpace,
    this.freeSpaceProbe,
    this.progressBytes = DownloadLimits.transferProgressBytes,
    this.metadataReader = const IsolateMetadataReader(TagMetadataReader()),
    this.interceptHandoff,
  });

  /// Decides every connection (allowlist, HTTPS, private addresses).
  final TransferConnectionPolicy transferPolicy;

  final NetworkConnectivity connectivity;

  /// The manager's, the engine's and the refresher's clock.
  final Clock clock;

  /// Free space on the device; null: unknown (storage never blocks). Wins
  /// over [freeSpaceProbe] (tests).
  final DownloadFreeSpaceProbe? freeSpace;

  /// The platform probe, measured at the storage root (task 3.39).
  final DeviceFreeSpace? freeSpaceProbe;

  /// The engine's progress step.
  final int progressBytes;

  /// Reads the tags of a handed-off book.
  final MetadataReader metadataReader;

  /// TEST ONLY: wraps the library's `addCompletedDownload` (to hold a
  /// hand-off open). Null in production.
  final AddCompletedDownload Function(AddCompletedDownload library)?
  interceptHandoff;
}

/// The options of this scope. Tests override it.
final downloadsOptionsProvider = Provider<DownloadsOptions>(
  (ref) => DownloadsOptions(freeSpaceProbe: ref.watch(freeSpaceProbeProvider)),
);

/// Adapts the platform [DeviceFreeSpace] to the download manager's probe,
/// measuring [path]. An unknown figure throws, which the manager and the
/// footer both read as "unknown".
final class PathDownloadFreeSpace implements DownloadFreeSpaceProbe {
  PathDownloadFreeSpace(this._probe, this._path);

  final DeviceFreeSpace _probe;
  final String _path;

  @override
  Future<int> freeBytes() async {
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
    required this._engine,
    required this._reconciler,
    required this._allowlists,
  });

  /// Builds the pipeline over [database] with its files under
  /// `<storageRoot>/Downloads`; nothing runs until [launch].
  factory DownloadsComposition.build({
    required LibraryDatabase database,
    required StorageRoot storageRoot,
    required LibraryRepository repository,
    required DownloadNetworkSettings networkSettings,
    required DownloadsPluginSide plugins,
    required void Function(String bookId) openBook,
    DownloadsOptions options = const DownloadsOptions(),
  }) {
    const fs = IoImportFileSystem();
    final clock = options.clock;
    final paths = DownloadPaths(
      p.join(storageRoot.path, downloadsDirectoryName),
    );
    final store = DriftDownloadStore(database, clock: clock);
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
        NamedStagedFilesHandoff(
          AudiobookHandoffHandler(
            addCompletedDownload:
                options.interceptHandoff?.call(addToLibrary) ?? addToLibrary,
          ),
        ),
      );
    final engine = HttpRangeEngine(
      policy: options.transferPolicy,
      clock: clock,
      progressBytes: options.progressBytes,
    );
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
        try {
          final fetched = await source.fetch(entry, CancelToken());
          return fetched is DescriptorFetched ? fetched.descriptor : null;
        } on Object catch (e) {
          logDownloadsProblem('A descriptor could not be fetched', e);
          return null;
        }
      },
      // The tab asks before it cancels or removes; never a second time.
      confirmCancel: (_) async => true,
      cleanup: cleanup,
      keyVault: vault,
      descriptorRefresher: DescriptorRefresher(source, clock: clock),
      connectivity: options.connectivity,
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
    return DownloadsComposition._(
      store: store,
      manager: manager,
      controller: controller,
      plugins: plugins,
      networkSettings: networkSettings,
      engine: engine,
      reconciler: DownloadReconciler(
        store: store,
        paths: paths,
        fileSystem: fs,
        fileRemover: cleanup,
      ),
      allowlists: allowlists,
    );
  }

  final DownloadStore store;
  final DownloadManager manager;
  final ManagerDownloadsController controller;
  final DownloadsPluginSide plugins;

  /// The manager's settings: the same object as
  /// `downloadNetworkSettingsProvider`, so a change in Settings re-runs the
  /// scheduler at once.
  final DownloadNetworkSettings networkSettings;
  final HttpRangeEngine _engine;
  final DownloadReconciler _reconciler;
  final Map<String, DomainAllowlist> _allowlists;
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
    await manager.dispose();
    await _engine.close();
    controller.dispose();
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

// --------------------------------------------------------------- hand-off

/// The import pipeline knows a file's format by its extension, and staged
/// files are named by ordinal only (`staged/<n>`). This hand-off gives each
/// staged file a named link (`staged/<n>.<ext>`, extension from its MIME
/// type) and hands those to [_inner]. The library copies the files and
/// removes the links; the staged files themselves stay until the next
/// launch's sweep removes the finished entry's folder (so a crash before
/// `finished` is written only repeats the idempotent hand-off).
final class NamedStagedFilesHandoff implements HandoffHandler {
  NamedStagedFilesHandoff(this._inner);

  final HandoffHandler _inner;

  @override
  Future<void> handOff(HandoffRequest request) async {
    final named = <HandoffFile>[];
    for (final f in request.files) {
      final extension = audioExtensionForMime(f.mimeType);
      if (extension == null) {
        named.add(f);
        continue;
      }
      final path = '${f.path}.$extension';
      final link = Link(path);
      if (await link.exists()) await link.delete();
      await link.create(f.path);
      named.add(
        HandoffFile(ordinal: f.ordinal, path: path, mimeType: f.mimeType),
      );
    }
    await _inner.handOff(HandoffRequest(entry: request.entry, files: named));
  }
}

/// The file extension the library imports for [mimeType], or null.
String? audioExtensionForMime(String mimeType) {
  final type = mimeType.split(';').first.trim().toLowerCase();
  return switch (type) {
    'audio/mpeg' || 'audio/mp3' || 'audio/mpeg3' => 'mp3',
    'audio/mp4' || 'audio/m4a' || 'audio/x-m4a' => 'm4a',
    'audio/x-m4b' || 'audio/m4b' => 'm4b',
    'audio/aac' || 'audio/aacp' => 'aac',
    'audio/flac' || 'audio/x-flac' => 'flac',
    'audio/ogg' || 'audio/opus' => 'opus',
    'audio/wav' || 'audio/x-wav' || 'audio/wave' => 'wav',
    _ => null,
  };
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

/// The pipeline of this scope, built and launched once its inputs are
/// settled (after the first frame: the library database waits for it). The
/// launch runs in the background; its failure is logged, never thrown.
final downloadsCompositionProvider = FutureProvider<DownloadsComposition>((
  ref,
) async {
  final database = await ref.watch(libraryDatabaseProvider.future);
  final storageRoot = await ref.watch(storageRootProvider.future);
  final repository = await ref.watch(libraryRepositoryProvider.future);
  final settings = await ref.watch(downloadNetworkSettingsProvider.future);
  final plugins = await ref.watch(downloadsPluginSideProvider.future);
  final composition = DownloadsComposition.build(
    database: database,
    storageRoot: storageRoot,
    repository: repository,
    networkSettings: settings,
    plugins: plugins,
    openBook: ref.watch(downloadsOpenBookProvider),
    options: ref.watch(downloadsOptionsProvider),
  );
  ref.onDispose(() => unawaited(composition.dispose()));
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
    manager: _CompositionSink(composition),
    keys: _ContentKeyWriter(composition),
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

  @override
  void initState() {
    super.initState();
    _sub = ref.listenManual(downloadsCompositionProvider, (_, next) {
      if (next case AsyncError(:final error)) {
        logDownloadsProblem('Downloads could not be set up', error);
      }
    });
  }

  @override
  void dispose() {
    _sub?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
