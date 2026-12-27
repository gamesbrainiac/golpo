/// The app's real download pipeline for the wiring tests (task 3.37): the
/// app's own providers on a real library database file and real folders in
/// a temp directory, the in-process [RangeFileServer], a scripted plugin
/// side (the mock gateway) and a clock whose timers fire at once.
///
/// [WiringRig.launch] builds a provider scope like the app's; [relaunch]
/// throws it away and builds a new one over the same folders (a killed and
/// restarted app).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:golpo/features/book_detail/plugin_book_ports.dart';
import 'package:golpo/features/book_detail/plugin_book_providers.dart';
import 'package:golpo/features/downloads/downloads_composition.dart';
import 'package:golpo/features/downloads/downloads_models.dart';
import 'package:golpo/features/downloads/pending_downloads_providers.dart';
import 'package:golpo/features/library/library_providers.dart';
import 'package:golpo/features/player/player_providers.dart';
import 'package:golpo/features/plugins/host/plugin_host_providers.dart';
import 'package:golpo/features/search/search_providers.dart';
import 'package:golpo/platform/connectivity/connectivity_providers.dart';
import 'package:golpo/platform/connectivity/platform_connectivity.dart';
import 'package:golpo/platform/storage/free_space.dart';
import 'package:golpo/platform/storage_root.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';

import 'fake_connectivity_source.dart';
import 'range_file_server.dart';

/// The plugin of every title.
const wiringPluginId = 'mock-store';

/// A real MP3 the library imports.
final wiringAudio = Uint8List.fromList(
  File('../packages/golpo_core/test/fixtures/audio/chapters.mp3')
      .readAsBytesSync(),
);

/// Allows every connection (TEST ONLY: plain HTTP on loopback).
final class LoopbackTransferPolicy implements TransferConnectionPolicy {
  const LoopbackTransferPolicy();

  @override
  Future<ConnectionDecision> check(
    TransferRequest request,
    Uri target, {
    required int hop,
  }) async => const ConnectionAllowed();
}

/// Timers fire on the next event-loop turn and move [now] by their delay:
/// backoff and refresh waits are kept, never waited for.
final class SteppingClock implements Clock {
  DateTime _now = DateTime.utc(2026, 12, 22, 9);

  @override
  DateTime now() => _now;

  /// Moves time on without firing anything (a user who waited).
  void advance(Duration by) => _now = _now.add(by);

  @override
  Timer schedule(Duration delay, void Function() callback) =>
      Timer(Duration.zero, () {
        _now = _now.add(delay);
        callback();
      });

  /// The callbacks of the repeating timers still running, fired by hand with
  /// [tickRepeating] (the real period never elapses in a test).
  final repeating = <Timer, void Function()>{};

  @override
  Timer scheduleRepeating(Duration period, void Function() callback) {
    late final Timer timer;
    timer = _Registered(
      Timer(const Duration(days: 365), () {}),
      () => repeating.remove(timer),
    );
    repeating[timer] = callback;
    return timer;
  }

  /// Runs every running repeating timer once.
  void tickRepeating() {
    for (final callback in repeating.values.toList()) {
      callback();
    }
  }
}

/// The network the test sets, as the platform would report it: the app's
/// real [PlatformConnectivity] runs on top of a fake source (no debounce wait).
final class TestConnectivity {
  TestConnectivity(NetworkKind kind)
    : source = FakeConnectivitySource(_transports(kind));

  final FakeConnectivitySource source;

  /// What the platform reports now; setting it emits the change.
  set kind(NetworkKind value) => source.set(_transports(value));

  static List<ConnectivityResult> _transports(NetworkKind kind) =>
      switch (kind) {
        NetworkKind.wifi || NetworkKind.metered => [ConnectivityResult.wifi],
        NetworkKind.ethernet => [ConnectivityResult.ethernet],
        NetworkKind.cellular => [ConnectivityResult.mobile],
        NetworkKind.offline => [ConnectivityResult.none],
      };
}

/// The mock gateway: a scripted `getDownload` per item, real content keys.
final class ScriptedPluginSide implements DownloadsPluginSide {
  /// What `getDownload` answers per item id (a descriptor or a failure).
  final Map<String, DescriptorFetch> answers = {};

