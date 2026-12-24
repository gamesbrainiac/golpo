/// The device of the download-link leak proof (DBR-207, add-librivox-debrid
/// design D10): a TorBox link carries the listener's key as `?token=`, and
/// nothing the Dart side of a download writes or prints may show it.
///
/// Everything a leak could pass through is real: the [DownloadManager] over
/// a library database FILE, the real [HttpRangeEngine] against
/// `tools/fake-range-server/` (a loopback server standing in for
/// `nexus-1.weur.tb-cdn.st`; every hop is put to the production URL rules
/// with the transfer's own allowlist by [NamedStandInPolicy], and off-list
/// targets to the production [SecureTransferPolicy]), and afterwards the
/// real [BackupExporter] with the real deflater. The engine's events, every
/// `print` of the zone the flows run in, every uncaught error, the requests
/// the manager built, and the download rows are collected as text.
///
/// One title per flow: success, a 403 (whose refresh then fails), a
/// redirect to a host the transfer may not reach (the `Location` carries the
/// token too), and a failure (HTTP 500 until the engine gives up). Run
/// "registered" (the file marked `secretBearing`, as the gateway marks a URL
/// holding a registered secret: the allowlist is narrowed) or "not
/// registered" (unmarked: the plugin's whole list).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/library_backup_io.dart';
import 'package:golpo_core/library_import_io.dart';
import 'package:test/test.dart';

import 'download_manager_rig.dart';
import 'fake_range_server.dart';
import 'range_engine_rig.dart' show InstantClock;
import 'secret_scan.dart';
import 'secure_transfer_fakes.dart';

/// The sentinel of the feature file (`token=SENTINEL-7f3a`).
const leakSentinel = 'SENTINEL-7f3a';

/// A second sentinel whose characters a URL, a form and base64 each write
/// differently.
const leakSentinelB = 'TEST KEY/b+c=9&x?y';

/// Both sentinels.
const leakSentinels = [leakSentinel, leakSentinelB];

/// The host the loopback server plays.
const leakCdnHost = 'nexus-1.weur.tb-cdn.st';

/// The LibriVox debrid allowlist of design D8.
const leakPluginNetwork = [
  'librivox.org',
  'archive.org',
  '*.archive.org',
  'api.torbox.app',
  'www.premiumize.me',
  '*.energycdn.com',
  '*.weur.tb-cdn.st',
];

/// The four flows of the scenario, by title.
enum LeakFlow { success, forbidden, refusedRedirect, failure }

/// Hands each request to the inner engine with its URL moved to the
/// loopback server (scheme, host and port only: path and query, the token
/// included, are sent as they are). TEST ONLY.
final class _StandInEngine implements TransferEngine {
  _StandInEngine(this.inner, this.base);

  final HttpRangeEngine inner;
  final Uri base;

  /// Every request the manager started, as it built it.
  final List<TransferRequest> started = [];

  @override
  Stream<TransferEvent> get events => inner.events;

  @override
  Future<void> start(TransferRequest request) {
    started.add(request);
    return inner.start(
      TransferRequest(
        entryId: request.entryId,
        ordinal: request.ordinal,
        url: request.url.replace(
          scheme: base.scheme,
          host: base.host,
          port: base.port,
        ),
        partFile: request.partFile,
        expectedBytes: request.expectedBytes,
        allowlist: request.allowlist,
        offset: request.offset,
        headers: request.headers,
        etag: request.etag,
        lastModified: request.lastModified,
        maxBytesWhenUnknown: request.maxBytesWhenUnknown,
      ),
    );
  }

  @override
  Future<void> pause(String id) => inner.pause(id);

  @override
  Future<void> cancel(String id) => inner.cancel(id);
}

/// See the library comment.
final class SecretUrlLeakWorld {
  SecretUrlLeakWorld._(this.dir, this.server, this.db, this.rig, this._engine);

  /// Starts the server, the database file and the manager; everything is
  /// closed and deleted in tear-down.
  static Future<SecretUrlLeakWorld> start() async {
    final server = await FakeRangeServer.start();
    final dir = Directory.systemTemp.createTempSync('golpo-link-leak-');
    final db = LibraryDatabase(NativeDatabase(File('${dir.path}/golpo.db')));
    final policy = NamedStandInPolicy(
      {server.base: leakCdnHost},
      SecureTransferPolicy(
        resolver: ScriptedResolver(),
        connector: RecordingConnector(1),
      ),
    );
    final engine = _StandInEngine(
      HttpRangeEngine(policy: policy, clock: InstantClock()),
      server.base,
    );
    final rig = DownloadManagerRig(
      allowlist: leakPluginNetwork,
      transferEngine: engine,
      downloadsRoot: '${dir.path}/Downloads',
      database: db,
    );
    final world = SecretUrlLeakWorld._(dir, server, db, rig, engine);
    world._events = engine.events.listen(
      (e) => world.texts.add('event $e ${e is TransferFailed ? e.detail : ''}'),
    );
    addTearDown(world.close);
    return world;
  }

  final Directory dir;
  final FakeRangeServer server;
  final LibraryDatabase db;
  final DownloadManagerRig rig;
  final _StandInEngine _engine;
  late final StreamSubscription<TransferEvent> _events;
  var _closed = false;

  /// Everything the Dart side produced as text: events and their details,
  /// printed lines, uncaught errors, requests and descriptors as text.
  final List<String> texts = [];

