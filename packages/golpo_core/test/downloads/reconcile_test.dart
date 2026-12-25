@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/import_test_file_systems.dart';

// ------------------------------------------------------------------ death

/// A process that dies: after [killAt] steps (each a store write or a
/// file-system, key or library step, counted right AFTER it took effect)
/// everything it does stops forever. A dead process's futures never
/// complete, like a killed one's, so nothing more reaches the disk; it is
/// never disposed (its lane would never drain).
final class _Death {
  _Death([this.killAt]);

  final int? killAt;
  int steps = 0;
  bool dead = false;

  /// What each step was, in order (for failure messages).
  final List<String> log = [];

  static Future<Never> get _never => Completer<Never>().future;

  Future<void> check() async {
    if (dead) await _never;
  }

  /// Counts a step that has just taken effect; the process dies here when
  /// it is step [killAt].
  Future<void> step(String what) async {
    await check();
    steps++;
    log.add(what);
    if (steps == killAt) {
      dead = true;
      await _never;
    }
  }
}

// ------------------------------------------------------------------- disk

const _root = '/downloads';
const _chunk = 1000;
final _paths = DownloadPaths(_root);

/// What survives a process: the database, the files, the secure store, the
/// library, and (native mode) what the system engine did meanwhile.
final class _Disk {
  _Disk({required this.encrypted, required this.native, required this.db});

  final bool encrypted;
  final bool native;
  final LibraryDatabase db;
  final clock = FakeClock(DateTime.utc(2026, 12, 1));
  final mem = MemoryImportFileSystem();
  final vault = FakeDownloadKeyVault();

  /// Library side: imports done, by idempotency key.
  final Set<String> imported = {};
  int imports = 0;

  /// Native engine reports waiting for the next launch.
  final Map<String, RecoveredTransfer> reports = {};

  /// Bytes fetched over the network per `<entry>/<ordinal>`, all processes.
  final Map<String, int> fetched = {};

  /// Renames into the staged place per `<entry>/<ordinal>`.
  final Map<String, int> staged = {};

  /// Broken invariants seen on the way (wrong resume offset, lost key).
  final List<String> violations = [];

  static const sizes = [3 * _chunk, 2 * _chunk];
  static const entryId = 'e1';
  static const bookId = 'b1';

  DownloadDescriptor get descriptor =>
      DownloadManagerRig.descriptor(sizes: sizes, encrypted: encrypted);

  String fileId(int ordinal) => '$entryId/$ordinal';
}

// -------------------------------------------------------- dying wrappers

final class _DyingStore implements DownloadStore {
  _DyingStore(this._inner, this._death);

  final DownloadStore _inner;
  final _Death _death;

  @override
  Future<DownloadRecord> enqueue({
    required String id,
    required DownloadKind kind,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    required List<NewDownloadFile> files,
    String? targetBookId,
    String? author,
    String? encryptionScheme,
    String? metadataJson,
  }) async {
    await _death.check();
    final r = await _inner.enqueue(
      id: id,
      kind: kind,
      bookId: bookId,
      pluginId: pluginId,
      itemId: itemId,
      title: title,
      files: files,
      targetBookId: targetBookId,
      author: author,
      encryptionScheme: encryptionScheme,
      metadataJson: metadataJson,
    );
    await _death.step('store.enqueue');
    return r;
  }

  @override
  Future<DownloadEntry> createPreparing({
    required String id,
    required String bookId,
    required String pluginId,
    required String itemId,
    required String title,
    String? author,
    String? metadataJson,
    DateTime? at,
  }) => _inner.createPreparing(
    id: id,
    bookId: bookId,
    pluginId: pluginId,
    itemId: itemId,
    title: title,
    author: author,
    metadataJson: metadataJson,
    at: at,
  );

  @override
  Future<DownloadRecord> attachPreparing(
    String entryId, {
    required List<NewDownloadFile> files,
    String? encryptionScheme,
    String? metadataJson,
  }) => _inner.attachPreparing(
    entryId,
    files: files,
    encryptionScheme: encryptionScheme,
    metadataJson: metadataJson,
  );

  @override
  Future<DownloadRecord?> find(String id) async {
    await _death.check();
    return _inner.find(id);
  }