  /// Every `getDownload` call, by item id.
  final List<String> calls = [];

  @override
  final ContentKeyStore contentKeys = ContentKeyStore(
    store: InMemorySecureKeyValueStore(),
  );

  /// What a refresh or a lookup after a restart answers, when it differs
  /// from [answers].
  final Map<String, DescriptorFetch> refreshAnswers = {};

  DescriptorFetch _answer(String itemId, {bool refresh = false}) {
    calls.add(itemId);
    return (refresh ? refreshAnswers[itemId] : null) ??
        answers[itemId] ??
        const DescriptorFetchFailed(DescriptorFetchError.refused);
  }

  @override
  late final DescriptorSource descriptors = _Source(this);

  /// What `getTextDownload` answers per item id (already mapped).
  final Map<String, StartDescriptorResult> textAnswers = {};

  /// Every `getTextDownload` call, by item id.
  final List<String> textCalls = [];

  @override
  late final TextDescriptorPort textDescriptors = _TextPort(this);

  /// Scripted answers of the download step's own `getDownload` per item id
  /// (a still-preparing answer, say); they win over [answers].
  final Map<String, Future<StartDescriptorResult> Function()> startScripts = {};

  @override
  Future<StartDescriptorResult> startDescriptor(
    PluginTitle title,
    CancelToken cancel,
  ) async {
    final script = startScripts[title.sourceId];
    if (script == null) return _startAnswer(title);
    calls.add(title.sourceId);
    return script();
  }

  StartDescriptorResult _startAnswer(PluginTitle title) => switch (_answer(
    title.sourceId,
  )) {
    DescriptorFetched(:final descriptor) => StartDescriptorFetched(descriptor),
    DescriptorFetchFailed(:final error) => StartDescriptorFailed(
      error == DescriptorFetchError.authRequired ? 'auth-required' : 'network',
    ),
  };

  /// The hosts in the plugin's manifest now.
  List<String> network = const ['files.example'];

  final StreamController<String> _records = StreamController.broadcast();

  /// The plugin was updated to a version that names [hosts].
  void updateTo(List<String> hosts) {
    network = hosts;
    _records.add(wiringPluginId);
  }

  Future<void> close() => _records.close();

  @override
  Stream<String> get recordChanges => _records.stream;

  @override
  Future<DomainAllowlist?> allowlistOf(String pluginId) async =>
      DomainAllowlist.parse(network);

  @override
  Future<String?> displayNameOf(String pluginId) async => 'Mock Store';

  /// Every cover fill asked for: (book id, plugin id, address).
  final List<(String, String, Uri)> coverFills = [];

  @override
  Future<void> fillCover(String bookId, String pluginId, Uri url) async {
    coverFills.add((bookId, pluginId, url));
  }

  /// The log the entries of the transfers go to, when a test gives one.
  @override
  PluginRequestLog? requestLog;
}

final class _TextPort implements TextDescriptorPort {
  _TextPort(this._side);
  final ScriptedPluginSide _side;

  @override
  Future<StartDescriptorResult> fetch(
    TextDownloadChoice choice,
    CancelToken cancel,
  ) async {
    _side.textCalls.add(choice.itemId);
    return _side.textAnswers[choice.itemId] ??
        const StartDescriptorFailed('not-entitled', reason: 'not-found');
  }
}

final class _Source implements DescriptorSource {
  _Source(this._side);
  final ScriptedPluginSide _side;

  @override
  Future<DescriptorFetch> fetch(
    DownloadEntry entry,
    CancelToken cancel,
  ) async => _side._answer(entry.itemId, refresh: true);
}

/// One test's pipeline. [close] in a tear-down.
final class WiringRig {
  WiringRig._(this.dir, this.server);

  static Future<WiringRig> start() async {
    final dir = await Directory.systemTemp.createTemp('golpo-wiring-');
    return WiringRig._(dir, await RangeFileServer.start());
  }

  final Directory dir;
  final RangeFileServer server;
  final ScriptedPluginSide plugins = ScriptedPluginSide();
  final SteppingClock clock = SteppingClock();
  final TestConnectivity connectivity = TestConnectivity(NetworkKind.wifi);

