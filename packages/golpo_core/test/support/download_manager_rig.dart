/// A [DownloadManager] over an in-memory database, the [FakeTransferEngine],
/// a [FakeClock], a stub [FileFinisher] and recording hand-off handlers.
/// Shared by `test/downloads/` and the downloads step definitions; later
/// downloads tasks extend it (swap the finisher, add a descriptor lookup,
/// register their own handlers through [DownloadManagerRig.new]).
library;

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';

import 'fake_descriptor_source.dart';
import 'fake_transfer_engine.dart';

/// The host every rig descriptor's files are on.
const rigFileHost = 'files.golpo.test';

/// The plugin of every rig title unless a test names another.
const rigPluginId = 'rig.plugin';

/// A [FileFinisher] whose steps pass unless a test sets [onVerify] or
/// [onDecrypt]. Records what it was asked, in order.
final class StubFileFinisher implements FileFinisher {
  FutureOr<FileStepResult> Function(DownloadEntry, DownloadFileEntry)? onVerify;
  FutureOr<FileStepResult> Function(DownloadEntry, DownloadFileEntry)?
  onDecrypt;

  /// `<entryId>/<ordinal>` of every verify call.
  final List<String> verified = [];

  /// `<entryId>/<ordinal>` of every decrypt call.
  final List<String> decrypted = [];

  @override
  Future<FileStepResult> verify(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    verified.add('${entry.id}/${file.ordinal}');
    return await onVerify?.call(entry, file) ?? const FileStepPassed();
  }

  /// `<entryId>/<ordinal>` of every abandoned step.
  final List<String> abandoned = [];

  @override
  void abandon(String entryId, int ordinal) =>
      abandoned.add('$entryId/$ordinal');

  @override
  Future<FileStepResult> decrypt(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    decrypted.add('${entry.id}/${file.ordinal}');
    return await onDecrypt?.call(entry, file) ?? const FileStepPassed();
  }
}

/// A [HandoffHandler] that records requests and succeeds unless [error] is
/// set (then it throws it).
final class RecordingHandoffHandler implements HandoffHandler {
  final List<HandoffRequest> requests = [];
  Object? error;

  /// Runs while the staged files still exist (the manager deletes the
  /// entry's folder once the entry is finished).
  FutureOr<void> Function(HandoffRequest request)? onHandOff;

  @override
  Future<void> handOff(HandoffRequest request) async {
    requests.add(request);
    await onHandOff?.call(request);
    final e = error;
    if (e != null) throw e;
  }
}

/// A [DownloadKeyVault] in memory, keyed by `<entryId>/<ordinal>` (the
/// host's secure store stands behind the real one). [read] hands out a copy,
/// so the finisher's wipe never touches what is stored. Records deletions.
final class FakeDownloadKeyVault implements DownloadKeyVault {
  final Map<String, FileKeyMaterial> _keys = {};

  /// `<entryId>/<ordinal>` of every [deleteFile], in order.
  final List<String> deletedFiles = [];

  /// Entry ids of every [deleteEntry], in order.
  final List<String> deletedEntries = [];

  /// `<entryId>/<ordinal>` of every [read], in order.
  final List<String> reads = [];

  /// When set, [read] throws it.
  Object? readError;

  /// Stores [material] for file [ordinal] of [entryId].
  void put(String entryId, int ordinal, FileKeyMaterial material) =>
      _keys['$entryId/$ordinal'] = material;

  /// Whether any key of [entryId] is still stored.
  bool holdsKeysOf(String entryId) =>
      _keys.keys.any((k) => k.startsWith('$entryId/'));

  /// Whether no key at all is stored.
  bool get isEmpty => _keys.isEmpty;

  @override
  Future<FileKeyMaterial?> read(DownloadEntry entry, int ordinal) async {
    reads.add('${entry.id}/$ordinal');
    final error = readError;
    if (error != null) throw error;
    final m = _keys['${entry.id}/$ordinal'];
    return m == null
        ? null
        : FileKeyMaterial(scheme: m.scheme, key: m.key, iv: m.iv);
  }

