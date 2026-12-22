/// Step definitions for the `downloads` domain features. A step that still
/// throws waits for the task named by its scenario's `@wip` tag (SRD-305 to
/// SRD-315, SRD-328 and SRD-331 for the owner-run ones). The scenarios run
/// on `DownloadManagerRig` (`test/support/download_manager_rig.dart`): a real
/// manager and store over the fake transfer engine and a fake clock; the
/// range-engine scenarios run the real `HttpRangeEngine` against the fake
/// range server (`tools/fake-range-server`, `RangeEngineRig`), on its own or
/// under a manager.
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/decrypt_fixtures.dart';
import '../support/download_manager_rig.dart';
import '../support/fake_range_server.dart';
import '../support/import_test_file_systems.dart';
import '../support/linking_file_system.dart';
import '../support/range_engine_rig.dart';
import '../support/secure_transfer_fakes.dart';
import 'library_storage_steps.dart' show deviceOfflineKey;
import 'registry.dart';

Never _pending(String step) => throw UnimplementedError(step);

/// Where the scenario's [DownloadManagerRig] lives in the context.
const downloadsRigKey = 'downloads.rig';
const _firstStartKey = 'downloads.first-start';
const _titlesKey = 'downloads.titles';
const _beforeStartKey = 'downloads.before-start';
const _expectedNextKey = 'downloads.expected-next';
const _leftKey = 'downloads.left-slot';
const _controlsKey = 'downloads.controls';
const _netPluginKey = 'downloads.net-plugin';

/// What the pause/resume/cancel/retry scenarios remember.
final class _Controls {
  _Controls(this.title);

  final String title;

  /// A cancel left waiting for its confirmation.
  Future<ControlOutcome>? cancelling;

  /// Engine starts seen before the control under test.
  int startedBefore = 0;
}

_Controls _controls(ScenarioContext ctx) =>
    ctx[_controlsKey] as _Controls? ??
    (throw StateError('No entry under control in this scenario'));

const _bytesPerMb = 1024 * 1024;

/// Enqueues [title] with one file of [size] bytes and reports [done] bytes.
Future<void> _titleAtBytes(
  ScenarioContext ctx,
  String title,
  int size,
  int done,
) async {
  final rig = _rig(ctx);
  await rig.enqueue(
    title,
    descriptor: DownloadManagerRig.descriptor(
      slug: title,
      sizes: [size],
      expiresAt: rig.clock.now().add(const Duration(hours: 1)),
    ),
  );
  rig.engine.progress(rig.transferOf(title, 0), done);
  await rig.settle();
  ctx[_controlsKey] = _Controls(title);
}

DownloadManagerRig _rig(ScenarioContext ctx) =>
    ctx[downloadsRigKey] as DownloadManagerRig? ??
    (throw StateError('No download manager in this scenario'));

const _gigabyte = 1000000000;
const _worldKey = 'downloads.storage-world';
const _libraryFiles = ['/library/books/book.m4b', '/library/covers/c.jpg'];

/// What the storage and cleanup scenarios remember: the free space and the
/// in-memory file system (with the library files next to the downloads).
final class _StorageWorld {
  int? freeBytes;
  MemoryImportFileSystem? memory;
  LinkingFileSystem? fs;
  final vault = FakeDownloadKeyVault();
  String? entryId;
}

_StorageWorld _world(ScenarioContext ctx) =>
    ctx[_worldKey] as _StorageWorld? ?? (throw StateError('No file system'));

/// Replaces the scenario's (still empty) manager with one that has a
/// free-space probe and/or the in-memory file system.
Future<DownloadManagerRig> _storageRig(
  ScenarioContext ctx, {
  int? freeBytes,
  bool files = false,
}) async {
  final world = ctx[_worldKey] as _StorageWorld? ?? _StorageWorld();
  ctx[_worldKey] = world;
  if (freeBytes != null) world.freeBytes = freeBytes;
  if (files && world.memory == null) {
    world.memory = MemoryImportFileSystem();
    for (final f in _libraryFiles) {
      world.memory!.addFile(f, [1, 2, 3]);
    }
    world.fs = LinkingFileSystem(world.memory!);
  }
  final old = _rig(ctx);
  expect(old.outcomes, isEmpty, reason: 'configure the manager first');
  await old.close();
  final rig = DownloadManagerRig(
    freeBytes: world.freeBytes,
    fileSystem: world.fs,
    keyVault: world.vault,
  );
  ctx[downloadsRigKey] = rig;
  addTearDown(rig.close);
  return rig;
}

/// The scenario's manager, with a (large) free-space probe when it has none.
Future<DownloadManagerRig> _withProbe(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  if (rig.freeSpace != null) return rig;
  return _storageRig(ctx, freeBytes: 100 * _gigabyte);
}

/// Whether the scenario runs a download manager (the shared "nothing is
/// stored" step dispatches on it).
bool hasDownloadManager(ScenarioContext ctx) => ctx[downloadsRigKey] != null;

/// "nothing is stored" for downloads: something was enqueued, yet no row
/// exists and no transfer was asked for.
Future<void> expectNoDownloadStored(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  expect(rig.outcomes, isNotEmpty, reason: 'nothing was enqueued');
  expect(await rig.store.queue(), isEmpty);
  expect(rig.engine.started, isEmpty);
}

/// Enqueues filler titles until every slot is taken.
Future<void> _fillSlots(DownloadManagerRig rig) async {
  var n = 0;
  while ((await rig.titlesIn(DownloadEntryState.active)).length <
      DownloadLimits.maxActiveEntries) {
    await rig.enqueue('Filler ${++n}');
  }
}

/// The title that left its slot is out, and the oldest queued one took it.
Future<void> _expectNextStarted(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  final next = ctx[_expectedNextKey]! as String;
  final left = ctx[_leftKey]! as String;
  final active = await rig.titlesIn(DownloadEntryState.active);
  expect(active, contains(next));
  expect(active, isNot(contains(left)));
  expect(active, hasLength(DownloadLimits.maxActiveEntries));
  expect(rig.transferringTitles, unorderedEquals(active));
  expect(rig.startOrder.last, next);
}

// ------------------------------------------------- range-engine scenarios

const _rangeKey = 'downloads.range';
const _title = 'Range';

/// A range-engine scenario: one virtual file on its own fake range server,
/// the real `HttpRangeEngine` and, for "the transfer runs", a manager over
/// that engine. "MB" in these steps is MiB.
final class _RangeScenario {
  _RangeScenario(this.rig, this.size);

  static const name = 'book.bin';

  final RangeEngineRig rig;

  /// The server's file size and what the descriptor declares.
  final int size;
  int? declared;
  int get expected => declared ?? size;

  /// Fault parameters of the file URL (tools/fake-range-server/README.md).
  final Map<String, Object> params = {};

  /// Bytes in the part file before the transfer, and their validators.
  int seeded = 0;
  String? etag;
  String? lastModified;

  /// Validator labels of the scenario ("v1") to the ETags they stand for
  /// (null: changed on the server, not known here).
  final Map<String, String?> validators = {};

  /// The transfer that ran, its part file, its last event and the manager
  /// it ran under (null when it ran on the engine directly).
  String? id;
  String partFile = '';
  TransferEvent? last;
  DownloadManagerRig? manager;

  Uri get url => rig.server.file(name, {'size': size, ...params});

  List<TransferEvent> get events =>
      rig.eventsOf(id ?? (throw StateError('No transfer ran')));

  Future<List<Map<String, Object?>>> get requests =>
      rig.server.requestsFor(name);
}

Future<_RangeScenario> _startRange(ScenarioContext ctx, int sizeMb) async {
  final scenario = _RangeScenario(await RangeEngineRig.start(), sizeMb * mib);
  scenario.partFile = scenario.rig.partFile(_RangeScenario.name);
  ctx[_rangeKey] = scenario;
  return scenario;
}

_RangeScenario _range(ScenarioContext ctx) =>
    ctx[_rangeKey] as _RangeScenario? ??
    (throw StateError('No fake range server in this scenario'));

/// Puts the first [mb] MB of the (fault-free) file in the part file.
Future<_RangeScenario> _seedPart(ScenarioContext ctx, int mb) async {
  final s = _range(ctx);
  final seeded = await s.rig.seedPartFile(
    _RangeScenario.name,
    size: s.size,
    length: mb * mib,
  );
  s
    ..seeded = mb * mib
    ..etag = seeded.etag
    ..lastModified = seeded.lastModified;
  return s;
}

/// Runs the transfer on the engine, resuming from the part file (if any)
/// with its stored validators, until its last event.
Future<void> _transferOnEngine(_RangeScenario s) async {
  final request = s.rig.request(
    _RangeScenario.name,
    size: s.size,
    expected: s.expected,
    url: s.url,
    offset: s.seeded,
    etag: s.etag,
    lastModified: s.lastModified,
  );
  s.id = request.id;
  s.last = await s.rig.run(request);
}

/// Enqueues the file with a manager over the real engine and waits until
/// the manager has handled the engine's last event.
Future<void> _transferThroughManager(_RangeScenario s) async {
  final manager = DownloadManagerRig(
    transferEngine: s.rig.engine,
    downloadsRoot: s.rig.directory.path,
  );
  addTearDown(manager.close);
  s.manager = manager;
  final last = s.rig.engine.events.firstWhere(
    (e) => e is TransferCompleted || e is TransferFailed,
  );
  await manager.enqueue(
    _title,
    descriptor: DownloadDescriptor(
      files: [
        DownloadFile(url: s.url, sizeBytes: s.expected, mimeType: 'audio/mpeg'),
      ],
    ),
  );
  s.last = await last;
  await manager.settle();
  final entryId = manager.idOf(_title);
  s
    ..id = '$entryId/0'
    ..partFile = DownloadPaths(s.rig.directory.path).partFile(entryId, 0);
}

/// The part file holds exactly the server's file of [size] bytes.
Future<void> _expectWholeFile(_RangeScenario s, int size) async {
  expect(File(s.partFile).lengthSync(), size);
  expect(
    await RangeEngineRig.sha256OfFile(s.partFile),
    await s.rig.server.sha256Of(size),
  );
}

/// The seeded bytes were dropped: a restart came before any progress, and
/// the first progress after it counts from zero.
void _expectTruncated(ScenarioContext ctx) {
  final s = _range(ctx);
  expect(s.seeded, greaterThan(0), reason: 'no part file was seeded');
  final events = s.events;
  final restart = events.indexWhere((e) => e is TransferRestarted);
  expect(restart, isNonNegative, reason: 'no restart was reported');
  expect(events.take(restart).whereType<TransferProgress>(), isEmpty);
  final after = events.skip(restart).whereType<TransferProgress>();
  expect(after.first.bytesDone, 0);
  for (final label in s.validators.keys.where((k) => s.validators[k] != null)) {
    // The old validator is not the one reported for the new bytes.
    expect(after.first.etag, isNot(s.validators[label]));
  }
}