  @override
  Future<DownloadRecord?> findByBook(String bookId) async {
    await _death.check();
    return _inner.findByBook(bookId);
  }

  @override
  Future<List<DownloadEntry>> findOpenByTitle(
    String pluginId,
    String itemId,
  ) async {
    await _death.check();
    return _inner.findOpenByTitle(pluginId, itemId);
  }

  @override
  Future<List<DownloadEntry>> queue({Set<DownloadEntryState>? states}) async {
    await _death.check();
    return _inner.queue(states: states);
  }

  @override
  Future<List<DownloadFileEntry>> files(String entryId) async {
    await _death.check();
    return _inner.files(entryId);
  }

  @override
  Future<DownloadRecord> update(
    String entryId, {
    DownloadEntryPatch? entry,
    List<DownloadFilePatch> files = const [],
  }) async {
    await _death.check();
    final r = await _inner.update(entryId, entry: entry, files: files);
    final what = [
      if (entry?.state != null) 'entry=${entry!.state!.name}',
      for (final f in files) '${f.ordinal}=${f.state?.name ?? '-'}',
    ];
    await _death.step('store.update ${what.join(' ')}');
    return r;
  }

  @override
  Future<bool> delete(String entryId) async {
    await _death.check();
    final r = await _inner.delete(entryId);
    await _death.step('store.delete');
    return r;
  }
}

final class _DyingFs implements ImportFileSystem {
  _DyingFs(this._disk, this._death);

  final _Disk _disk;
  final _Death _death;

  MemoryImportFileSystem get _mem => _disk.mem;

  static final _stagedName = RegExp(
    r'^/downloads/([^/]+)/staged/([0-9]+)(?:\.mp3)?$',
  );

  @override
  Future<ImportEntryInfo?> stat(String path) async {
    await _death.check();
    return _mem.stat(path);
  }

  @override
  Future<List<String>> list(String path) async {
    await _death.check();
    return _mem.list(path);
  }

  @override
  Future<String> resolveLinks(String path) async {
    await _death.check();
    return _mem.resolveLinks(path);
  }

  @override
  Future<ChunkReader> openRead(String path) async {
    await _death.check();
    return _mem.openRead(path);
  }

  @override
  Future<ChunkWriter> createWrite(String path) =>
      throw UnsupportedError('the fakes write through writeLength');

  @override
  Future<void> createDirectory(String path, {bool recursive = false}) async {
    await _death.check();
    if (await _mem.stat(path) != null) return;
    await _mem.createDirectory(path, recursive: recursive);
    await _death.step('fs.mkdir $path');
  }

  @override
  Future<void> rename(String from, String to) async {
    await _death.check();
    await _mem.rename(from, to);
    final staged = _stagedName.firstMatch(to);
    if (staged != null) {
      final id = '${staged[1]}/${staged[2]}';
      _disk.staged[id] = (_disk.staged[id] ?? 0) + 1;
    }
    await _death.step('fs.rename $from -> $to');
  }

  @override
  Future<void> delete(String path) async {
    await _death.check();
    if (await _mem.stat(path) == null) return;
    await _mem.delete(path);
    await _death.step('fs.delete $path');
  }

  /// Makes [path] [length] bytes long (an append or a whole write).
  Future<void> writeLength(String path, int length, String what) async {
    await _death.check();
    _mem.addGeneratedFile(path, length);
    await _death.step('fs.write $what $path $length');
  }

  Future<bool> exists(String path) async => (await stat(path))?.isFile ?? false;
}

final class _DyingVault implements DownloadKeyVault {
  _DyingVault(this._inner, this._death);

  final FakeDownloadKeyVault _inner;
  final _Death _death;

  @override
  Future<FileKeyMaterial?> read(DownloadEntry entry, int ordinal) async {
    await _death.check();
    return _inner.read(entry, ordinal);
  }

  @override
  Future<void> deleteFile(DownloadEntry entry, int ordinal) async {
    await _death.check();
    await _inner.deleteFile(entry, ordinal);
    await _death.step('keys.deleteFile $ordinal');
  }

  @override
  Future<void> deleteEntry(DownloadEntry entry) async {
    await _death.check();
    await _inner.deleteEntry(entry);
    await _death.step('keys.deleteEntry');
  }
}

// ---------------------------------------------------------------- fakes