  @override
  Future<void> deleteFile(DownloadEntry entry, int ordinal) async {
    deletedFiles.add('${entry.id}/$ordinal');
    _keys.remove('${entry.id}/$ordinal');
  }

  @override
  Future<void> deleteEntry(DownloadEntry entry) async {
    deletedEntries.add(entry.id);
    _keys.removeWhere((k, _) => k.startsWith('${entry.id}/'));
  }
}

/// A [DownloadFileRemover] that records what it was asked to delete.
final class RecordingFileRemover implements DownloadFileRemover {
  final List<String> files = [];
  final List<String> directories = [];

  @override
  Future<void> deleteFile(String path) async => files.add(path);

  @override
  Future<void> deleteDirectory(String path) async => directories.add(path);
}

/// A [NetworkConnectivity] a test flips with [kind].
final class FakeNetworkConnectivity implements NetworkConnectivity {
  FakeNetworkConnectivity([this._kind = NetworkKind.wifi]);

  NetworkKind _kind;
  final _kinds = StreamController<NetworkKind>.broadcast(sync: true);
  final _online = StreamController<bool>.broadcast(sync: true);

  @override
  NetworkKind get kind => _kind;

  set kind(NetworkKind value) {
    if (value == _kind) return;
    final wasOnline = isOnline;
    _kind = value;
    _kinds.add(value);
    if (wasOnline != isOnline) _online.add(isOnline);
  }

  @override
  bool get isOnline => _kind != NetworkKind.offline;

  @override
  Stream<bool> get changes => _online.stream;

  @override
  Stream<NetworkKind> get kindChanges => _kinds.stream;
}

/// A [DownloadFreeSpaceProbe] a test sets with [free]; every set publishes a change.
final class FakeFreeSpace implements DownloadFreeSpaceProbe {
  FakeFreeSpace(this._free);

  int _free;
  final _changes = StreamController<void>.broadcast(sync: true);

  /// Times the probe was read.
  int reads = 0;

  set free(int value) {
    _free = value;
    _changes.add(null);
  }

  /// Sets the figure without announcing it (the real probe announces
  /// nothing when the user frees space in another app).
  void setQuietly(int value) => _free = value;

  @override
  Future<int> freeBytes() async {
    reads++;
    return _free;
  }

  @override
  Stream<void> get changes => _changes.stream;
}