/// The transfer took the whole file from byte zero and completed. Without
/// a fake range server (the manager over the fake engine), the file's
/// transfer was last started from offset zero.
Future<void> _expectRestartedFromZero(ScenarioContext ctx) async {
  final s = ctx[_rangeKey] as _RangeScenario?;
  if (s == null) {
    final rig = _rig(ctx);
    expect(rig.engine.started, isNotEmpty, reason: 'no transfer started');
    expect(rig.engine.started.last.offset, 0);
    return;
  }
  expect(s.events.whereType<TransferRestarted>(), isNotEmpty);
  expect(s.last, isA<TransferCompleted>());
  expect((s.last! as TransferCompleted).bytes, s.size);
  final log = await s.requests;
  expect(log.where((r) => r['status'] == 200), hasLength(1));
  await _expectWholeFile(s, s.size);
}

// ------------------------------------------- restart and reconcile (3.13)

const _restartTitle = 'Dracula';

String _partOf(String entryId) =>
    DownloadPaths('/downloads').partFile(entryId, 0);
const _partBytesKey = 'downloads.restart.part-bytes';

/// The app starts (again): after a death, a new manager over the same rows
/// and files; then reconcile, sweep and schedule, in that order. Shared by
/// "the app starts" and "the app launches again".
Future<void> relaunchDownloads(ScenarioContext ctx) async {
  await _rig(ctx).launch();
}

/// One title ([sizeBytes], one file) enqueued on a rig with files, its
/// progress flushed at half of [partBytes], then the process dies with
/// [partBytes] in the part file (none when 0). The plugin gives the same
/// descriptor again after the restart.
Future<DownloadManagerRig> _diedMidFile(
  ScenarioContext ctx, {
  required int sizeBytes,
  int partBytes = 0,
  bool encrypted = false,
}) async {
  final rig = await _storageRig(ctx, files: true);
  final descriptor = DownloadManagerRig.descriptor(
    slug: _restartTitle,
    sizes: [sizeBytes],
    encrypted: encrypted,
  );
  await rig.enqueue(_restartTitle, descriptor: descriptor);
  final id = rig.idOf(_restartTitle);
  rig.pluginDescriptors[id] = descriptor;
  final transfer = rig.transferOf(_restartTitle, 0);
  rig.clock.advance(DownloadLimits.progressFlushInterval);
  rig.engine.progress(transfer, partBytes ~/ 2);
  await rig.settle();
  if (partBytes > 0) {
    _world(ctx).memory!.addGeneratedFile(_partOf(id), partBytes);
    rig.engine.progress(transfer, partBytes);
    await rig.settle();
  }
  ctx[_partBytesKey] = partBytes;
  await rig.kill();
  return rig;
}

/// Three titles: "Active" transferring with a part file, "Paused" paused
/// with one, "Queued" behind them; the device reboots onto cellular with
/// the Wi-Fi-only default on, and "Paused" had a one-off cellular override.
Future<void> _rebootWithPausedAndActive(ScenarioContext ctx) async {
  final rig = await _storageRig(ctx, files: true);
  final memory = _world(ctx).memory!;
  for (final title in ['Active', 'Paused', 'Queued']) {
    final descriptor = DownloadManagerRig.descriptor(slug: title);
    await rig.enqueue(title, descriptor: descriptor);
    rig.pluginDescriptors[rig.idOf(title)] = descriptor;
  }
  expect(await rig.titlesIn(DownloadEntryState.active), ['Active', 'Paused']);
  memory
    ..addGeneratedFile(_partOf(rig.idOf('Active')), 300)
    ..addGeneratedFile(_partOf(rig.idOf('Paused')), 200);
  expect(await rig.pause('Paused'), isTrue);
  await rig.store.update(
    rig.idOf('Paused'),
    entry: const DownloadEntryPatch(cellularOnce: true),
  );
  await rig.kill();
  rig.connectivity.kind = NetworkKind.cellular;
}

Future<void> _expectResumeWhenAllowed(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  // On cellular with Wi-Fi only on: back in line, waiting, nothing started.
  expect(rig.lastLaunch!.reconciled.requeued, contains(rig.idOf('Active')));
  expect(await rig.titlesIn(DownloadEntryState.waiting), ['Active', 'Queued']);
  expect(rig.engine.started, isEmpty);
  expect((await rig.entryOf('Paused')).cellularOnce, isFalse);
  rig.connectivity.kind = NetworkKind.wifi;
  await rig.settle();
  expect(rig.startOrder, ['Active', 'Queued']);
  expect(rig.engine.started.first.offset, 300, reason: 'from the part file');
  expect(await rig.titlesIn(DownloadEntryState.active), ['Active', 'Queued']);
}

Future<void> _expectNativeFinishOnce(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  final finisher = rig.finisher as StubFileFinisher;
  final id = rig.idOf(_restartTitle);
  expect(rig.lastLaunch!.reconciled.adopted, ['$id/0']);
  expect(rig.recovery.acknowledged, ['$id/0']);
  expect(rig.engine.started, isEmpty, reason: 'nothing downloaded again');
  expect(finisher.verified, ['$id/0']);
  expect(finisher.decrypted, ['$id/0']);
  final record = (await rig.store.find(id))!;
  expect(record.files.single.state, DownloadFileState.complete);
  expect(record.entry.state, DownloadEntryState.finished);
  expect(rig.audiobooks.requests, hasLength(1));
  // The engine reports it once more, and the app starts again: nothing.
  rig.recovery.reports.add(RecoveredFinished(id, 0, bytes: 1000));
  final before = await rig.snapshot();
  await rig.kill();
  await rig.launch();
  expect(finisher.verified, ['$id/0']);
  expect(finisher.decrypted, ['$id/0']);
  expect(rig.audiobooks.requests, hasLength(1));
  expect(rig.engine.started, isEmpty);
  expect(await rig.snapshot(), before);
}

// ---------------------------------------- transfer network security (3.7)

const _securityKey = 'downloads.security';
const _hostileNameKey = 'downloads.hostile-name';

/// A transfer-network-security scenario: the real engine under the
/// production [SecureTransferPolicy] with a scripted resolver and a
/// recording connector (no real DNS, no connection leaves loopback), and
/// fake range servers that stand in for allowlisted hosts on the wire
/// ([LoopbackStandInPolicy], test only). The transfer runs under a manager
/// whose plugin allowlist is [rigFileHost].
final class _SecurityScenario {
  final resolver = ScriptedResolver();
  final connector = RecordingConnector(1);
  late final policy = SecureTransferPolicy(
    resolver: resolver,
    connector: connector,
  );
  final List<FakeRangeServer> servers = [];
  final Map<String, String> headers = {};
  late Uri url;
  LoopbackStandInPolicy? standIn;
  DownloadManagerRig? manager;
  TransferEvent? last;

  static const size = 1000;
  static const title = 'Security';

  /// The value the descriptor sends for header [name].
  static String secretFor(String name) => 'secret-$name';

  /// Runs the file under a manager over a fresh engine until the engine's
  /// last event has been handled.
  Future<void> run() async {
    final standIn = this.standIn = LoopbackStandInPolicy([
      for (final s in servers) s.base,
    ], policy);
    final engine = HttpRangeEngine(policy: standIn, clock: InstantClock());
    addTearDown(engine.close);
    final dir = await Directory.systemTemp.createTemp('golpo-security-');
    addTearDown(() => dir.delete(recursive: true));
    final manager = this.manager = DownloadManagerRig(
      transferEngine: engine,
      downloadsRoot: dir.path,
    );
    addTearDown(manager.close);
    final done = engine.events.firstWhere(
      (e) => e is TransferCompleted || e is TransferFailed,
    );
    await manager.enqueue(
      title,
      descriptor: DownloadDescriptor(
        files: [
          DownloadFile(
            url: url,
            sizeBytes: size,
            mimeType: 'audio/mpeg',
            headers: headers,
          ),
        ],
      ),
    );
    last = await done;
    await manager.settle();
  }
}

_SecurityScenario _security(ScenarioContext ctx) =>
    (ctx[_securityKey] ??= _SecurityScenario()) as _SecurityScenario;

Future<FakeRangeServer> _securityServer(_SecurityScenario s) async {
  final server = await FakeRangeServer.start();
  s.servers.add(server);
  return server;
}

/// Display reasons of `Needs attention: <reason>` to the entry's
/// `state_reason`. Only the reasons whose scenarios are implemented are
/// listed; the Downloads tab (task 3.19) owns the wording itself.
const _attentionReasons = {
  'Blocked an unsafe link': 'unsafe-link',
  'File failed verification': 'verify-failed',
  'Could not unlock this file': 'decrypt-failed',
  'The store changed this download': 'descriptor-changed',
  'Not available on this account': 'not-entitled',
};

// ------------------------------------------- descriptor refresh scenarios

const _refreshTitle = 'Dracula';
const _refreshBytes = 1000;
const _refreshDone = 400;
const _startsAtRefreshKey = 'downloads.starts-at-refresh';

/// The fresh descriptor of [_refreshTitle] the fake `getDownload` answers.
DownloadDescriptor _freshDescriptor(DownloadManagerRig rig, List<int> sizes) =>
    DownloadManagerRig.descriptor(
      slug: '$_refreshTitle-fresh',
      sizes: sizes,
      expiresAt: rig.clock.now().add(const Duration(hours: 1)),
    );

/// [_refreshTitle] transferring with [_refreshDone] bytes, its descriptor
/// valid for an hour; `getDownload` answers a fresh one of the same files.
Future<DownloadManagerRig> _refreshing(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  await _titleAtBytes(ctx, _refreshTitle, _refreshBytes, _refreshDone);
  rig.refreshSource.answer(_freshDescriptor(rig, [_refreshBytes]));
  return rig;
}

/// The engine refuses the running transfer of [_refreshTitle] (401, 403 or
/// 410 all reach the manager as `linkRejected`).
void _refuseLink(DownloadManagerRig rig) => rig.engine.fail(
  rig.transferOf(_refreshTitle, 0),
  TransferFailureKind.linkRejected,
);

// --------------------------------------------------- decryption scenarios

const _decryptKey = 'downloads.decrypt';

/// A manager over the real [VerifyingFileFinisher] and decryptor, a
/// [FakeDownloadKeyVault] standing in for secure storage and a temporary
/// downloads directory (task 3.9). The fake engine "downloads" a file by
/// the scenario writing its served bytes to the part file.
final class _DecryptScenario {
  _DecryptScenario(this.rig, this.paths, this.vault, this.decryptor);

  final DownloadManagerRig rig;
  final DownloadPaths paths;
  final FakeDownloadKeyVault vault;
  final _CountingDecryptor decryptor;

  /// The bytes each transfer id serves.
  final Map<String, List<int>> served = {};

  /// Everything produced for the downloads that could show a secret:
  /// captured prints, `toString`s, error codes and database rows.
  final List<String> texts = [];

  /// Enqueues [title]: one file serving [bytes]; with [scheme], encrypted
  /// with the fixture key (its material put in the vault).
  Future<String> add(
    String title,
    List<int> bytes, {
    ContentKeyScheme? scheme,
  }) async {
    final key = scheme == null
        ? null
        : ContentKey(
            scheme: scheme,
            key: recognisableKey,
            iv: scheme.isAuthenticated ? recognisableGcmIv : recognisableCtrIv,
          );
    final descriptor = DownloadDescriptor(
      files: [
        DownloadFile(
          url: Uri.https(rigFileHost, '/$title/0'),
          sizeBytes: bytes.length,
          sha256: sha256.convert(bytes).toString(),
          mimeType: 'audio/mpeg',
        ),
      ],
      contentKey: key,
    );
    texts
      ..add('$descriptor')
      ..add('${descriptor.files.single}')
      ..add('$key')
      ..add('${await rig.enqueue(title, descriptor: descriptor)}');
    final id = rig.idOf(title);
    if (key != null) {
      final material = FileKeyMaterial.fromContentKey(key)!;
      texts.add('$material');
      vault.put(id, 0, material);
    }
    served[rig.transferOf(title, 0)] = bytes;
    return id;
  }