  /// Decides every connection; default: all of them (loopback).
  TransferConnectionPolicy transferPolicy = const LoopbackTransferPolicy();

  /// The free-space probe; null: none (storage never blocks).
  FakeFreeSpaceProbe? freeSpace;

  /// What the host's account service reports (a sign-in anywhere in the
  /// app ends as a change here).
  final StreamController<PluginAccountChange> accountChanges =
      StreamController.broadcast(sync: true);

  /// Books "Open in library" opened.
  final List<String> opened = [];

  /// TEST ONLY hook around the library hand-off.
  AddCompletedDownload Function(AddCompletedDownload library)? interceptHandoff;

  /// TEST ONLY: scripted plugin ports for the acquisition services (the
  /// pending checks); null: the host's own (unavailable here).
  PluginBookPorts? bookPorts;

  ProviderContainer? _container;

  ProviderContainer get container => _container!;

  /// The storage root (the database file and `Downloads/` are in it).
  String get root => dir.path;

  /// Builds a provider scope like the app's and waits for the launch.
  Future<void> launch({List<Override> extraOverrides = const []}) async {
    _container = ProviderContainer(
      overrides: [
        storageRootProvider.overrideWith((ref) async => AppStorageRoot(root)),
        firstFrameProvider.overrideWith((ref) async {}),
        pluginHostProvider.overrideWith(
          (ref) async => const PluginHostUnavailable(startFailedReason),
        ),
        downloadsPluginSideProvider.overrideWith((ref) async => plugins),
        downloadsStoreClockProvider.overrideWithValue(clock),
        downloadsOptionsProvider.overrideWithValue(
          DownloadsOptions(
            transferPolicy: transferPolicy,
            clock: clock,
            freeSpaceProbe: freeSpace,
            progressBytes: 512,
            interceptHandoff: interceptHandoff,
          ),
        ),
        platformConnectivityProvider.overrideWith((ref) {
          final platform = PlatformConnectivity(
            source: connectivity.source,
            clock: clock,
            debounce: Duration.zero,
          );
          unawaited(platform.start());
          ref.onDispose(() => unawaited(platform.dispose()));
          return platform;
        }),
        pluginBookPortsOverrideProvider.overrideWithValue(bookPorts),
        searchClockProvider.overrideWithValue(clock),
        downloadsOpenBookProvider.overrideWithValue(opened.add),
        downloadsAccountChangesProvider.overrideWithValue(
          accountChanges.stream,
        ),
        ...extraOverrides,
      ],
    );
    final composition = await container.read(
      downloadsCompositionProvider.future,
    );
    await composition.launch();
    // Like `DownloadsStarter`: the pending acquisitions are checked from
    // launch on.
    container.listen(pendingDownloadsProvider, (_, _) {});
    await container.read(pendingDownloadsProvider.future);
  }

  DownloadsComposition get composition =>
      container.read(downloadsCompositionProvider).requireValue;

  /// The Downloads tab's controller (the app's provider).
  DownloadsController get controller =>
      container.read(downloadsControllerProvider);

  /// Kills the scope (the manager, the engine, the database connection)
  /// and builds a new one over the same folders.
  Future<void> relaunch() async {
    await _shutDown();
    await launch();
  }

  Future<void> _shutDown() async {
    final c = _container;
    if (c == null) return;
    _container = null;
    // A player that was opened saves its position first, while the database
    // is still open.
    if (c.read(playbackEngineProvider.exists)) {
      await c.read(playbackEngineProvider).value?.dispose();
    }
    final composition = c.read(downloadsCompositionProvider).value;
    await composition?.dispose();
    final db = c.read(libraryDatabaseProvider).value;
    c.dispose();
    await db?.close();
  }

  Future<void> close() async {
    await _shutDown();
    await accountChanges.close();
    await plugins.close();
    await server.close();
    await dir.delete(recursive: true);
  }

  /// The acquisition flow's download step, as a confirmed spend or a free or
  /// owned title calls it.
  Future<DownloadStartOutcome> acquire(String itemId, String title) async {
    final services = await container.read(acquisitionServicesProvider.future);
    return services.downloads!.start(
      PluginTitle(
        pluginId: wiringPluginId,
        pluginName: 'Mock Store',
        sourceId: itemId,
      ),
      bookTitle: title,
    );
  }