/// Appends [_chunk] bytes per step to the part file, from the part file's
/// real length (like the range engine), and reports progress.
final class _DiskEngine implements TransferEngine {
  _DiskEngine(this._disk, this._fs, this._death);

  final _Disk _disk;
  final _DyingFs _fs;
  final _Death _death;
  final _events = StreamController<TransferEvent>.broadcast(sync: true);
  final Map<String, TransferRequest> running = {};
  final List<TransferRequest> started = [];

  @override
  Stream<TransferEvent> get events => _events.stream;

  @override
  Future<void> start(TransferRequest request) async {
    await _death.check();
    if (running.containsKey(request.id)) throw StateError('running');
    started.add(request);
    final onDisk = _disk.mem.lengthOf(request.partFile) ?? 0;
    if (request.offset != onDisk) {
      _disk.violations.add(
        'resume offset ${request.offset} but part file $onDisk '
        '(${request.id})',
      );
    }
    running[request.id] = request;
    unawaited(_run(request));
  }

  Future<void> _run(TransferRequest r) async {
    var length = _disk.mem.lengthOf(r.partFile) ?? 0;
    if (length > r.expectedBytes) length = 0;
    while (length < r.expectedBytes) {
      await Future<void>(() {});
      if (_death.dead || running[r.id] != r) return;
      final n = min(_chunk, r.expectedBytes - length);
      _disk.fetched[r.id] = (_disk.fetched[r.id] ?? 0) + n;
      length += n;
      await _fs.writeLength(r.partFile, length, 'part');
      _events.add(TransferProgress(r.id, bytesDone: length));
    }
    await Future<void>(() {});
    if (_death.dead || running.remove(r.id) == null) return;
    _events.add(TransferCompleted(r.id, bytes: length));
  }

  @override
  Future<void> pause(String id) async => running.remove(id);

  @override
  Future<void> cancel(String id) async => running.remove(id);
}

/// The system finishing, while no app process runs, what the dead process's
/// engine was transferring (iOS background session, Android work).
void _systemFinishes(_Disk disk, _DiskEngine engine) {
  for (final r in engine.running.values) {
    final length = disk.mem.lengthOf(r.partFile) ?? 0;
    disk.fetched[r.id] = (disk.fetched[r.id] ?? 0) + r.expectedBytes - length;
    disk.mem.addGeneratedFile(r.partFile, r.expectedBytes);
    disk.reports[r.id] = RecoveredFinished(
      r.entryId,
      r.ordinal,
      bytes: r.expectedBytes,
    );
  }
  engine.running.clear();
}

final class _Recovery implements TransferRecoverySource {
  _Recovery(this._disk, this._death);

  final _Disk _disk;
  final _Death _death;

  @override
  Future<List<RecoveredTransfer>> recoveredTransfers() async {
    await _death.check();
    return List.of(_disk.reports.values);
  }

  @override
  Future<void> acknowledge(String id) async {
    await _death.check();
    if (_disk.reports.remove(id) == null) return;
    await _death.step('engine.acknowledge $id');
  }
}

/// Verification and decryption on the fake disk, with the production
/// finisher's rules: a plain file is renamed into place; an encrypted one is
/// decrypted into a temporary file renamed into place, then its part file
/// and key are deleted; no part file but a staged one passes as it is.
final class _DiskFinisher implements FileFinisher {
  _DiskFinisher(this._disk, this._fs, this._vault);

  final _Disk _disk;
  final _DyingFs _fs;
  final _DyingVault _vault;

  Future<bool> _alreadyStaged(String part, String staged) async =>
      !await _fs.exists(part) && await _fs.exists(staged);

  @override
  Future<FileStepResult> verify(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    final part = _paths.partFile(entry.id, file.ordinal);
    final staged = _paths.stagedFile(entry.id, file.ordinal, 'mp3');
    if (await _alreadyStaged(part, staged)) return const FileStepPassed();
    final length = (await _fs.stat(part))?.sizeBytes;
    if (length != file.sizeBytes) {
      _disk.violations.add('verify saw $length of ${file.sizeBytes}');
      await _fs.delete(part);
      return const FileStepDiscard();
    }
    if (entry.encryptionScheme == null) {
      await _fs.createDirectory(
        '${_paths.entryDirectory(entry.id)}/staged',
        recursive: true,
      );
      await _fs.rename(part, staged);
    }
    return const FileStepPassed();
  }