  /// Writes the part file of transfer [transferId], if it serves bytes.
  Future<void> write(String transferId) async {
    final bytes = served[transferId];
    if (bytes == null) return;
    final slash = transferId.lastIndexOf('/');
    final part = File(
      paths.partFile(
        transferId.substring(0, slash),
        int.parse(transferId.substring(slash + 1)),
      ),
    );
    await part.parent.create(recursive: true);
    await part.writeAsBytes(bytes);
  }

  /// Every row of the downloads tables as text.
  Future<List<String>> rows() async => [
    for (final table in ['downloads', 'download_files'])
      for (final row in await rig.db.customSelect('SELECT * FROM $table').get())
        row.data.values.join('|'),
  ];
}

/// A [FileDecryptor] that counts its calls and runs the real one.
final class _CountingDecryptor implements FileDecryptor {
  int calls = 0;

  @override
  Future<DecryptOutcome> decrypt(DecryptJob job, {Future<void>? stop}) {
    calls++;
    return const IsolateFileDecryptor().decrypt(job, stop: stop);
  }
}

_DecryptScenario _decrypt(ScenarioContext ctx) =>
    ctx[_decryptKey] as _DecryptScenario? ??
    (throw StateError('No decryption scenario'));

/// Replaces the scenario's manager with a [_DecryptScenario]'s. The
/// replaced rig is still closed by its own tear-down.
Future<_DecryptScenario> _decryptRig(ScenarioContext ctx) async {
  final dir = await Directory.systemTemp.createTemp('golpo-decrypt-bdd');
  final paths = DownloadPaths(dir.path);
  final vault = FakeDownloadKeyVault();
  final decryptor = _CountingDecryptor();
  final rig = DownloadManagerRig(
    finisher: VerifyingFileFinisher(
      paths: paths,
      keys: vault,
      decryptor: decryptor,
    ),
    downloadsRoot: dir.path,
    keyVault: vault,
    fileRemover: const IoDownloadFileRemover(),
  );
  addTearDown(() async {
    await rig.close();
    await dir.delete(recursive: true);
  });
  final s = _DecryptScenario(rig, paths, vault, decryptor);
  ctx[downloadsRigKey] = rig;
  ctx[_decryptKey] = s;
  return s;
}

ContentKeyScheme _scheme(String wireName) =>
    ContentKeyScheme.fromWireName(wireName) ??
    (throw ArgumentError('not a content-key scheme: $wireName'));

// ------------------------------------------------ verification scenarios

const _verifyKey = 'downloads.verify';

/// A manager over the real [VerifyingFileFinisher] and a temporary
/// downloads directory; the fake engine "downloads" by the scenario writing
/// the part file and completing the transfer.
final class _VerifyScenario {
  _VerifyScenario(this.rig, this.paths, this.good);

  final DownloadManagerRig rig;
  final DownloadPaths paths;
  final List<int> good;

  /// Same length as [good], different bytes.
  List<int> get bad => [...good.take(good.length - 1), good.last ^ 0xff];

  Future<void> complete(int ordinal, List<int> bytes) async {
    final part = File(paths.partFile(rig.idOf(_title), ordinal));
    await part.parent.create(recursive: true);
    await part.writeAsBytes(bytes);
    rig.engine.complete(rig.transferOf(_title, ordinal));
    await rig.settle();
  }
}

_VerifyScenario _verify(ScenarioContext ctx) =>
    ctx[_verifyKey] as _VerifyScenario? ??
    (throw StateError('No verification scenario'));

Future<void> _verifyRig(ScenarioContext ctx, {required int files}) async {
  final dir = await Directory.systemTemp.createTemp('golpo-verify-bdd');
  final good = List<int>.generate(2000, (i) => i % 251);
  final paths = DownloadPaths(dir.path);
  final rig = DownloadManagerRig(
    finisher: VerifyingFileFinisher(paths: paths),
    downloadsRoot: dir.path,
  );
  addTearDown(() async {
    await rig.close();
    await dir.delete(recursive: true);
  });
  ctx[downloadsRigKey] = rig;
  ctx[_verifyKey] = _VerifyScenario(rig, paths, good);
  final hash = sha256.convert(good).toString();
  await rig.enqueue(
    _title,
    descriptor: DownloadManagerRig.descriptor(
      slug: _title,
      sizes: List.filled(files, good.length),
      hashes: List.filled(files, hash),
    ),
  );
}

/// "the next file starts" for a verification scenario: the engine was asked
/// for file 1 of the entry.
void expectDownloadNextFileStarted(ScenarioContext ctx) {
  final v = _verify(ctx);
  expect(v.rig.engine.started.map((r) => r.ordinal), contains(1));
}

/// The manager whose entry a scenario looks at.
DownloadManagerRig _entryManager(ScenarioContext ctx) {
  final security = ctx[_securityKey] as _SecurityScenario?;
  final range = ctx[_rangeKey] as _RangeScenario?;
  return security?.manager ?? range?.manager ?? _rig(ctx);
}

Future<void> _expectEntryShows(ScenarioContext ctx, String text) async {
  final manager = _entryManager(ctx);
  final entries = await manager.store.queue();
  expect(entries, isNotEmpty, reason: 'no entry');
  final entry = entries.last;
  final waiting = WaitingReason.values
      .where((r) => r.userMessage == text)
      .firstOrNull;
  if (waiting != null) {
    expect(entry.state, DownloadEntryState.waiting);
    expect(entry.stateReason, waiting.code);
    return;
  }
  final colon = text.indexOf(': ');
  final label = colon < 0 ? text : text.substring(0, colon);
  final detail = colon < 0 ? null : text.substring(colon + 2);
  if (label != 'Needs attention' || detail == null) {
    throw UnimplementedError('the entry shows "$text"');
  }
  final reason =
      _attentionReasons[detail] ??
      (throw UnimplementedError('the entry shows "$text"'));
  expect(entry.state, DownloadEntryState.needsAttention);
  expect(entry.stateReason, reason);
}

/// Completes every transfer running in the fake engine of the scenario's
/// manager, file by file, until none is left.
Future<void> _downloadAll(ScenarioContext ctx) async {
  final rig = _rig(ctx);
  await rig.settle();
  expect(rig.engine.running, isNotEmpty, reason: 'nothing is transferring');
  final decrypt = ctx[_decryptKey] as _DecryptScenario?;
  while (rig.engine.running.isNotEmpty) {
    await decrypt?.write(rig.engine.running.first);
    rig.engine.complete(rig.engine.running.first);
    await rig.settle();
  }
}