  /// Serves [bytes] as [name] and makes item [itemId] answer with it.
  DownloadDescriptor offer(
    String itemId,
    String name,
    Uint8List bytes, {
    String? sha256,
    ContentKey? contentKey,
  }) {
    server.files[name] = ServedFile(bytes);
    final descriptor = DownloadDescriptor(
      files: [
        DownloadFile(
          url: server.url(name),
          sizeBytes: bytes.length,
          mimeType: 'audio/mpeg',
          sha256: sha256,
        ),
      ],
      contentKey: contentKey,
    );
    plugins.answers[itemId] = DescriptorFetched(descriptor);
    return descriptor;
  }

  /// Serves [files] (name to bytes, in this order) and makes item [itemId]
  /// answer with all of them as one book.
  DownloadDescriptor offerMany(String itemId, Map<String, Uint8List> files) {
    for (final MapEntry(:key, :value) in files.entries) {
      server.files[key] = ServedFile(value);
    }
    final descriptor = DownloadDescriptor(
      files: [
        for (final MapEntry(:key, :value) in files.entries)
          DownloadFile(
            url: server.url(key),
            sizeBytes: value.length,
            mimeType: 'audio/mpeg',
          ),
      ],
    );
    plugins.answers[itemId] = DescriptorFetched(descriptor);
    return descriptor;
  }

  /// The SHA-256 of [bytes] in hex.
  Future<String> sha256Of(Uint8List bytes) async {
    final file = File('$root/hash-input');
    await file.writeAsBytes(bytes);
    final hash = await fullContentHash(
      const IoImportFileSystem(),
      file.path,
      bytes.length,
    );
    await file.delete();
    return hash.split(':').last;
  }

  /// [plain] under AES-CTR with [key] (CTR is its own inverse: the core's
  /// decryptor run over the plaintext is the encryption).
  Future<Uint8List> encryptCtr(Uint8List plain, ContentKey key) async {
    final input = File('$root/ctr-plain');
    final output = '$root/ctr-cipher';
    await input.writeAsBytes(plain);
    final outcome = await const IsolateFileDecryptor().decrypt(
      DecryptJob(
        inputPath: input.path,
        outputPath: output,
        material: FileKeyMaterial.fromContentKey(key)!,
      ),
    );
    if (outcome != DecryptOutcome.decrypted) throw StateError('$outcome');
    final bytes = await File(output).readAsBytes();
    await input.delete();
    await File(output).delete();
    return bytes;
  }

  /// The first queue snapshot that satisfies [test].
  Future<List<DownloadItem>> itemsWhere(
    bool Function(List<DownloadItem> items) test,
  ) => controller.items.firstWhere(test).timeout(const Duration(seconds: 20));

  /// The entry of [title] once it is in [state].
  Future<DownloadItem> entryIn(String title, DownloadEntryState state) async {
    final items = await itemsWhere(
      (items) =>
          items.any((i) => i.entry.title == title && i.entry.state == state),
    );
    return items.firstWhere((i) => i.entry.title == title);
  }

  /// Symbolic links anywhere under the storage root (there must be none).
  List<String> linksUnderRoot() => [
    for (final e in dir.listSync(recursive: true, followLinks: false))
      if (e is Link) e.path,
  ];

  /// Staged download files that still exist.
  List<String> stagedFilesLeft() => [
    for (final e in dir.listSync(recursive: true, followLinks: false))
      if (e is File &&
          e.path.contains('/Downloads/') &&
          e.path.contains('/staged/'))
        e.path,
  ];

  /// Library books, from the app's repository provider.
  Future<List<LibraryBook>> libraryBooks() async =>
      allLibraryBooks(await container.read(libraryRepositoryProvider.future));
}

/// A one-year timer that also forgets itself when cancelled.
final class _Registered implements Timer {
  _Registered(this._inner, this._onCancel);

  final Timer _inner;
  final void Function() _onCancel;

  @override
  void cancel() {
    _inner.cancel();
    _onCancel();
  }

  @override
  bool get isActive => _inner.isActive;

  @override
  int get tick => _inner.tick;
}