  @override
  Future<FileStepResult> decrypt(
    DownloadEntry entry,
    DownloadFileEntry file,
  ) async {
    final part = _paths.partFile(entry.id, file.ordinal);
    final staged = _paths.stagedFile(entry.id, file.ordinal, 'mp3');
    final temp = _paths.decryptTempFile(
      _paths.stagedFile(entry.id, file.ordinal, 'mp3'),
    );
    if (await _alreadyStaged(part, staged)) {
      await _vault.deleteFile(entry, file.ordinal);
      return const FileStepPassed();
    }
    final key = await _vault.read(entry, file.ordinal);
    if (key == null) {
      _disk.violations.add('key of ${entry.id}/${file.ordinal} lost');
      return const FileStepFailed('decrypt-failed');
    }
    key.wipe();
    await _fs.delete(temp);
    await _fs.createDirectory(
      '${_paths.entryDirectory(entry.id)}/staged',
      recursive: true,
    );
    await _fs.writeLength(temp, file.sizeBytes, 'plain');
    await _fs.rename(temp, staged);
    await _fs.delete(part);
    await _vault.deleteFile(entry, file.ordinal);
    return const FileStepPassed();
  }

  @override
  void abandon(String entryId, int ordinal) {}
}

/// The library's import: moves every staged file into the library, then
/// records the import under the idempotency key; a repeat is a no-op.
final class _Library implements HandoffHandler {
  _Library(this._disk, this._fs, this._death);

  final _Disk _disk;
  final _DyingFs _fs;
  final _Death _death;

  @override
  Future<void> handOff(HandoffRequest request) async {
    await _death.check();
    if (_disk.imported.contains(request.idempotencyKey)) return;
    for (final f in request.files) {
      final dest = '/library/${request.entry.bookId}/${f.ordinal}';
      if (await _fs.exists(f.path)) {
        await _fs.createDirectory(
          '/library/${request.entry.bookId}',
          recursive: true,
        );
        await _fs.rename(f.path, dest);
      } else if (!await _fs.exists(dest)) {
        throw StateError('staged file ${f.ordinal} missing');
      }
    }
    _disk.imported.add(request.idempotencyKey);
    _disk.imports++;
    await _death.step('library.import');
  }
}

// --------------------------------------------------------------- process

final class _Process {
  _Process(this.disk, this.death) {
    fs = _DyingFs(disk, death);
    final vault = _DyingVault(disk.vault, death);
    store = _DyingStore(DriftDownloadStore(disk.db, clock: disk.clock), death);
    engine = _DiskEngine(disk, fs, death);
    finisher = _DiskFinisher(disk, fs, vault);
    var ids = 0;
    manager = DownloadManager(
      store: store,
      engine: engine,
      clock: disk.clock,
      paths: _paths,
      finisher: finisher,
      handoff: HandoffRegistry()
        ..register(DownloadKind.audiobook, _Library(disk, fs, death)),
      allowlistFor: (_) => DomainAllowlist.parse([rigFileHost]),
      descriptorLookup: (entry) async {
        await death.check();
        return disk.descriptor;
      },
      cleanup: DownloadCleanup(fs, _paths),
      keyVault: vault,
      idGenerator: () => ++ids == 1 ? _Disk.entryId : _Disk.bookId,
    );
    reconciler = DownloadReconciler(
      store: store,
      paths: _paths,
      fileSystem: fs,
      recovery: disk.native ? _Recovery(disk, death) : null,
    );
  }

  final _Disk disk;
  final _Death death;
  late final _DyingFs fs;
  late final _DyingStore store;
  late final _DiskEngine engine;
  late final _DiskFinisher finisher;
  late final DownloadManager manager;
  late final DownloadReconciler reconciler;

  /// Steps taken when [launch] returned.
  int? stepsAtLaunch;

  /// The first process: the user downloads the title.
  Future<void> enqueue() async {
    if (disk.encrypted) {
      final key = disk.descriptor.contentKey!;
      for (var i = 0; i < _Disk.sizes.length; i++) {
        disk.vault.put(
          _Disk.entryId,
          i,
          FileKeyMaterial(scheme: key.scheme, key: key.key, iv: key.iv!),
        );
      }
    }
    unawaited(
      manager.enqueue(
        DownloadRequest(
          pluginId: rigPluginId,
          itemId: 'item',
          title: 'Dracula',
          descriptor: disk.descriptor,
        ),
      ),
    );
    await _drive();
  }