/// Registers the steps of `features/downloads` tagged `@domain`.
void registerDownloadsSteps(StepRegistry registry) {
  registry
    ..define(
      'Golpo\'s activity shows only the progress ring',
      (ctx, args) => _pending('Golpo\'s activity shows only the progress ring'),
    )
    ..define(
      'Retry calls the import entry point again',
      (ctx, args) => _pending('Retry calls the import entry point again'),
    )
    ..define('Wi-Fi drops', (ctx, args) async {
      final rig = _rig(ctx);
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.settle();
    })
    ..define('a Wi-Fi only download is transferring', (ctx, args) async {
      final rig = _rig(ctx);
      rig.connectivity.kind = NetworkKind.wifi;
      await rig.networkSettings.setWifiOnly(true);
      await rig.enqueue(
        'Dracula',
        descriptor: DownloadManagerRig.descriptor(sizeBytes: 1000),
      );
      rig.engine.progress(rig.transferOf('Dracula', 0), 400);
      await rig.settle();
      expect(rig.transferringTitles, ['Dracula']);
    })
    ..define(
      'a book was handed off from the plugin {string}',
      (ctx, args) => _pending('a book was handed off from the plugin {string}'),
    )
    ..define('a confirmation names {string}', (ctx, args) async {
      await pumpEventQueue();
      expect(_rig(ctx).cancelPrompts, [args[0]]);
    })
    ..define('a descriptor suggests the file name {string}', (ctx, args) async {
      // The name arrives everywhere a plugin or server could put it: the
      // title, the item id, the URL path and a Content-Disposition header.
      final name = args[0]! as String;
      ctx[_hostileNameKey] = name;
      await _rig(ctx).enqueue(
        name,
        itemId: name,
        descriptor: DownloadDescriptor(
          files: [
            DownloadFile(
              url: Uri.https(
                rigFileHost,
                '/files/${Uri.encodeComponent(name)}',
              ),
              sizeBytes: 1000,
              mimeType: 'audio/mpeg',
              headers: {'Content-Disposition': 'attachment; filename="$name"'},
            ),
          ],
        ),
      );
    })
    ..define('a descriptor with a content key', (ctx, args) async {
      final s = await _decryptRig(ctx);
      await s.add(
        'Keyed',
        await encryptCtr(fixturePlaintext, recognisableKey, recognisableCtrIv),
        scheme: ContentKeyScheme.aes256Ctr,
      );
    })
    ..define('a descriptor with a file of {int} bytes is enqueued', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      await rig.enqueue(
        'Descriptor ${rig.outcomes.length + 1}',
        descriptor: DownloadManagerRig.descriptor(sizes: [args[0]! as int]),
      );
    })
    ..define('a descriptor with a total of {int} bytes is enqueued', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      // Files of at most the per-file limit, so only the total breaks one.
      final sizes = <int>[];
      for (var left = args[0]! as int; left > 0;) {
        final size = left < DownloadLimits.maxFileBytes
            ? left
            : DownloadLimits.maxFileBytes;
        sizes.add(size);
        left -= size;
      }
      await rig.enqueue(
        'Descriptor ${rig.outcomes.length + 1}',
        descriptor: DownloadManagerRig.descriptor(sizes: sizes),
      );
    })
    ..define('a descriptor with {int} files is enqueued', (ctx, args) async {
      final rig = _rig(ctx);
      final seen = <DownloadRecord>[];
      rig.engine.beforeStart = (r) async {
        if (seen.isEmpty) seen.add((await rig.store.find(r.entryId))!);
      };
      ctx[_firstStartKey] = seen;
      await rig.enqueue(
        'Descriptor ${rig.outcomes.length + 1}',
        descriptor: DownloadManagerRig.descriptor(
          files: args[0]! as int,
          sizeBytes: 1,
        ),
      );
    })
    ..define(
      'a descriptor with {string}, a valid key and IV and the fixture ciphertext',
      (ctx, args) async {
        final scheme = _scheme(args[0] as String);
        final s = await _decryptRig(ctx);
        await s.add(
          'Encrypted',
          scheme.isAuthenticated
              ? encryptGcm(fixturePlaintext, recognisableKey, recognisableGcmIv)
              : await encryptCtr(
                  fixturePlaintext,
                  recognisableKey,
                  recognisableCtrIv,
                ),
          scheme: scheme,
        );
      },
    )
    ..define('a descriptor without a content key', (ctx, args) async {
      final s = await _decryptRig(ctx);
      await s.add('Plain', fixturePlaintext);
    })
    ..define(
      'a descriptor without chapters',
      (ctx, args) => _pending('a descriptor without chapters'),
    )
    ..define(
      'a download at {int} percent and no other live activity',
      (ctx, args) =>
          _pending('a download at {int} percent and no other live activity'),
    )
    ..define(
      'a download book source with file {int} of {int} complete',
      (ctx, args) =>
          _pending('a download book source with file {int} of {int} complete'),
    )
    ..define('a download is enqueued', (ctx, args) async {
      final rig = _rig(ctx);
      // The shared offline step only records the fact.
      if (ctx.state[deviceOfflineKey] == true) {
        rig.connectivity.kind = NetworkKind.offline;
      }
      await rig.enqueue('Dracula');
    })
    ..define(
      'a download is running on the device',
      (ctx, args) => _pending('a download is running on the device'),
    )
    ..define(
      'a download is shown in the activity',
      (ctx, args) => _pending('a download is shown in the activity'),
    )
    ..define('a download manager with a fake transfer engine', (ctx, args) {
      final rig = DownloadManagerRig();
      ctx[downloadsRigKey] = rig;
      addTearDown(rig.close);
    })
    ..define('a download of that plugin is enqueued on cellular', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.enqueue(
        'Dracula',
        pluginId: ctx.state[_netPluginKey]! as String,
      );
    })
    ..define('a download runs', (ctx, args) => _pending('a download runs'))
    ..define('a failed entry whose first {int} files are verified', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final verified = args[0]! as int;
      await rig.enqueue('Dracula', files: verified + 2);
      for (var i = 0; i < verified; i++) {
        await rig.completeFile('Dracula', i);
      }
      rig.engine.fail(
        rig.transferOf('Dracula', verified),
        TransferFailureKind.network,
      );
      await rig.settle();
      expect(await rig.titlesIn(DownloadEntryState.needsAttention), [
        'Dracula',
      ]);
      ctx[_controlsKey] = _Controls('Dracula');
    })
    ..define(
      'a fake import service',
      (ctx, args) => _pending('a fake import service'),
    )
    ..define(
      'a fake import service that rejects the import',
      (ctx, args) => _pending('a fake import service that rejects the import'),
    )
    ..define('a file URL redirects to a domain the plugin did not declare', (
      ctx,
      args,
    ) async {
      final s = _security(ctx);
      final server = await _securityServer(s);
      s.url = server.file('book.bin', {
        'size': _SecurityScenario.size,
        'redirect': 'https://undeclared.example.com/book.bin',
      });
    })
    ..define('a file is transferring', (ctx, args) async {
      final rig = await _withProbe(ctx);
      await rig.enqueue(
        'Dracula',
        descriptor: DownloadManagerRig.descriptor(sizeBytes: 1000),
      );
      rig.engine.progress(rig.transferOf('Dracula', 0), 400);
      await rig.settle();
      expect(rig.transferringTitles, ['Dracula']);
    })
    ..define('a file whose hash differs twice in a row', (ctx, args) async {
      await _verifyRig(ctx, files: 1);
    })
    ..define('a file with the expected size and hash', (ctx, args) async {
      // Two files, so that "the next file starts" has a next file.
      await _verifyRig(ctx, files: 2);
    })
    ..define('a half-finished book with part files, temporary files and keys', (
      ctx,
      args,
    ) async {
      final rig = await _storageRig(ctx, files: true);
      await rig.enqueue(
        'Dracula',
        descriptor: DownloadManagerRig.descriptor(files: 2, encrypted: true),
      );
      final id = rig.idOf('Dracula');
      _world(ctx).entryId = id;
      _world(ctx).vault.put(
        id,
        0,
        FileKeyMaterial(
          scheme: ContentKeyScheme.aes256Ctr,
          key: List.filled(32, 7),
          iv: List.filled(16, 1),
        ),
      );
      _world(ctx).memory!
        ..addFile('/downloads/$id/staged/0', [1])
        ..addFile('/downloads/$id/1.part', [1])
        ..addFile('/downloads/$id/1.decrypting.tmp', [1]);
    })
    ..define('a part file cannot be deleted', (ctx, args) async {
      final rig = await _storageRig(ctx, files: true);
      await rig.enqueue('Dracula');
      final id = rig.idOf('Dracula');
      final world = _world(ctx)..entryId = id;
      world.memory!.addFile('/downloads/$id/0.part', [1]);
      world.fs!.failing.add('/downloads/$id');
    })
    ..define('a part file has no entry', (ctx, args) async {
      await _storageRig(ctx, files: true);
      _world(ctx).memory!.addFile('/downloads/gone-entry/0.part', [1]);
    })
    ..define(
      'a part file of {int} MB exists',
      (ctx, args) => _seedPart(ctx, args[0]! as int),
    )
    ..define('a part file of {int} MB exists with the validator {string}', (
      ctx,
      args,
    ) async {
      final s = await _seedPart(ctx, args[0]! as int);
      s.validators[args[1]! as String] = s.etag;
    })
    ..define(
      'a position is saved while downloading',
      (ctx, args) => _pending('a position is saved while downloading'),
    )
    ..define(
      'a progress ring with {string} on the trailing side',
      (ctx, args) =>
          _pending('a progress ring with {string} on the trailing side'),
    )
    ..define('a redirect crosses to another allowlisted host', (
      ctx,
      args,
    ) async {
      // Two fake range servers on different ports: two origins, both
      // standing in for allowlisted hosts.
      final s = _security(ctx);
      final first = await _securityServer(s);
      final second = await _securityServer(s);
      s.url = first.file('book.bin', {
        'size': _SecurityScenario.size,
        'redirect':
            '${second.file('book.bin', {'size': _SecurityScenario.size})}',
      });
    })
    ..define('a request returns {int} before expiresAt', (ctx, args) async {
      // 401, 403 and 410 all reach the manager as a refused link (the
      // range engine's mapping is covered by range_engine_test).
      expect(args[0], anyOf(401, 403, 410));
      final rig = await _refreshing(ctx);
      // The fresh link is refused too, so the refresh "also fails".
      rig.engine.beforeStart = (request) {
        if (request.url.path.contains('-fresh')) {
          rig.engine.fail(request.id, TransferFailureKind.linkRejected);
        }
      };
      _refuseLink(rig);
    })
    ..define(
      'a screen reader user focuses the island',
      (ctx, args) => _pending('a screen reader user focuses the island'),
    )
    ..define(
      'a search for the same title shows {string}',
      (ctx, args) => _pending('a search for the same title shows {string}'),
    )
    ..define('a title with {int} files is enqueued and started', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final before = <String, List<DownloadFileState>>{};
      rig.engine.beforeStart = (r) async {
        final files = await rig.store.files(r.entryId);
        before[r.id] = [for (final f in files.take(r.ordinal)) f.state];
      };
      ctx[_beforeStartKey] = before;
      await rig.enqueue('Book', files: args[0]! as int);
      expect(await rig.titlesIn(DownloadEntryState.active), ['Book']);
    })
    ..define('a write fails because the disk is full', (ctx, args) async {
      final rig = _rig(ctx);
      rig.engine.fail(
        rig.transferOf('Dracula', 0),
        TransferFailureKind.storageFull,
      );
      await rig.settle();
    })
    ..define('a {int} GB book is enqueued', (ctx, args) async {
      await _rig(ctx).enqueue(
        'Dracula',
        descriptor: DownloadManagerRig.descriptor(
          sizeBytes: (args[0]! as int) * _gigabyte,
        ),
      );
    })
    ..define(
      'active entries resume when allowed',
      (ctx, args) => _expectResumeWhenAllowed(ctx),
    )
    ..define(
      'addCompletedDownload is called once with the files in order, chapter titles and the source recorded',
      (ctx, args) => _pending(
        'addCompletedDownload is called once with the files in order, chapter titles and the source recorded',
      ),
    )
    ..define('an active title finishes', (ctx, args) async {
      final rig = _rig(ctx);
      final active = await rig.titlesIn(DownloadEntryState.active);
      ctx[_expectedNextKey] = (await rig.titlesIn(DownloadEntryState.queued))
          .first;
      ctx[_leftKey] = active.first;
      await rig.finishTitle(active.first);
      expect(
        await rig.titlesIn(DownloadEntryState.finished),
        contains(active.first),
      );
    })
    ..define('an active title is paused', (ctx, args) async {
      final rig = _rig(ctx);
      final active = await rig.titlesIn(DownloadEntryState.active);
      ctx[_expectedNextKey] = (await rig.titlesIn(DownloadEntryState.queued))
          .first;
      ctx[_leftKey] = active.first;
      expect(await rig.pause(active.first), isTrue);
      expect(await rig.titlesIn(DownloadEntryState.paused), [active.first]);
    })
    ..define('an allowlisted host name resolves to a private address', (
      ctx,
      args,
    ) {
      final s = _security(ctx)..url = Uri.https(rigFileHost, '/book.mp3');
      s.resolver.answer(rigFileHost, [
        [InternetAddress('10.0.0.7')],
      ]);
    })
    ..define(
      'an audiobook is enqueued',
      (ctx, args) => _pending('an audiobook is enqueued'),
    )
    ..define('an entry paused for storage', (ctx, args) async {
      final rig = await _withProbe(ctx);
      await rig.enqueue(
        'Dracula',
        descriptor: DownloadManagerRig.descriptor(sizeBytes: 1000),
      );
      rig.engine.progress(rig.transferOf('Dracula', 0), 400);
      rig.freeSpace!.free = 500; // the disk is nearly full when the write fails
      rig.engine.fail(
        rig.transferOf('Dracula', 0),
        TransferFailureKind.storageFull,
      );
      await rig.settle();
      final entry = await rig.entryOf('Dracula');
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, WaitingReason.storage.code);
    })
    ..define('an entry shows {string}', (ctx, args) async {
      final rig = _rig(ctx);
      final text = args[0]! as String;
      if (text != 'Waiting for Wi-Fi') {
        _pending('an entry shows {string}');
      }
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.networkSettings.setWifiOnly(true);
      await rig.enqueue('Dracula');
      await _expectEntryShows(ctx, text);
    })
    ..define(
      'an iPhone without a Dynamic Island',
      (ctx, args) => _pending('an iPhone without a Dynamic Island'),
    )
    ..define('an {string} file that fails tag verification', (ctx, args) async {
      final scheme = _scheme(args[0] as String);
      expect(scheme.isAuthenticated, isTrue);
      final s = await _decryptRig(ctx);
      final good = encryptGcm(
        fixturePlaintext,
        recognisableKey,
        recognisableGcmIv,
      );
      // The served bytes are the declared ones (they verify); a flipped bit
      // in the ciphertext makes the tag fail.
      await s.add('Tampered', flipBit(good, 42), scheme: scheme);
    })
    ..define(
      'another app also has a live activity',
      (ctx, args) => _pending('another app also has a live activity'),
    )
    ..define('any entry, notification or log is produced for the download', (
      ctx,
      args,
    ) async {
      final s = _decrypt(ctx);
      final prints = <String>[];
      await runZoned(
        () async {
          // The keyed download completes; a second one fails its tag,
          // so the failure path is in the scan as well.
          await _downloadAll(ctx);
          final bad = flipBit(
            encryptGcm(fixturePlaintext, recognisableKey, recognisableGcmIv),
            9,
          );
          await s.add(
            'Keyed tampered',
            bad,
            scheme: ContentKeyScheme.aes256Gcm,
          );
          await _downloadAll(ctx);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => prints.add(line),
        ),
      );
      final rig = s.rig;
      s.texts
        ..addAll(prints)
        ..addAll(await s.rows())
        ..addAll([
          for (final e in await rig.store.queue())
            '${e.title} ${e.state} ${e.stateReason} ${e.attentionFix}',
          for (final r in rig.audiobooks.requests)
            for (final f in r.files) '${f.path} ${f.mimeType}',
          '${rig.finisher}',
          '${s.vault}',
        ]);
      expect(
        (await rig.store.queue()).map((e) => e.stateReason),
        contains('decrypt-failed'),
      );
    })
    ..define('both are active', (ctx, args) => _pending('both are active'))
    ..define('cleanup runs', (ctx, args) async {
      final rig = _rig(ctx);
      await rig.manager.pause(_world(ctx).entryId!);
      await rig.manager.sweepOrphans();
      await rig.manager.cancel(_world(ctx).entryId!);
      await rig.settle();
    })
    ..define('data is deleted only after the user confirms', (ctx, args) async {
      final rig = _rig(ctx);
      final c = _controls(ctx);
      final id = rig.idOf(c.title);
      expect(await rig.store.find(id), isNotNull, reason: 'before confirming');
      expect(rig.engine.cancelled, isEmpty);
      expect(rig.remover.directories, isEmpty);
      rig.cancelAnswer!.complete(true);
      expect(await c.cancelling, isA<ControlDone>());
      await rig.settle();
      expect(await rig.store.find(id), isNull);
      expect(rig.engine.cancelled, [rig.transferOf(c.title, 0)]);
      expect(rig.remover.directories, ['/downloads/$id']);
    })
    ..define('each descriptor is rejected as {string}', (ctx, args) {
      final outcomes = _rig(ctx).outcomes;
      expect(outcomes, isNotEmpty);
      for (final o in outcomes) {
        expect(o, isA<EnqueueRejected>());
        expect((o as EnqueueRejected).code, args[0]);
      }
    })
    ..define('every request fails with a transient network error', (ctx, args) {
      // Headers, then the connection is cut before the first body byte.
      _range(ctx).params['dropAfter'] = 0;
    })
    ..define('file {int} starts only after file {int} is complete', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final later = (args[0]! as int) - 1;
      final earlier = (args[1]! as int) - 1;
      final before =
          ctx[_beforeStartKey]! as Map<String, List<DownloadFileState>>;
      expect(rig.engine.started.map((r) => r.ordinal), [0]);
      for (var i = 0; i < earlier; i++) {
        await rig.completeFile('Book', i);
      }
      expect(
        rig.engine.started.map((r) => r.ordinal),
        isNot(contains(later)),
        reason: 'file ${later + 1} started before file ${earlier + 1} was done',
      );
      await rig.finishTitle('Book');
      final order = [for (final r in rig.engine.started) r.ordinal];
      expect(order, List.generate(order.length, (i) => i));
      expect(
        before[rig.transferOf('Book', later)],
        everyElement(DownloadFileState.complete),
      );
      for (final states in before.values) {
        expect(states, everyElement(DownloadFileState.complete));
      }
      expect(await rig.titlesIn(DownloadEntryState.finished), ['Book']);
    })
    ..define('getDownload is called first', (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.refreshSource.calls, hasLength(1));
      expect(
        ctx.state[_startsAtRefreshKey],
        _controls(ctx).startedBefore,
        reason: 'no transfer started before getDownload',
      );
    })
    ..define('getDownload rejects with {string}', (ctx, args) async {
      final rig = await _refreshing(ctx);
      rig.refreshSource.failWith(switch (args[0]) {
        'auth-required' => DescriptorFetchError.authRequired,
        'not-entitled' => DescriptorFetchError.notEntitled,
        final other => throw UnimplementedError('getDownload error $other'),
      });
    })
    ..define(
      'hand-off is re-run once',
      (ctx, args) => _pending('hand-off is re-run once'),
    )
    ..define(
      'iOS and a download started in the app',
      (ctx, args) => _pending('iOS and a download started in the app'),
    )
    ..define(
      'iOS {int} or later',
      (ctx, args) => _pending('iOS {int} or later'),
    )
    ..define(
      'iOS {string} to {string}',
      (ctx, args) => _pending('iOS {string} to {string}'),
    )
    ..define(
      'it announces the title, percent complete and the available actions',
      (ctx, args) => _pending(
        'it announces the title, percent complete and the available actions',
      ),
    )
    ..define('it continues from the saved offset, not from zero', (ctx, args) {
      final rig = _rig(ctx);
      final saved = _controls(ctx).startedBefore;
      expect(rig.engine.started.length, greaterThan(saved));
      final request = rig.engine.started.last;
      expect(request.entryId, rig.idOf(_controls(ctx).title));
      expect(request.offset, 40 * _bytesPerMb);
      expect(rig.engine.running, contains(request.id));
    })
    ..define('it is marked verified', (ctx, args) async {
      final v = _verify(ctx);
      final files = await v.rig.store.files(v.rig.idOf(_title));
      expect(files.first.state, DownloadFileState.complete);
      expect(files.first.errorCode, isNull);
      expect(
        File(v.paths.stagedFile(v.rig.idOf(_title), 0)).existsSync(),
        isTrue,
      );
    })
    ..define('it is not started', (ctx, args) async {
      final rig = _rig(ctx);
      expect(rig.engine.started, isEmpty);
      expect((await rig.entryOf('Dracula')).state, DownloadEntryState.waiting);
    })
    ..define('it shows {string} with the action {string}', (ctx, args) async {
      final rig = _rig(ctx);
      final entry = await rig.entryOf('Dracula');
      expect(entry.stateReason, WaitingReason.storage.code);
      final shortfall = await rig.manager.storageShortfall(entry.id);
      expect(shortfall?.message, args[0]);
      expect(StorageShortfall.action, args[1]);
    })
    ..define('its part files, temporary files and keys are deleted', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      expect(world.memory!.filesUnder('/downloads'), isEmpty);
      expect(world.memory!.directoriesUnder('/downloads'), isEmpty);
      expect(world.vault.holdsKeysOf(world.entryId!), isFalse);
    })
    ..define(
      'its slot is given to the next waiting title',
      (ctx, args) => _expectNextStarted(ctx),
    )
    ..define(
      'its source shows the plugin name {string}',
      (ctx, args) => _pending('its source shows the plugin name {string}'),
    )
    ..define('no connection is made to the private address', (ctx, args) {
      final s = _security(ctx);
      expect(s.resolver.lookups, [rigFileHost]);
      expect(s.connector.connected, isEmpty);
      final last = s.last;
      expect(last, isA<TransferFailed>());
      expect((last! as TransferFailed).kind, TransferFailureKind.unsafeLink);
    })
    ..define('no decryption step runs', (ctx, args) async {
      final s = _decrypt(ctx);
      expect(s.decryptor.calls, 0);
      expect(s.vault.reads, isEmpty);
      final id = s.rig.idOf('Plain');
      expect(File(s.paths.decryptTempFile(id, 0)).existsSync(), isFalse);
    })
    ..define('no file under the library storage root is removed', (ctx, args) {
      final world = _world(ctx);
      expect(world.memory!.filesUnder('/library'), _libraryFiles);
      expect(
        world.fs!.deleted.where(
          (p) => world.fs!.realPath(p).startsWith('/library'),
        ),
        isEmpty,
      );
      expect(world.memory!.filesUnder('/downloads'), isEmpty);
    })
    ..define('no plugin call is made', (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.engine.started, isEmpty);
      expect(rig.descriptorLookups, 0);
    })
    ..define('no second entry is created', (ctx, args) async {
      final rig = _rig(ctx);
      final title = rig.entryIds.keys.lastWhere((t) => !t.startsWith('Filler'));
      final rows = await rig.store.queue();
      expect(rows.where((e) => e.title == title), hasLength(1));
      expect(rig.outcomes.last, isA<EnqueueMerged>());
      expect((rig.outcomes.last as EnqueueMerged).existing.id, rig.idOf(title));
    })
    ..define('no transfer starts', (ctx, args) {
      expect(_rig(ctx).engine.started, isEmpty);
    })
    ..define('none contains key or IV bytes', (ctx, args) {
      final s = _decrypt(ctx);
      expect(s.texts, isNotEmpty);
      final all = s.texts.join('\n');
      for (final secret in [
        recognisableKey,
        recognisableCtrIv,
        recognisableGcmIv,
      ]) {
        for (final form in secretForms(secret)) {
          expect(all.contains(form), isFalse, reason: 'a key or IV form');
        }
      }
    })
    ..define(
      'nothing is cancelled before the user confirms',
      (ctx, args) => _pending('nothing is cancelled before the user confirms'),
    )
    ..define('only file {int} onward is transferred', (ctx, args) async {
      final rig = _rig(ctx);
      final c = _controls(ctx);
      final first = (args[0]! as int) - 1;
      final after = rig.engine.started.skip(c.startedBefore);
      expect(after.map((r) => r.ordinal), [first]);
      // The rest then runs on without going back to a verified file.
      await rig.finishTitle(c.title);
      final all = rig.engine.started.map((r) => r.ordinal).toList();
      expect(all, [0, 1, 2, first, first, first + 1]);
    })
    ..define(
      'only the lock screen presentation is used',
      (ctx, args) => _pending('only the lock screen presentation is used'),
    )
    ..define('paused entries stay paused', (ctx, args) async {
      final rig = _rig(ctx);
      expect(await rig.titlesIn(DownloadEntryState.paused), ['Paused']);
      expect(
        rig.engine.started.map((r) => r.entryId),
        isNot(contains(rig.idOf('Paused'))),
      );
    })
    ..define(
      'playback continues at the same position from the library copy',
      (ctx, args) => _pending(
        'playback continues at the same position from the library copy',
      ),
    )
    ..define(
      'playback of completed files continues until they end',
      (ctx, args) =>
          _pending('playback of completed files continues until they end'),
    )
    ..define(
      'playback reaches the end of the last complete file',
      (ctx, args) =>
          _pending('playback reaches the end of the last complete file'),
    )
    ..define(
      'playback then stops with {string}',
      (ctx, args) => _pending('playback then stops with {string}'),
    )
    ..define(
      'tapping Pause pauses the download without opening the app',
      (ctx, args) =>
          _pending('tapping Pause pauses the download without opening the app'),
    )
    ..define(
      'tapping it opens the Downloads tab',
      (ctx, args) => _pending('tapping it opens the Downloads tab'),
    )
    ..define('that entry proceeds on cellular once', (ctx, args) async {
      final rig = _rig(ctx);
      expect(rig.connectivity.kind, NetworkKind.cellular);
      expect(rig.transferringTitles, ['Dracula']);
      // "Once": the override ends with the entry.
      await rig.finishTitle('Dracula');
      final entry = (await rig.store.queue()).last;
      expect(entry.state, DownloadEntryState.finished);
      expect(entry.cellularOnce, isFalse);
    })
    ..define(
      'the Dynamic Island shows compact progress',
      (ctx, args) => _pending('the Dynamic Island shows compact progress'),
    )
    ..define(
      'the app opens its cancel confirmation',
      (ctx, args) => _pending('the app opens its cancel confirmation'),
    )
    ..define(
      'the app restarts between the last file finishing and hand-off confirmation',
      (ctx, args) => _pending(
        'the app restarts between the last file finishing and hand-off confirmation',
      ),
    )
    ..define('the app starts', (ctx, args) => relaunchDownloads(ctx))
    ..define(
      'the audiobook is played from its first file',
      (ctx, args) => _pending('the audiobook is played from its first file'),
    )
    ..define(
      'the book appears in the library',
      (ctx, args) => _pending('the book appears in the library'),
    )
    ..define(
      'the book is handed off with files only',
      (ctx, args) => _pending('the book is handed off with files only'),
    )
    ..define('the connection drops after {int} MB', (ctx, args) {
      _range(ctx).params
        ..['dropAfter'] = (args[0]! as int) * mib
        ..['times'] = 1;
    })
    ..define('the database says a file is partial but its part file is gone', (
      ctx,
      args,
    ) async {
      final rig = await _diedMidFile(ctx, sizeBytes: 10 * _bytesPerMb);
      final id = rig.idOf(_restartTitle);
      await rig.store.update(
        id,
        files: const [DownloadFilePatch(0, bytesDone: 4 * _bytesPerMb)],
      );
      expect(_world(ctx).memory!.lengthOf(_partOf(id)), isNull);
    })
    ..define('the descriptor carries the header {string}', (ctx, args) {
      final name = args[0]! as String;
      _security(ctx).headers[name] = _SecurityScenario.secretFor(name);
    })
    ..define('the descriptor expired', (ctx, args) {
      final rig = _rig(ctx);
      rig.clock.advance(const Duration(hours: 2));
      rig.refreshSource
        ..answer(_freshDescriptor(rig, [100 * _bytesPerMb]))
        ..onCall = (_) =>
            ctx.state[_startsAtRefreshKey] = rig.engine.started.length;
    })
    ..define('the descriptor is refreshed', (ctx, args) async {
      final rig = _rig(ctx);
      _refuseLink(rig);
      await rig.settle();
    })
    ..define('the device has {int} GB free', (ctx, args) async {
      await _storageRig(ctx, freeBytes: (args[0]! as int) * _gigabyte);
    })
    ..define(
      'the device is locked',
      (ctx, args) => _pending('the device is locked'),
    )
    ..define('the device is on cellular with Wi-Fi only on', (ctx, args) async {
      final rig = _rig(ctx);
      rig.connectivity.kind = NetworkKind.cellular;
      await rig.networkSettings.setWifiOnly(true);
    })
    ..define('the device joins Wi-Fi', (ctx, args) async {
      final rig = _rig(ctx);
      rig.connectivity.kind = NetworkKind.wifi;
      await rig.settle();
    })
    ..define(
      'the device reboots with paused and active entries',
      (ctx, args) => _rebootWithPausedAndActive(ctx),
    )
    ..define(
      'the download completes during playback',
      (ctx, args) => _pending('the download completes during playback'),
    )
    ..define('the download completes or is cancelled', (ctx, args) async {
      // Both: the keyed download completes, and a second keyed one is
      // cancelled before its transfer ends.
      final s = _decrypt(ctx);
      await _downloadAll(ctx);
      final rig = s.rig;
      expect(
        (await rig.store.find(rig.idOf('Keyed')))!.entry.state,
        DownloadEntryState.finished,
      );
      final id = await s.add(
        'Keyed cancelled',
        await encryptCtr(fixturePlaintext, recognisableKey, recognisableCtrIv),
        scheme: ContentKeyScheme.aes256Ctr,
      );
      expect(s.vault.holdsKeysOf(id), isTrue);
      expect(await rig.manager.cancel(id), isA<ControlDone>());
      await rig.settle();
    })
    ..define(
      'the download finishes while the activity is shown',
      (ctx, args) =>
          _pending('the download finishes while the activity is shown'),
    )
    ..define(
      'the download is handed off to the library',
      (ctx, args) => _pending('the download is handed off to the library'),
    )
    ..define('the download of {string} is at {int} percent', (ctx, args) async {
      final percent = args[1]! as int;
      await _titleAtBytes(ctx, args[0]! as String, 1000, percent * 10);
    })
    ..define(
      'the download of {string} is paused at a saved offset of {int} MB',
      (ctx, args) async {
        final title = args[0]! as String;
        final saved = (args[1]! as int) * _bytesPerMb;
        await _titleAtBytes(ctx, title, 100 * _bytesPerMb, saved);
        final rig = _rig(ctx);
        expect(await rig.pause(title), isTrue);
        _controls(ctx).startedBefore = rig.engine.started.length;
      },
    )
    ..define('the download proceeds on cellular', (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.connectivity.kind, NetworkKind.cellular);
      expect(rig.transferringTitles, ['Dracula']);
    })
    ..define(
      'the entry and its {int} file rows are stored before the first byte is requested',
      (ctx, args) {
        final rig = _rig(ctx);
        final seen = ctx[_firstStartKey]! as List<DownloadRecord>;
        expect(rig.engine.started, isNotEmpty, reason: 'no transfer started');
        expect(seen, hasLength(1), reason: 'the entry was not stored at start');
        expect(seen.single.files, hasLength(args[0]! as int));
        expect(seen.single.entry.state, DownloadEntryState.active);
        expect(seen.single.files.first.state, DownloadFileState.transferring);
        expect(rig.engine.started.single.ordinal, 0);
      },
    )
    ..define('the entry does not fail', (ctx, args) async {
      final rig = _rig(ctx);
      final record = (await rig.store.find(rig.idOf(_restartTitle)))!;
      expect(record.entry.state, DownloadEntryState.active);
      expect(record.entry.stateReason, isNull);
      final file = record.files.single;
      expect(file.state, DownloadFileState.transferring);
      expect(file.errorCode, isNull);
      expect(file.attempts, 1, reason: 'a restart is not an attempt');
    })
    ..define('the entry does not retry on its own', (ctx, args) async {
      final rig = _rig(ctx);
      final calls = rig.refreshSource.calls.length;
      final starts = rig.engine.started.length;
      rig.clock.advance(const Duration(hours: 1));
      await rig.settle();
      expect(rig.refreshSource.calls, hasLength(calls));
      expect(rig.engine.started, hasLength(starts));
      expect(
        (await rig.entryOf(_refreshTitle)).state,
        DownloadEntryState.needsAttention,
      );
    })
    ..define('the entry is removed', (ctx, args) async {
      final rig = _rig(ctx);
      expect(
        await rig.manager.cancel(_world(ctx).entryId!),
        isA<ControlDone>(),
      );
      await rig.settle();
    })
    ..define('the entry is retried', (ctx, args) async {
      final rig = _rig(ctx);
      final c = _controls(ctx);
      c.startedBefore = rig.engine.started.length;
      expect(await rig.manager.retry(rig.idOf(c.title)), isA<ControlDone>());
      await rig.settle();
    })
    ..define('the entry is still removed', (ctx, args) async {
      expect(await _rig(ctx).store.find(_world(ctx).entryId!), isNull);
    })
    ..define(
      'the entry moves to Finished',
      (ctx, args) => _pending('the entry moves to Finished'),
    )
    ..define('the entry moves to {string} with the action {string}', (
      ctx,
      args,
    ) async {
      final entry = await _rig(ctx).entryOf(_refreshTitle);
      expect(args[0], 'Needs attention');
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(entry.attentionFix, switch (args[1]) {
        'Sign in' => DownloadManager.signInFix,
        'Retry' => DownloadManager.retryFix,
        final other => throw UnimplementedError('action $other'),
      });
    })
    ..define('the entry pauses with the storage message', (ctx, args) async {
      final rig = _rig(ctx);
      final entry = await rig.entryOf('Dracula');
      expect(entry.state, DownloadEntryState.waiting);
      expect(entry.stateReason, WaitingReason.storage.code);
      final shortfall = await rig.manager.storageShortfall(entry.id);
      expect(shortfall?.message, startsWith('Needs '));
    })
    ..define('the entry resumes automatically', (ctx, args) async {
      final rig = _rig(ctx);
      expect((await rig.entryOf('Dracula')).state, DownloadEntryState.active);
      expect(rig.engine.running, contains(rig.transferOf('Dracula', 0)));
      expect(rig.engine.started.last.offset, 400);
    })
    ..define(
      'the entry shows {string}',
      (ctx, args) => _expectEntryShows(ctx, args[0]! as String),
    )
    ..define(
      'the entry shows {string} at {int} percent with the action {string}',
      (ctx, args) async {
        final rig = _rig(ctx);
        final record = (await rig.store.find(rig.idOf(_controls(ctx).title)))!;
        // The Downloads tab labels (a later task) map one-to-one onto these.
        final (state, event) = switch (args[0]) {
          'Paused' => (DownloadEntryState.paused, EntryEvent.resume),
          _ => throw UnimplementedError('label ${args[0]}'),
        };
        expect(record.entry.state, state);
        final done = record.files.fold<int>(0, (n, f) => n + f.bytesDone);
        final total = record.files.fold<int>(0, (n, f) => n + f.sizeBytes);
        expect(done * 100 ~/ total, args[1]);
        final action = switch (args[2]) {
          'Resume' => EntryEvent.resume,
          _ => throw UnimplementedError('action ${args[2]}'),
        };
        expect(action, event);
        expect(entryTransition(record.entry.state, action), isA<EntryMoved>());
      },
    )
    ..define('the entry shows {string} if the refresh also fails', (
      ctx,
      args,
    ) async {
      expect(args[0], 'Needs attention');
      final entry = await _rig(ctx).entryOf(_refreshTitle);
      expect(entry.state, DownloadEntryState.needsAttention);
      expect(entry.stateReason, 'link-rejected');
      expect(entry.attentionFix, DownloadManager.retryFix);
    })
    ..define('the entry shows {string} with the action {string}', (
      ctx,
      args,
    ) async {
      await _expectEntryShows(ctx, args[0]! as String);
      final entry = (await _entryManager(ctx).store.queue()).last;
      final fix = switch (args[1]) {
        'Retry' => DownloadManager.retryFix,
        _ => throw UnimplementedError('action ${args[1]}'),
      };
      expect(entry.attentionFix, fix);
    })
    ..define('the entry then shows {string}', (ctx, args) async {
      final s = _range(ctx);
      final manager = s.manager ?? (throw StateError('No manager ran'));
      expect(args[0], 'Needs attention');
      final record = (await manager.store.find(manager.idOf(_title)))!;
      expect(record.entry.state, DownloadEntryState.needsAttention);
      expect(record.entry.attentionFix, DownloadManager.retryFix);
    })
    ..define(
      'the fake range server serves a file of {int} MB',
      (ctx, args) => _startRange(ctx, args[0]! as int),
    )
    ..define(
      'the fake range server serves a file of {int} MB and closes cleanly after {int} MB',
      (ctx, args) async {
        // The server sends that many bytes of the body and closes the
        // connection; the resume request is served in full.
        (await _startRange(ctx, args[0]! as int)).params
          ..['dropAfter'] = (args[1]! as int) * mib
          ..['times'] = 1;
      },
    )
    ..define(
      'the fake range server serves a file of {int} MB and ignores range requests',
      (ctx, args) async {
        (await _startRange(ctx, args[0]! as int)).params['ignoreRange'] = 1;
      },
    )
    ..define(
      'the fake range server serves a file of {int} MB declared as {int} MB',
      (ctx, args) async {
        (await _startRange(ctx, args[0]! as int)).declared =
            (args[1]! as int) * mib;
      },
    )
    ..define('the file changes on the server to the validator {string}', (
      ctx,
      args,
    ) async {
      final s = _range(ctx);
      await s.rig.server.bump(_RangeScenario.name);
      s.validators[args[0]! as String] = null; // a new, unknown ETag
    })
    ..define('the file completes', (ctx, args) async {
      final v = _verify(ctx);
      await v.complete(0, v.good);
    })
    ..define('the file completes both times', (ctx, args) async {
      final v = _verify(ctx);
      await v.complete(0, v.bad);
      // The first mismatch discards the file and starts it again.
      expect(v.rig.engine.started.where((r) => r.ordinal == 0), hasLength(2));
      await v.complete(0, v.bad);
    })
    ..define('the file completes with {int} MB', (ctx, args) async {
      final s = _range(ctx);
      final size = (args[0]! as int) * mib;
      expect(s.last, isA<TransferCompleted>());
      expect((s.last! as TransferCompleted).bytes, size);
      await _expectWholeFile(s, size);
    })
    ..define('the file is deleted', (ctx, args) {
      final v = _verify(ctx);
      final id = v.rig.idOf(_title);
      expect(File(v.paths.partFile(id, 0)).existsSync(), isFalse);
      expect(File(v.paths.stagedFile(id, 0)).existsSync(), isFalse);
    })
    ..define('the file is discarded', (ctx, args) async {
      final s = _range(ctx);
      expect(File(s.partFile).existsSync(), isFalse);
      final manager = s.manager;
      if (manager != null) {
        final record = (await manager.store.find(manager.idOf(_title)))!;
        expect(record.entry.state, DownloadEntryState.needsAttention);
        expect(record.files.single.bytesDone, 0);
      }
    })
    ..define('the file is downloaded', (ctx, args) => _downloadAll(ctx))
    ..define('the file is not marked complete', (ctx, args) async {
      // Not at the short length: the only completion is the full file.
      final s = _range(ctx);
      final completions = s.events.whereType<TransferCompleted>().toList();
      expect(completions, hasLength(1));
      expect(completions.single.bytes, s.expected);
      expect(File(s.partFile).lengthSync(), s.expected);
      final drop = s.params['dropAfter']! as int;
      final progressAtDrop = s.events.whereType<TransferProgress>().where(
        (p) => p.bytesDone == drop,
      );
      expect(progressAtDrop, isNotEmpty, reason: 'the cut was not seen');
    })
    ..define(
      'the file is stored under a host-generated name inside the downloads directory',
      (ctx, args) {
        final rig = _rig(ctx);
        final name = ctx[_hostileNameKey]! as String;
        final id = rig.idOf(name);
        final paths = DownloadPaths('/downloads');
        expect(rig.engine.started.single.partFile, paths.partFile(id, 0));
        final staged = rig.audiobooks.requests.single.files.single.path;
        expect(staged, paths.stagedFile(id, 0));
        for (final path in [rig.engine.started.single.partFile, staged]) {
          expect(path, startsWith('/downloads/$id/'));
          expect(path.split('/'), isNot(contains('..')));
          expect(path, isNot(contains('library.db')));
        }
        // And a name like it can never be an entry directory.
        expect(() => paths.entryDirectory(name), throwsArgumentError);
      },
    )
    ..define('the file is treated as interrupted and resumed', (
      ctx,
      args,
    ) async {
      final s = _range(ctx);
      final drop = s.params['dropAfter']! as int;
      final log = await s.requests;
      expect(log, hasLength(2));
      expect(log[1]['range'], 'bytes=$drop-');
      expect(log[1]['ifRange'], isNotNull);
      expect(log[1]['status'], 206);
      expect(s.rig.clock.delays, [DownloadLimits.transferRetryBase]);
    })
    ..define(
      'the file is verified, decrypted and recorded exactly once',
      (ctx, args) => _expectNativeFinishOnce(ctx),
    )
    ..define(
      'the file restarts from zero',
      (ctx, args) => _expectRestartedFromZero(ctx),
    )
    ..define(
      'the files are kept',
      (ctx, args) => _pending('the files are kept'),
    )
    ..define('the global setting is Wi-Fi only', (ctx, args) async {
      await _rig(ctx).networkSettings.setWifiOnly(true);
    })
    ..define('the header {string} is not sent to the new host', (
      ctx,
      args,
    ) async {
      final name = args[0]! as String;
      // The fake range server logs this one request header.
      expect(name.toLowerCase(), 'authorization');
      final s = _security(ctx);
      expect(s.last, isA<TransferCompleted>());
      final origin = await s.servers[0].requestsFor('book.bin');
      final other = await s.servers[1].requestsFor('book.bin');
      expect(origin.single['authorization'], _SecurityScenario.secretFor(name));
      expect(other, hasLength(1));
      expect(other.single['authorization'], isNull);
    })
    ..define(
      'the island briefly expands with the title, {string} and a Play action on iOS {int} or later',
      (ctx, args) => _pending(
        'the island briefly expands with the title, {string} and a Play action on iOS {int} or later',
      ),
    )
    ..define(
      'the island shows the Golpo mark on the leading side',
      (ctx, args) =>
          _pending('the island shows the Golpo mark on the leading side'),
    )
    ..define('the key is no longer in secure storage', (ctx, args) {
      final s = _decrypt(ctx);
      expect(s.vault.isEmpty, isTrue);
      expect(
        s.vault.deletedEntries,
        containsAll([s.rig.idOf('Keyed'), s.rig.idOf('Keyed cancelled')]),
      );
    })
    ..define(
      'the last file of a book is verified',
      (ctx, args) => _pending('the last file of a book is verified'),
    )
    ..define(
      'the library book has the book id assigned at enqueue',
      (ctx, args) =>
          _pending('the library book has the book id assigned at enqueue'),
    )
    ..define(
      'the library derives chapters itself',
      (ctx, args) => _pending('the library derives chapters itself'),
    )
    ..define(
      'the library holds one copy',
      (ctx, args) => _pending('the library holds one copy'),
    )
    ..define(
      'the library receives plain audio that matches the fixture plaintext',
      (ctx, args) {
        final s = _decrypt(ctx);
        final handed = s.rig.audiobooks.requests.single.files.single;
        expect(File(handed.path).readAsBytesSync(), fixturePlaintext);
        expect(s.decryptor.calls, 1);
      },
    )
    ..define('the library storage root holds files', (ctx, args) async {
      final rig = await _storageRig(ctx, files: true);
      final world = _world(ctx);
      await rig.enqueue('Dracula', files: 2);
      final id = rig.idOf('Dracula');
      world.entryId = id;
      world.memory!
        ..addFile('/downloads/$id/1.decrypting.tmp', [1])
        ..addFile('/downloads/gone-entry/0.part', [1]);
      world.fs!.links['/downloads/evil'] = '/library/books';
      expect(world.memory!.filesUnder('/library'), _libraryFiles);
    })
    ..define(
      'the lock screen shows the title, a progress bar, percent and {string}',
      (ctx, args) => _pending(
        'the lock screen shows the title, a progress bar, percent and {string}',
      ),
    )
    ..define('the manager reconciles the part file length', (ctx, args) async {
      final rig = _rig(ctx);
      final id = rig.idOf(_restartTitle);
      expect(rig.lastLaunch!.reconciled.resumed, ['$id/0']);
      final file = (await rig.store.files(id)).single;
      expect(file.bytesDone, ctx[_partBytesKey]);
    })
    ..define('the manager refreshes once and retries', (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.refreshSource.calls, hasLength(1));
      expect(rig.engine.started, hasLength(2));
      final retried = rig.engine.started.last;
      expect(retried.url.path, '/$_refreshTitle-fresh/0.mp3');
      expect(retried.offset, _refreshDone);
    })
    ..define('the manager retries {int} times with exponential backoff', (
      ctx,
      args,
    ) async {
      final s = _range(ctx);
      final retries = args[0]! as int;
      expect(await s.requests, hasLength(retries + 1));
      final delays = s.rig.clock.delays;
      expect(delays, hasLength(retries));
      expect(delays.first, DownloadLimits.transferRetryBase);
      for (var i = 1; i < delays.length; i++) {
        expect(delays[i], delays[i - 1] * 2);
      }
      expect(s.last, isA<TransferFailed>());
      expect((s.last! as TransferFailed).kind, TransferFailureKind.network);
    })
    ..define(
      'the network returns and the transfer resumes',
      (ctx, args) => _transferOnEngine(_range(ctx)),
    )
    ..define('the next request asks for bytes from {int} MB', (
      ctx,
      args,
    ) async {
      final s = _range(ctx);
      final from = (args[0]! as int) * mib;
      final log = await s.requests;
      expect(log, hasLength(2));
      expect(log[0]['range'], isNull);
      expect(log[1]['range'], 'bytes=$from-');
      expect(log[1]['ifRange'], isNotNull);
      expect(log[1]['status'], 206);
    })
    ..define(
      'the notification shows percent and title',
      (ctx, args) => _pending('the notification shows percent and title'),
    )
    ..define(
      'the oldest queued title starts',
      (ctx, args) => _expectNextStarted(ctx),
    )
    ..define('the output is deleted', (ctx, args) {
      final s = _decrypt(ctx);
      final id = s.rig.idOf('Tampered');
      expect(s.decryptor.calls, 1);
      expect(File(s.paths.stagedFile(id, 0)).existsSync(), isFalse);
      expect(File(s.paths.decryptTempFile(id, 0)).existsSync(), isFalse);
      expect(s.rig.audiobooks.requests, isEmpty);
    })
    ..define('the part file is deleted', (ctx, args) {
      expect(_world(ctx).memory!.filesUnder('/downloads'), isEmpty);
    })
    ..define('the part file is discarded', (ctx, args) => _expectTruncated(ctx))
    ..define('the part file is retried at next launch', (ctx, args) async {
      final world = _world(ctx);
      expect(world.memory!.filesUnder('/downloads'), isNotEmpty);
      world.fs!.failing.clear();
      final report = await _rig(ctx).manager.sweepOrphans();
      expect(report.failed, isEmpty);
      expect(world.memory!.filesUnder('/downloads'), isEmpty);
    })
    ..define('the part file is truncated', (ctx, args) => _expectTruncated(ctx))
    ..define('the partial data is kept', (ctx, args) async {
      final rig = _rig(ctx);
      expect(rig.remover.files, isEmpty);
      expect(rig.remover.directories, isEmpty);
      expect(rig.engine.cancelled, isEmpty);
      final entry = (await rig.store.queue()).last;
      final files = await rig.store.files(entry.id);
      expect(files.any((f) => f.bytesDone > 0), isTrue);
      expect(files.every((f) => f.state != DownloadFileState.failed), isTrue);
    })
    ..define(
      'the player is playing file {int}',
      (ctx, args) => _pending('the player is playing file {int}'),
    )
    ..define(
      'the player resumes automatically when the next file completes',
      (ctx, args) => _pending(
        'the player resumes automatically when the next file completes',
      ),
    )
    ..define('the player waits', (ctx, args) => _pending('the player waits'))
    ..define('the plugin {string} is set to {string}', (ctx, args) async {
      final name = args[0]! as String;
      final mode = switch (args[1]! as String) {
        'Any network' => NetworkMode.anyNetwork,
        'Wi-Fi only' => NetworkMode.wifiOnly,
        'Use global setting' => NetworkMode.inherit,
        final other => throw UnimplementedError('network mode "$other"'),
      };
      ctx.state[_netPluginKey] = name;
      await _rig(ctx).networkSettings.setMode(name, mode);
    })
    ..define('the process dies at {int} MB of a file', (ctx, args) async {
      final mb = args[0]! as int;
      final rig = await _diedMidFile(
        ctx,
        sizeBytes: (mb + 40) * _bytesPerMb,
        partBytes: mb * _bytesPerMb,
      );
      final stored = (await rig.store.files(rig.idOf(_restartTitle))).single;
      expect(
        stored.bytesDone,
        lessThan(mb * _bytesPerMb),
        reason: 'flushed earlier',
      );
    })
    ..define('the queue is full', (ctx, args) async {
      final rig = _rig(ctx);
      await _fillSlots(rig);
      expect(
        await rig.titlesIn(DownloadEntryState.active),
        hasLength(DownloadLimits.maxActiveEntries),
      );
    })
    ..define('the redirect is not followed', (ctx, args) async {
      final s = _security(ctx);
      final checks = s.standIn!.checks;
      expect(checks.map((c) => c.hop), [0, 1]);
      expect(checks.last.decision, isA<ConnectionRefused>());
      expect(s.resolver.lookups, isEmpty);
      expect(s.connector.connected, isEmpty);
      expect(await s.servers.single.requestsFor('book.bin'), hasLength(1));
      expect((s.last! as TransferFailed).kind, TransferFailureKind.unsafeLink);
    })
    ..define('the refreshed descriptor is rejected', (ctx, args) {
      final rig = _rig(ctx);
      expect(rig.refreshSource.calls, hasLength(1));
      expect(rig.engine.started, hasLength(1), reason: 'nothing restarted');
    })
    ..define(
      'the refreshed descriptor lists different sizes or a different file count',
      (ctx, args) async {
        final rig = await _refreshing(ctx);
        rig.refreshSource.answer(_freshDescriptor(rig, [_refreshBytes + 1]));
      },
    )
    ..define(
      'the same information is shown with no buttons',
      (ctx, args) => _pending('the same information is shown with no buttons'),
    )
    ..define(
      'the saved position is kept',
      (ctx, args) => _pending('the saved position is kept'),
    )
    ..define('the server answers with status {int} and the whole body', (
      ctx,
      args,
    ) async {
      final s = _range(ctx);
      final log = await s.requests;
      expect(log, hasLength(1));
      expect(log.single['range'], 'bytes=${s.seeded}-');
      expect(log.single['status'], args[0]);
      expect(s.last, isA<TransferCompleted>());
      expect((s.last! as TransferCompleted).bytes, s.size);
    })
    ..define('the settings are unchanged', (ctx, args) {
      final settings = _rig(ctx).networkSettings;
      expect(settings.wifiOnly, isTrue);
      expect(settings.modeOf(rigPluginId), NetworkMode.inherit);
    })
    ..define(
      'the system finished a file transfer while the app process was not running',
      (ctx, args) async {
        final rig = await _diedMidFile(
          ctx,
          sizeBytes: 1000,
          partBytes: 1000,
          encrypted: true,
        );
        final id = rig.idOf(_restartTitle);
        rig.recovery.reports.add(RecoveredFinished(id, 0, bytes: 1000));
      },
    )
    ..define(
      'the title {string} is enqueued again',
      (ctx, args) => _rig(ctx).enqueue(args[0]! as String),
    )
    ..define('the title {string} is queued', (ctx, args) async {
      final rig = _rig(ctx);
      await _fillSlots(rig);
      await rig.enqueue(args[0]! as String);
      expect(await rig.titlesIn(DownloadEntryState.queued), contains(args[0]));
    })
    ..define(
      'the title, queued count, progress bar, bytes, time left, Pause and Cancel are shown',
      (ctx, args) => _pending(
        'the title, queued count, progress bar, bytes, time left, Pause and Cancel are shown',
      ),
    )
    ..define('the titles {string}, {string} and {string} are enqueued', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final titles = args.cast<String>();
      ctx[_titlesKey] = titles;
      for (final t in titles) {
        await rig.enqueue(t);
      }
    })
    ..define('the transfer continues from the saved offset with the new URL', (
      ctx,
      args,
    ) {
      final last = _rig(ctx).engine.started.last;
      expect(last.offset, 40 * _bytesPerMb);
      expect(last.url.path, '/Dracula-fresh/0.mp3');
    })
    ..define('the transfer continues from there', (ctx, args) async {
      final rig = _rig(ctx);
      final request = rig.engine.started.single;
      expect(request.entryId, rig.idOf(_restartTitle));
      expect(request.offset, ctx[_partBytesKey]);
      expect(rig.engine.running, {request.id});
      final file = (await rig.store.files(request.entryId)).single;
      expect(file.state, DownloadFileState.transferring);
      expect(file.attempts, 1, reason: 'a restart is not an attempt');
    })
    ..define(
      'the transfer follows the redirect',
      (ctx, args) => _security(ctx).run(),
    )
    ..define('the transfer is aborted at the declared size plus one byte', (
      ctx,
      args,
    ) {
      final s = _range(ctx);
      expect(s.last, isA<TransferFailed>());
      final failed = s.last! as TransferFailed;
      expect(failed.kind, TransferFailureKind.tooMuchData);
      expect(failed.detail, contains('at byte ${s.expected + 1} '));
      expect(
        s.rig.files.maxLength[s.partFile] ?? 0,
        lessThanOrEqualTo(s.expected),
      );
    })
    ..define(
      'the transfer restarts from zero',
      (ctx, args) => _expectRestartedFromZero(ctx),
    )
    ..define(
      'the transfer resumes',
      (ctx, args) => _transferOnEngine(_range(ctx)),
    )
    ..define('the transfer runs', (ctx, args) async {
      final security = ctx[_securityKey] as _SecurityScenario?;
      if (security != null) return security.run();
      final s = ctx[_rangeKey] as _RangeScenario?;
      if (s == null) {
        await _rig(ctx).settle();
      } else {
        await _transferThroughManager(s);
      }
    })
    ..define('the user cancels it', (ctx, args) async {
      final rig = _rig(ctx);
      expect(
        await rig.manager.cancel(_world(ctx).entryId!),
        isA<ControlDone>(),
      );
      await rig.settle();
    })
    ..define(
      'the user cancels the download while listening',
      (ctx, args) => _pending('the user cancels the download while listening'),
    )
    ..define('the user frees space and returns to the app', (ctx, args) async {
      final rig = _rig(ctx);
      rig.freeSpace!.free = 100 * _gigabyte;
      await rig.settle();
    })
    ..define('the user is told {string}', (ctx, args) {
      final last = _rig(ctx).outcomes.last;
      expect(last, isA<EnqueueMerged>());
      expect((last as EnqueueMerged).userMessage, args[0]);
    })
    ..define(
      'the user leaves the app',
      (ctx, args) => _pending('the user leaves the app'),
    )
    ..define(
      'the user leaves the app during the download',
      (ctx, args) => _pending('the user leaves the app during the download'),
    )
    ..define('the user pauses the download of {string}', (ctx, args) async {
      expect(await _rig(ctx).pause(args[0]! as String), isTrue);
    })
    ..define('the user resumes the download of {string}', (ctx, args) async {
      final rig = _rig(ctx);
      final outcome = await rig.manager.resume(rig.idOf(args[0]! as String));
      expect(outcome, isA<ControlDone>());
      await rig.settle();
    })
    ..define(
      'the user taps Cancel in the expanded island',
      (ctx, args) => _pending('the user taps Cancel in the expanded island'),
    )
    ..define('the user taps {string} on that entry', (ctx, args) async {
      if (args[0] != 'Download now on cellular') {
        _pending('the user taps {string} on that entry');
      }
      final rig = _rig(ctx);
      final id = (await rig.store.queue()).last.id;
      final outcome = await rig.manager.downloadNowOnCellular(id);
      expect(outcome, isA<ControlDone>());
      await rig.settle();
    })
    ..define('the user taps {string} on {string}', (ctx, args) {
      if (args[0] != 'Cancel download') {
        _pending('the user taps {string} on {string}');
      }
      final rig = _rig(ctx);
      // The confirmation stays open until the scenario answers it.
      rig.cancelAnswer = Completer<bool>();
      _controls(ctx).cancelling = rig.manager.cancel(
        rig.idOf(args[1]! as String),
      );
    })
    ..define(
      'the user touches and holds the island',
      (ctx, args) => _pending('the user touches and holds the island'),
    )
    ..define('the verified file is moved into place', (ctx, args) {
      final s = _decrypt(ctx);
      final id = s.rig.idOf('Plain');
      final staged = s.paths.stagedFile(id, 0);
      expect(File(staged).readAsBytesSync(), fixturePlaintext);
      expect(File(s.paths.partFile(id, 0)).existsSync(), isFalse);
      expect(s.rig.audiobooks.requests.single.files.single.path, staged);
    })
    ..define('they start in the order they were added as slots free', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final titles = ctx[_titlesKey]! as List<String>;
      expect(await rig.titlesIn(DownloadEntryState.queued), titles);
      // Free one slot at a time by finishing the oldest active title.
      while ((await rig.titlesIn(DownloadEntryState.queued)).isNotEmpty) {
        final active = await rig.titlesIn(DownloadEntryState.active);
        await rig.finishTitle(active.first);
      }
      expect(rig.startOrder.where(titles.contains).toList(), titles);
    })
    ..define(
      'transfer continues',
      (ctx, args) => _pending('transfer continues'),
    )
    ..define('transfer stops', (ctx, args) {
      final rig = _rig(ctx);
      final id = rig.transferOf(_controls(ctx).title, 0);
      expect(rig.engine.paused, [id]);
      expect(rig.engine.running, isEmpty);
    })
    ..define('waiting entries start without user action', (ctx, args) async {
      final rig = _rig(ctx);
      expect(rig.engine.started, isNotEmpty);
      expect(await rig.titlesIn(DownloadEntryState.waiting), isEmpty);
      expect(await rig.titlesIn(DownloadEntryState.active), ['Dracula']);
    })
    ..define('{int} titles are active and {int} titles are queued', (
      ctx,
      args,
    ) async {
      final rig = _rig(ctx);
      final active = args[0]! as int;
      final queued = args[1]! as int;
      if (rig.entryIds.isEmpty) {
        // As a Given: make it so.
        for (var i = 1; i <= active + queued; i++) {
          await rig.enqueue('Title $i');
        }
      }
      expect(await rig.titlesIn(DownloadEntryState.active), hasLength(active));
      expect(await rig.titlesIn(DownloadEntryState.queued), hasLength(queued));
      expect(rig.engine.running, hasLength(active));
    })
    ..define('{int} titles are enqueued', (ctx, args) async {
      final rig = _rig(ctx);
      for (var i = 1; i <= (args[0]! as int); i++) {
        await rig.enqueue('Title $i');
      }
    });
}