  /// The requests the manager built (they carry the token: control).
  List<TransferRequest> get started => _engine.started;

  /// The logical link of [flow] (on [leakCdnHost]) with both sentinels.
  static Uri link(LeakFlow flow, {required bool registered}) {
    final off = registered ? 'archive.org' : 'off-list.example';
    return Uri.https(leakCdnHost, '/files/${flow.name}.bin', {
      'size': '1000',
      'token': leakSentinel,
      'key': leakSentinelB,
      if (flow == LeakFlow.forbidden) 'status': '403',
      if (flow == LeakFlow.failure) 'status': '500',
      if (flow == LeakFlow.refusedRedirect)
        'redirect':
            '${Uri.https(off, '/files/x.bin', {'token': leakSentinel, 'key': leakSentinelB})}',
    });
  }

  /// The title of [flow] in a run.
  static String title(LeakFlow flow, {required bool registered}) =>
      '${registered ? 'Registered' : 'Plain'} ${flow.name}';

  /// Enqueues the four flows and waits until each has ended (a refresh
  /// after the 403 is refused, so that entry needs attention).
  Future<void> runFlows({required bool registered}) async {
    rig.refreshSource.failWith(DescriptorFetchError.refused);
    await runZonedGuarded(
      () async {
        for (final flow in LeakFlow.values) {
          final name = title(flow, registered: registered);
          var descriptor = DownloadDescriptor(
            files: [
              DownloadFile(
                url: link(flow, registered: registered),
                sizeBytes: 1000,
                mimeType: 'audio/mpeg',
              ),
            ],
          );
          if (registered) {
            descriptor = descriptor.markSecretBearingFiles(
              (u) => '$u'.contains(leakSentinel),
            );
          }
          texts
            ..add('descriptor $descriptor ${descriptor.files.single}')
            ..add('outcome ${await rig.enqueue(name, descriptor: descriptor)}');
          await _ended(name);
        }
      },
      (error, stack) => texts.add('uncaught $error\n$stack'),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => texts.add('print $line'),
      ),
    );
    for (final r in started) {
      texts.add('request $r ${r.allowlist.patterns}');
    }
  }

  Future<void> _ended(String title) async {
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      await rig.settle();
      final entry = await rig.entryOf(title);
      if (entry.state == DownloadEntryState.finished ||
          entry.state == DownloadEntryState.needsAttention) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('$title did not end: ${await rig.entryOf(title)}');
  }

  /// The state and code of [flow]'s entry and file.
  Future<(DownloadEntryState, String?, String?)> outcomeOf(
    LeakFlow flow, {
    required bool registered,
  }) async {
    final record = (await rig.store.find(
      rig.idOf(title(flow, registered: registered)),
    ))!;
    return (
      record.entry.state,
      record.entry.stateReason,
      record.files.single.errorCode,
    );
  }

  /// Every row of the download tables, every field, as text.
  Future<List<String>> rows() async => [
    for (final e in await rig.store.queue()) ...[
      '$e ${e.title} ${e.stateReason} ${e.attentionFix} ${e.metadataJson}',
      for (final f in await rig.store.files(e.id))
        '$f ${f.errorCode} ${f.etag} ${f.lastModified} ${f.mimeType}',
    ],
  ];

  /// A backup of the device, written by the real exporter.
  Future<File> exportBackup() async {
    final storage = Directory('${dir.path}/storage')
      ..createSync(recursive: true);
    final out = Directory('${dir.path}/backups')..createSync(recursive: true);
    const fs = IoImportFileSystem();
    final repo = DriftLibraryRepository(db);
    if ((await repo.listChildren(null)).isEmpty) {
      await repo.createBook(
        const NewBook(
          title: 'Beacon Second Reader',
          author: 'A. Reader',
          files: [NewBookFile(relativePath: 'part1.mp3', durationMs: 60000)],
        ),
      );
    }
    final path = '${out.path}/golpo-backup-${out.listSync().length}.zip';
    final result =
        await BackupExporter(
          library: repo,
          progress: DriftProgressStore(db),
          settings: DriftSettingsStore(db),
          storage: StorageResolver(FixedStorageRoot(storage.path)),
          sourceFileSystem: fs,
          now: () => DateTime.utc(2026, 12, 24, 12),
          appVersion: '1.0.0+1',
          schemaVersion: LibraryDatabase.currentSchemaVersion,
          deflater: createIoZipDeflater,
        ).export(
          BackupDestination(
            fileSystem: fs,
            path: path,
            freeSpaceBytes: () async => null,
          ),
        );
    expect(result, isA<BackupExported>(), reason: '$result');
    return File(path);
  }

  /// `sentinel/form` hits in [text].
  static List<String> find(String text) =>
      findSecrets(utf8.encode(text), leakSentinels);

  /// Hits in every file of the device (the database file included) and in
  /// every entry of a backup. Closes the manager and the database first, so
  /// the file is complete.
  Future<List<String>> scanFiles() async {
    await close(deleteFiles: false);
    return findSecretsInFiles(dir, leakSentinels);
  }

  Future<void> close({bool deleteFiles = true}) async {
    if (!_closed) {
      _closed = true;
      await _events.cancel();
      await rig.close();
      await _engine.inner.close();
      await server.close();
    }
    if (deleteFiles && dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