  /// A later process: the app launches again.
  Future<void> launch() async {
    final done = manager.launch(reconciler).then((_) {
      stepsAtLaunch = death.steps;
    });
    unawaited(done);
    while (stepsAtLaunch == null && !death.dead) {
      await pumpEventQueue();
    }
    if (death.dead) return;
    await _drive();
  }

  /// Runs until the entry is finished or the process is dead.
  Future<void> _drive() async {
    final raw = DriftDownloadStore(disk.db, clock: disk.clock);
    for (var i = 0; i < 500; i++) {
      await pumpEventQueue();
      if (death.dead) return;
      final record = await raw.find(_Disk.entryId);
      if (record == null) continue;
      expect(
        record.entry.state,
        isNot(DownloadEntryState.needsAttention),
        reason: '${record.entry.stateReason}; steps: ${death.log}',
      );
      if (record.entry.state == DownloadEntryState.finished) {
        await manager.idle;
        return;
      }
    }
    fail('the download did not finish: ${death.log}');
  }

  /// Kills the process: nothing it started goes on, except, in native
  /// mode, the system's transfers.
  void kill() {
    if (disk.native) _systemFinishes(disk, engine);
    engine.running.clear();
  }

  Future<void> close() async {
    if (!death.dead) await manager.dispose();
  }
}

// ----------------------------------------------------------- the harness

late LibraryDatabase _db;

Future<_Disk> _freshDisk({
  required bool encrypted,
  required bool native,
}) async {
  await _db.customStatement('DELETE FROM download_files');
  await _db.customStatement('DELETE FROM downloads');
  return _Disk(encrypted: encrypted, native: native, db: _db);
}

/// Everything that must hold once the title is in the library. The
/// finished entry's (empty) folder goes at the next launch's sweep, so
/// [swept] says whether a launch has run since.
Future<void> _expectDone(_Disk disk, String run, {bool swept = true}) async {
  final raw = DriftDownloadStore(disk.db, clock: disk.clock);
  final record = (await raw.find(_Disk.entryId))!;
  expect(record.entry.state, DownloadEntryState.finished, reason: run);
  expect(disk.violations, isEmpty, reason: run);
  expect(disk.imports, 1, reason: 'hand-off exactly once; $run');
  for (var i = 0; i < _Disk.sizes.length; i++) {
    final id = disk.fileId(i);
    expect(disk.staged[id], 1, reason: 'staged exactly once: $id; $run');
    expect(
      disk.fetched[id],
      _Disk.sizes[i],
      reason: 'downloaded once: $id; $run',
    );
    expect(
      disk.mem.lengthOf('/library/${_Disk.bookId}/$i'),
      _Disk.sizes[i],
      reason: run,
    );
    expect(record.files[i].state, DownloadFileState.complete, reason: run);
    expect(record.files[i].attempts, 1, reason: 'no restart attempt; $run');
  }
  expect(disk.mem.filesUnder(_root), isEmpty, reason: run);
  if (swept) expect(disk.mem.directoriesUnder(_root), isEmpty, reason: run);
  expect(disk.vault.isEmpty, isTrue, reason: 'keys gone after use; $run');
  expect(disk.reports, isEmpty, reason: 'native reports consumed; $run');
}

