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
import 'package:golpo_core/src/downloads/download_manager.dart'
    show internalPauseDownload;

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

  @override
  Future<void> handOff(HandoffRequest request) async {
    requests.add(request);
    final e = error;
    if (e != null) throw e;
  }
}

/// The manager and its fakes. [DownloadManagerRig.new]'s `transferEngine`
/// replaces the [FakeTransferEngine] (which then stays idle) with a real one,
/// such as `HttpRangeEngine` against the fake range server, and
/// `downloadsRoot` puts the part files in a real directory.
final class DownloadManagerRig {
  DownloadManagerRig({
    FakeClock? clock,
    FileFinisher? finisher,
    DescriptorLookup? descriptorLookup,
    DownloadStore Function(DownloadStore store)? wrapStore,
    TransferEngine? transferEngine,
    String downloadsRoot = '/downloads',
  }) : clock = clock ?? FakeClock(DateTime.utc(2026, 12, 1)),
       finisher = finisher ?? StubFileFinisher() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = LibraryDatabase(NativeDatabase.memory());
    final drift = DriftDownloadStore(db, clock: this.clock);
    store = wrapStore == null ? drift : wrapStore(drift);
    registry
      ..register(DownloadKind.audiobook, audiobooks)
      ..register(DownloadKind.text, texts);
    manager = DownloadManager(
      store: store,
      engine: transferEngine ?? engine,
      clock: this.clock,
      paths: DownloadPaths(downloadsRoot),
      finisher: this.finisher,
      handoff: registry,
      allowlistFor: (_) => DomainAllowlist.parse([rigFileHost]),
      descriptorLookup: descriptorLookup,
      idGenerator: () => 'id-${++_ids}',
    );
  }

  final FakeClock clock;
  final FileFinisher finisher;
  final FakeTransferEngine engine = FakeTransferEngine();
  final HandoffRegistry registry = HandoffRegistry();
  final RecordingHandoffHandler audiobooks = RecordingHandoffHandler();
  final RecordingHandoffHandler texts = RecordingHandoffHandler();
  late final LibraryDatabase db;
  late final DownloadStore store;
  late final DownloadManager manager;
  int _ids = 0;

  /// Entry id by the title it was enqueued with (accepted ones only).
  final Map<String, String> entryIds = {};

  /// Every enqueue outcome, in order.
  final List<EnqueueOutcome> outcomes = [];

  /// A descriptor with [files] files of [sizeBytes] each (or [sizes]),
  /// optionally encrypted (AES-256-CTR, book IV).
  static DownloadDescriptor descriptor({
    String slug = 'book',
    int files = 1,
    int sizeBytes = 1000,
    List<int>? sizes,
    bool encrypted = false,
  }) {
    final all = sizes ?? List.filled(files, sizeBytes);
    return DownloadDescriptor(
      files: [
        for (var i = 0; i < all.length; i++)
          DownloadFile(
            url: Uri.https(rigFileHost, '/$slug/$i.mp3'),
            sizeBytes: all[i],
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
  }) async {
    final outcome = await manager.enqueue(
      DownloadRequest(
        pluginId: rigPluginId,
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

  /// Pauses [title] through the package-internal pause (task 3.5 owns the
  /// public control) and settles.
  Future<bool> pause(String title) async {
    final paused = await internalPauseDownload(manager, idOf(title));
    await settle();
    return paused;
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
    await db.close();
  }
}