/// The manager and its fakes. [DownloadManagerRig.new]'s `transferEngine`
/// replaces the [FakeTransferEngine] (which then stays idle) with a real one,
/// such as `HttpRangeEngine` against the fake range server, and
/// `downloadsRoot` puts the part files in a real directory, `fileRemover`
/// replaces the recording remover, and `keyVault`
/// gives the manager a content-key vault (task 3.9); `audiobookHandler`
/// replaces the recording audiobook handler (task 3.14). `allowlist` is
/// every plugin's network allowlist (default: [rigFileHost] only).
/// `database` replaces the in-memory database (a file, for backup proofs),
/// and `descriptorSource` replaces [refreshSource] (a real plugin's answers).
final class DownloadManagerRig {
  DownloadManagerRig({
    FakeClock? clock,
    FileFinisher? finisher,
    DescriptorLookup? descriptorLookup,
    DownloadStore Function(DownloadStore store)? wrapStore,
    TransferEngine? transferEngine,
    String downloadsRoot = '/downloads',
    DownloadFileRemover? fileRemover,
    DownloadKeyVault? keyVault,
    int? freeBytes,
    ImportFileSystem? fileSystem,
    HandoffHandler? audiobookHandler,
    HandoffHandler? textHandler,
    List<String>? allowlist,
    LibraryDatabase? database,
    DescriptorSource? descriptorSource,
  }) : clock = clock ?? FakeClock(DateTime.utc(2026, 12, 1)),
       finisher = finisher ?? StubFileFinisher(),
       freeSpace = freeBytes == null ? null : FakeFreeSpace(freeBytes),
       cleanup = fileSystem == null
           ? null
           : DownloadCleanup(fileSystem, DownloadPaths(downloadsRoot)),
       _fileSystem = fileSystem,
       _paths = DownloadPaths(downloadsRoot) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = database ?? LibraryDatabase(NativeDatabase.memory());
    final drift = DriftDownloadStore(db, clock: this.clock);
    store = wrapStore == null ? drift : wrapStore(drift);
    registry
      ..register(DownloadKind.audiobook, audiobookHandler ?? audiobooks)
      ..register(DownloadKind.text, textHandler ?? texts);
    _newManager = () => DownloadManager(
      store: store,
      engine: transferEngine ?? engine,
      clock: this.clock,
      paths: DownloadPaths(downloadsRoot),
      finisher: this.finisher,
      handoff: registry,
      allowlistFor: (_) =>
          DomainAllowlist.parse(allowlist ?? [rigFileHost], allowAnyHost: true),
      descriptorLookup: (entry) async {
        descriptorLookups++;
        return await descriptorLookup?.call(entry) ??
            pluginDescriptors[entry.id];
      },
      confirmCancel: (entry) {
        cancelPrompts.add(entry.title);
        final pending = cancelAnswer;
        if (pending != null) return pending.future;
        return Future.value(autoConfirmCancel);
      },
      fileRemover: cleanup == null ? (fileRemover ?? remover) : null,
      cleanup: cleanup,
      keyVault: keyVault,
      descriptorRefresher: refresher = DescriptorRefresher(
        descriptorSource ?? refreshSource,
        clock: this.clock,
      ),
      connectivity: connectivity,
      networkSettings: networkSettings,
      freeSpace: freeSpace,
      idGenerator: () => 'id-${++_ids}',
    );
    manager = _newManager();
  }

  late final DownloadManager Function() _newManager;
  final ImportFileSystem? _fileSystem;
  final DownloadPaths _paths;
  bool _killed = false;

  /// Descriptors the plugin gives again after a restart, by entry id (the
  /// fallback of the descriptor lookup; empty unless a test fills it).
  final Map<String, DownloadDescriptor> pluginDescriptors = {};

  /// What the (native) engine reports at the next launch about transfers
  /// of the killed process.
  final FakeTransferRecovery recovery = FakeTransferRecovery();

  /// The last [launch]'s report.
  DownloadLaunchReport? lastLaunch;

  /// The launch reconciler, over the rig's file system (an empty one when
  /// the rig has none: then no part file exists).
  DownloadReconciler get reconciler => DownloadReconciler(
    store: store,
    paths: _paths,
    fileSystem: _fileSystem ?? _emptyFileSystem,
    recovery: recovery,
  );

  static final ImportFileSystem _emptyFileSystem = _NoFiles();

  /// The process dies: the manager stops (nothing in memory survives) and
  /// the engine of the next process starts empty. The rows, the files and
  /// the fakes standing for the library and the secure store stay.
  Future<void> kill() async {
    if (_killed) return;
    _killed = true;
    await manager.dispose();
    final old = engine;
    engine = FakeTransferEngine();
    await old.dispose();
  }

  /// The app starts (again, after [kill]): a new manager runs the launch
  /// sequence (reconcile, sweep, schedule) and settles.
  Future<DownloadLaunchReport> launch() async {
    if (_killed) {
      manager = _newManager();
      _killed = false;
    }
    final report = await manager.launch(reconciler);
    lastLaunch = report;
    await settle();
    return report;
  }

  final FakeClock clock;
  final FileFinisher finisher;
  FakeTransferEngine engine = FakeTransferEngine();

  /// What `getDownload` answers when the manager refreshes a descriptor
  /// (task 3.10); a transient failure unless a test sets an answer.
  final FakeDescriptorSource refreshSource = FakeDescriptorSource();

  /// The manager's descriptor refresher over [refreshSource]; a new one
  /// for each process ([launch] after [kill]), as it lives in memory.
  late DescriptorRefresher refresher;
  final HandoffRegistry registry = HandoffRegistry();
  final RecordingHandoffHandler audiobooks = RecordingHandoffHandler();
  final RecordingHandoffHandler texts = RecordingHandoffHandler();

  /// Records deletions; the manager uses it unless the rig was given
  /// another `fileRemover` (such as `IoDownloadFileRemover`).
  final RecordingFileRemover remover = RecordingFileRemover();

  /// The network the manager sees (Wi-Fi unless a test flips it) and the
  /// in-memory network settings (spec defaults: Wi-Fi only on).
  final FakeNetworkConnectivity connectivity = FakeNetworkConnectivity();
  final DownloadNetworkSettings networkSettings =
      DownloadNetworkSettings.defaults();

  /// Times the manager asked for a descriptor it had no copy of (a plugin
  /// call in production).
  int descriptorLookups = 0;

  /// The free-space probe; null unless `freeBytes` was given.
  final FakeFreeSpace? freeSpace;

  /// The guarded cleanup over the `fileSystem` given to the constructor (the
  /// manager then deletes through it instead of [remover]); else null.
  final DownloadCleanup? cleanup;

  /// Titles the cancel confirmation was asked about, in order.
  final List<String> cancelPrompts = [];

  /// The answer to give at once; ignored while [cancelAnswer] is set.
  bool autoConfirmCancel = true;

  /// When set, the confirmation stays open until this completes.
  Completer<bool>? cancelAnswer;
  late final LibraryDatabase db;
  late final DownloadStore store;
  late DownloadManager manager;
  int _ids = 0;

  /// Entry id by the title it was enqueued with (accepted ones only).
  final Map<String, String> entryIds = {};

  /// Every enqueue outcome, in order.
  final List<EnqueueOutcome> outcomes = [];

  /// A descriptor with [files] files of [sizeBytes] each (or [sizes]),
  /// optionally with the SHA-256 [hashes] and encrypted (AES-256-CTR, book IV).
  static DownloadDescriptor descriptor({
    String slug = 'book',
    int files = 1,
    int sizeBytes = 1000,
    List<int>? sizes,
    List<String?>? hashes,
    bool encrypted = false,
    DateTime? expiresAt,
  }) {
    final all = sizes ?? List.filled(files, sizeBytes);
    return DownloadDescriptor(
      files: [
        for (var i = 0; i < all.length; i++)
          DownloadFile(
            url: Uri.https(rigFileHost, '/$slug/$i.mp3'),
            sizeBytes: all[i],
            sha256: hashes?[i],
            mimeType: 'audio/mpeg',
          ),
      ],
      contentKey: encrypted
          ? ContentKey(
              scheme: ContentKeyScheme.aes256Ctr,
              key: List.filled(32, 7),
              iv: List.filled(16, 1),
            )
          : null,
      expiresAt: expiresAt,
    );
  }

  /// Enqueues [title] (plugin item `item-<title>` unless [itemId]) and waits
  /// until the manager is idle.
  Future<EnqueueOutcome> enqueue(
    String title, {
    int files = 1,
    DownloadDescriptor? descriptor,
    String? itemId,
    DownloadKind kind = DownloadKind.audiobook,
    String pluginId = rigPluginId,
  }) async {
    final outcome = await manager.enqueue(
      DownloadRequest(
        pluginId: pluginId,
        itemId: itemId ?? 'item-$title',
        title: title,
        kind: kind,
        descriptor:
            descriptor ??
            DownloadManagerRig.descriptor(slug: title, files: files),
      ),
    );
    outcomes.add(outcome);
    if (outcome is EnqueueAccepted) entryIds[title] = outcome.record.entry.id;
    await settle();
    return outcome;
  }

  /// Waits until the manager has nothing in flight in its lane.
  Future<void> settle() => manager.idle;

  /// The entry id of [title].
  String idOf(String title) =>
      entryIds[title] ?? (throw StateError('No title $title enqueued'));

  /// The engine's transfer id of file [ordinal] of [title].
  String transferOf(String title, int ordinal) => '${idOf(title)}/$ordinal';

  /// Titles in [state], in queue order.
  Future<List<String>> titlesIn(DownloadEntryState state) async => [
    for (final e in await store.queue(states: {state})) e.title,
  ];

  /// Titles whose entries have a transfer running in the engine, in start
  /// order of that transfer.
  List<String> get transferringTitles {
    final running = engine.running;
    return [
      for (final r in engine.started)
        if (running.contains(r.id)) _titleOf(r.entryId),
    ];
  }

  /// Titles in the order their first file was started.
  List<String> get startOrder => [
    for (final r in engine.started)
      if (r.ordinal == 0) _titleOf(r.entryId),
  ];

  String _titleOf(String entryId) =>
      entryIds.entries.firstWhere((e) => e.value == entryId).key;

  /// Reports file [ordinal] of [title] complete and settles.
  Future<void> completeFile(String title, int ordinal) async {
    engine.complete(transferOf(title, ordinal));
    await settle();
  }

  /// Completes every remaining file of [title] in order; with the stub
  /// finisher and handler the entry ends `finished`.
  Future<void> finishTitle(String title) async {
    final id = idOf(title);
    while (true) {
      final running = engine.running.where((t) => t.startsWith('$id/'));
      if (running.isEmpty) break;
      engine.complete(running.single);
      await settle();
    }
  }

  /// The entry of [title].
  Future<DownloadEntry> entryOf(String title) async =>
      (await store.find(idOf(title)))!.entry;

  /// Pauses [title] and settles; true when the pause was applied.
  Future<bool> pause(String title) async {
    final outcome = await manager.pause(idOf(title));
    await settle();
    return outcome is ControlDone;
  }

  /// Every row of the downloads tables (entries, then files) as text, for
  /// "nothing changed" checks.
  Future<List<String>> snapshot() async => [
    for (final e in await store.queue()) ...[
      '${e.id} ${e.state.name} ${e.stateReason}',
      for (final f in await store.files(e.id))
        '${e.id}/${f.ordinal} ${f.state.name} ${f.bytesDone} ${f.errorCode}',
    ],
  ];

  Future<void> close() async {
    await manager.dispose();
    await engine.dispose();
    await networkSettings.dispose();
    await db.close();
  }
}

/// A [TransferRecoverySource] a test fills with what the system did while
/// the app was not running.
final class FakeTransferRecovery implements TransferRecoverySource {
  final List<RecoveredTransfer> reports = [];

  /// Ids acknowledged, in order.
  final List<String> acknowledged = [];

  @override
  Future<List<RecoveredTransfer>> recoveredTransfers() async =>
      List.of(reports);

  @override
  Future<void> acknowledge(String id) async {
    acknowledged.add(id);
    reports.removeWhere((r) => r.id == id);
  }
}

/// A file system with nothing in it, for rigs without one.
final class _NoFiles implements ImportFileSystem {
  @override
  Future<ImportEntryInfo?> stat(String path) async => null;

  @override
  Future<List<String>> list(String path) async => const [];

  @override
  Future<String> resolveLinks(String path) async => path;

  @override
  Future<ChunkReader> openRead(String path) =>
      throw ImportIoException(ImportIoErrorKind.notFound, path);

  @override
  Future<ChunkWriter> createWrite(String path) =>
      throw UnsupportedError('no files');

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) =>
      throw UnsupportedError('no files');

  @override
  Future<void> rename(String from, String to) =>
      throw UnsupportedError('no files');

  @override
  Future<void> delete(String path) async {}
}