/// Runs the title through processes that die at [kills] (one per process;
/// null = runs to the end), then checks the end state and that one more
/// launch changes nothing.
Future<void> _run(
  List<int?> kills, {
  required bool encrypted,
  required bool native,
}) async {
  final disk = await _freshDisk(encrypted: encrypted, native: native);
  final run = 'kills $kills, encrypted $encrypted, native $native';
  final processes = <_Process>[];
  for (final (i, killAt) in [...kills, null].indexed) {
    final p = _Process(disk, _Death(killAt));
    processes.add(p);
    if (i == 0) {
      await p.enqueue();
    } else {
      await p.launch();
    }
    if (p.death.dead) {
      p.kill();
    } else {
      break;
    }
  }
  await _expectDone(
    disk,
    '$run; last steps ${processes.last.death.log}',
    swept: false,
  );
  for (final p in processes) {
    await p.close();
  }
  // Another launch: nothing to do, nothing done.
  final raw = DriftDownloadStore(disk.db, clock: disk.clock);
  final before = await raw.find(_Disk.entryId);
  final again = _Process(disk, _Death());
  await again.manager.launch(again.reconciler);
  await again.manager.idle;
  expect(again.engine.started, isEmpty, reason: run);
  expect(
    again.death.log,
    anyOf(isEmpty, ['fs.delete $_root/${_Disk.entryId}']),
    reason: 'only the sweep of the finished folder; $run',
  );
  final after = await raw.find(_Disk.entryId);
  expect(after!.entry.updatedAt, before!.entry.updatedAt, reason: run);
  await again.close();
  await _expectDone(disk, run);
}

/// The number of steps of an undisturbed run.
Future<int> _stepsOfFullRun({
  required bool encrypted,
  required bool native,
}) async {
  final disk = await _freshDisk(encrypted: encrypted, native: native);
  final p = _Process(disk, _Death());
  await p.enqueue();
  await _expectDone(disk, 'no kill', swept: false);
  await p.close();
  return p.death.steps;
}

/// For a first process killed at [firstKill], the steps the next launch
/// takes before scheduling (reconcile and sweep).
Future<int> _launchSteps(
  int firstKill, {
  required bool encrypted,
  required bool native,
}) async {
  final disk = await _freshDisk(encrypted: encrypted, native: native);
  final first = _Process(disk, _Death(firstKill));
  await first.enqueue();
  if (!first.death.dead) return 0;
  first.kill();
  final second = _Process(disk, _Death());
  await second.launch();
  await second.close();
  return second.stepsAtLaunch ?? 0;
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    _db = LibraryDatabase(NativeDatabase.memory());
  });
  tearDownAll(() => _db.close());

  for (final encrypted in [false, true]) {
    for (final native in [false, true]) {
      final name =
          '${encrypted ? 'encrypted' : 'plain'} two-file entry, '
          '${native ? 'native engine finishing in the background' : 'transfers die with the process'}';
      test('$name: killed after every step, then relaunched', () async {
        final steps = await _stepsOfFullRun(
          encrypted: encrypted,
          native: native,
        );
        expect(steps, greaterThan(10));
        for (var k = 1; k <= steps; k++) {
          await _run([k], encrypted: encrypted, native: native);
        }
      });

      test('$name: the relaunch is killed too, at every launch step', () async {
        final steps = await _stepsOfFullRun(
          encrypted: encrypted,
          native: native,
        );
        var doubleKills = 0;
        for (var k = 1; k <= steps; k++) {
          final launch = await _launchSteps(
            k,
            encrypted: encrypted,
            native: native,
          );
          for (var m = 1; m <= launch; m++) {
            doubleKills++;
            await _run([k, m], encrypted: encrypted, native: native);
          }
        }
        expect(doubleKills, greaterThan(0));
      });
    }
  }

  group('reconcile rules', () {
    late DownloadManagerRig rig;
    late MemoryImportFileSystem mem;
    late DownloadReconciler reconciler;

    setUp(() {
      mem = MemoryImportFileSystem();
      rig = DownloadManagerRig(fileSystem: mem);
      reconciler = DownloadReconciler(
        store: rig.store,
        paths: _paths,
        fileSystem: mem,
      );
    });
    tearDown(() => rig.close());

    String part(String title, int n) => _paths.partFile(rig.idOf(title), n);

    Future<DownloadFileEntry> file(String title, int n) async =>
        (await rig.store.files(rig.idOf(title)))[n];

    test('an active entry goes back in line in its order and resumes from '
        'the part file, never from a larger stored count', () async {
      await rig.enqueue(
        'A',
        descriptor: DownloadManagerRig.descriptor(slug: 'A', sizes: [5000]),
      );
      await rig.enqueue('B');
      await rig.store.update(
        rig.idOf('A'),
        files: const [DownloadFilePatch(0, bytesDone: 4000)],
      );
      mem.addGeneratedFile(part('A', 0), 3000);
      final report = await reconciler.reconcile();
      expect(report.requeued, [rig.idOf('A'), rig.idOf('B')]);
      expect(await rig.titlesIn(DownloadEntryState.queued), ['A', 'B']);
      final a = await file('A', 0);
      expect(a.state, DownloadFileState.pending);
      expect(a.bytesDone, 3000);
      expect(a.attempts, 0, reason: 'the resume counts the attempt again');
      expect(a.errorCode, isNull);
    });

    test('a missing part file restarts from zero without failing', () async {
      await rig.enqueue('A');
      await rig.store.update(
        rig.idOf('A'),
        files: const [
          DownloadFilePatch(0, bytesDone: 600, etag: Patch.set('"v1"')),
        ],
      );
      final report = await reconciler.reconcile();
      expect(report.restarted, ['${rig.idOf('A')}/0']);
      final a = await file('A', 0);
      expect(a.bytesDone, 0);
      expect(a.etag, isNull);
      expect(a.state, DownloadFileState.pending);
      expect((await rig.entryOf('A')).state, DownloadEntryState.queued);
    });

    test('a part file longer than the file is discarded', () async {
      await rig.enqueue('A');
      mem.addGeneratedFile(part('A', 0), 1500);
      await reconciler.reconcile();
      expect(mem.lengthOf(part('A', 0)), isNull);
      expect((await file('A', 0)).bytesDone, 0);
    });

    test('paused, waiting, needs-attention and finished entries keep their '
        'state; a stale cellular override is cleared', () async {
      for (final t in ['Paused', 'Waiting', 'Attention', 'Done']) {
        await rig.enqueue(t);
      }
      await rig.pause('Paused');
      await rig.store.update(
        rig.idOf('Waiting'),
        entry: DownloadEntryPatch(
          state: DownloadEntryState.waiting,
          stateReason: Patch.set(WaitingReason.wifi.code),
          cellularOnce: true,
        ),
      );
      await rig.store.update(
        rig.idOf('Attention'),
        entry: const DownloadEntryPatch(
          state: DownloadEntryState.needsAttention,
          stateReason: Patch.set('network'),
        ),
        files: const [
          DownloadFilePatch(
            0,
            state: DownloadFileState.failed,
            errorCode: Patch.set('network'),
          ),
        ],
      );
      await rig.store.update(
        rig.idOf('Done'),
        entry: const DownloadEntryPatch(state: DownloadEntryState.finished),
      );
      final attention = await rig.store.find(rig.idOf('Attention'));
      final done = await rig.store.find(rig.idOf('Done'));
      await reconciler.reconcile();
      expect(await rig.titlesIn(DownloadEntryState.paused), ['Paused']);
      final waiting = await rig.entryOf('Waiting');
      expect(waiting.state, DownloadEntryState.waiting);
      expect(waiting.stateReason, WaitingReason.wifi.code);
      expect(waiting.cellularOnce, isFalse);
      expect(
        (await rig.store.find(rig.idOf('Attention')))!.entry.updatedAt,
        attention!.entry.updatedAt,
      );
      expect(
        (await rig.store.find(rig.idOf('Done')))!.entry.updatedAt,
        done!.entry.updatedAt,
      );
    });

    test('running twice gives the same rows', () async {
      await rig.enqueue('A', files: 3);
      await rig.enqueue('B');
      mem.addGeneratedFile(part('A', 0), 400);
      await reconciler.reconcile();
      final once = await rig.snapshot();
      final second = await reconciler.reconcile();
      expect(await rig.snapshot(), once);
      expect(second.requeued, isEmpty);
      expect(second.restarted, isEmpty);
      expect(second.resumed, isEmpty);
    });

    test(
      'a native finish is adopted once, however often it is reported',
      () async {
        await rig.enqueue('A');
        mem.addGeneratedFile(part('A', 0), 1000);
        final recovery = _ListRecovery([
          RecoveredFinished(rig.idOf('A'), 0, bytes: 1000),
        ]);
        final native = DownloadReconciler(
          store: rig.store,
          paths: _paths,
          fileSystem: mem,
          recovery: recovery,
        );
        final first = await native.reconcile();
        expect(first.adopted, ['${rig.idOf('A')}/0']);
        expect((await file('A', 0)).state, DownloadFileState.downloaded);
        expect(recovery.acknowledged, [rig.transferOf('A', 0)]);
        // The engine reports it again (a death before the acknowledgement).
        recovery.reports.add(RecoveredFinished(rig.idOf('A'), 0, bytes: 1000));
        final before = await rig.snapshot();
        final second = await native.reconcile();
        expect(second.adopted, isEmpty);
        expect(await rig.snapshot(), before);
      },
    );

    test('a transfer still running natively is stopped and resumed from its '
        'part file', () async {
      await rig.enqueue('A');
      mem.addGeneratedFile(part('A', 0), 300);
      final recovery = _ListRecovery([RecoveredRunning(rig.idOf('A'), 0)]);
      final report = await DownloadReconciler(
        store: rig.store,
        paths: _paths,
        fileSystem: mem,
        recovery: recovery,
      ).reconcile();
      expect(recovery.acknowledged, [rig.transferOf('A', 0)]);
      expect(report.resumed, ['${rig.idOf('A')}/0']);
      expect((await file('A', 0)).bytesDone, 300);
    });

    test('a complete file whose staged copy is gone starts again while the '
        'entry still has files to do', () async {
      await rig.enqueue('A', files: 2);
      await rig.completeFile('A', 0);
      expect((await file('A', 0)).state, DownloadFileState.complete);
      final report = await reconciler.reconcile();
      expect(report.restarted, contains('${rig.idOf('A')}/0'));
      expect((await file('A', 0)).state, DownloadFileState.pending);
    });

    test('a launch hands a consistent queue to the scheduler', () async {
      await rig.enqueue('A');
      mem.addGeneratedFile(part('A', 0), 700);
      await rig.manager.dispose();
      final second = DownloadManager(
        store: rig.store,
        engine: rig.engine,
        clock: rig.clock,
        paths: _paths,
        finisher: StubFileFinisher(),
        handoff: HandoffRegistry(),
        allowlistFor: (_) => DomainAllowlist.parse([rigFileHost]),
        descriptorLookup: (entry) async => DownloadManagerRig.descriptor(),
        cleanup: DownloadCleanup(mem, _paths),
      );
      addTearDown(second.dispose);
      final started = rig.engine.started.length;
      // The old transfer died with its process.
      await rig.engine.pause(rig.transferOf('A', 0));
      final report = await second.launch(reconciler);
      expect(report.reconciled.requeued, [rig.idOf('A')]);
      expect(rig.engine.started, hasLength(started + 1));
      expect(rig.engine.started.last.offset, 700);
      expect((await rig.entryOf('A')).state, DownloadEntryState.active);
      expect(mem.lengthOf(part('A', 0)), 700, reason: 'the sweep kept it');
    });

    test('after a restart a looked-up descriptor must match the stored '
        'files, or the entry needs attention', () async {
      await rig.enqueue('A', files: 2);
      await rig.enqueue('B');
      await rig.manager.dispose();
      DownloadManager relaunched(DownloadDescriptor Function(String) give) {
        final m = DownloadManager(
          store: rig.store,
          engine: rig.engine,
          clock: rig.clock,
          paths: _paths,
          finisher: StubFileFinisher(),
          handoff: HandoffRegistry(),
          allowlistFor: (_) => DomainAllowlist.parse([rigFileHost]),
          descriptorLookup: (entry) async => give(entry.title),
          cleanup: DownloadCleanup(mem, _paths),
        );
        addTearDown(m.dispose);
        return m;
      }

      for (final t in ['A', 'B']) {
        await rig.engine.pause(rig.transferOf(t, 0));
      }
      final started = rig.engine.started.length;
      // "A" comes back with a different size for file 1; "B" as enqueued.
      final second = relaunched(
        (title) => title == 'A'
            ? DownloadManagerRig.descriptor(slug: 'A', sizes: [1000, 999])
            : DownloadManagerRig.descriptor(slug: 'B'),
      );
      await second.launch(reconciler);
      await second.idle;
      final a = await rig.entryOf('A');
      expect(a.state, DownloadEntryState.needsAttention);
      expect(a.stateReason, DownloadManager.descriptorMismatch);
      expect(rig.engine.started.skip(started).map((r) => r.entryId), [
        rig.idOf('B'),
      ]);
    });
  });
}

final class _ListRecovery implements TransferRecoverySource {
  _ListRecovery(this.reports);

  final List<RecoveredTransfer> reports;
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
