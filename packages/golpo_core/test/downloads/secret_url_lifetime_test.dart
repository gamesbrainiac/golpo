// DBR-206 (add-librivox-debrid design D9): a TorBox link carries the key as
// `?token=`. This proves WHEN the Dart side of it is deleted, by driving the
// real manager to each event and reading what it still holds through its
// public surface (`descriptorOf`, the refresher's state, the engine's running
// set) and the database rows as text. Each proof starts with a control: the
// sentinel IS found just before the event.
//
// `dart:mirrors` cannot be analysed here, so completeness comes from a source
// pin instead: the manager's own fields are read from its source and must be
// exactly the reviewed list, of which only `_descriptors` can hold a URL.
// A new field fails the pin until someone reviews it.
//
// Not seen: values captured inside closures or futures. The manager keeps
// none by construction; the platform engines are proved by the Kotlin and
// Swift checks.

import 'dart:io';
import 'dart:isolate';

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/download_manager_rig.dart';
import '../support/secret_url_probe.dart';

const _key = 'TEST-KEY';
const _host = 'nexus-1.weur.tb-cdn.st';
const _network = ['*.weur.tb-cdn.st'];

Future<String> _tables(DownloadManagerRig rig) async {
  final out = StringBuffer();
  for (final t in ['downloads', 'download_files']) {
    for (final r in await rig.db.customSelect('select * from $t').get()) {
      out.writeln(r.data);
    }
  }
  return '$out';
}

DownloadDescriptor _secretFile(String slug) => DownloadDescriptor(
  files: [
    DownloadFile(
      url: Uri.https(_host, '/dl/$slug.mp3', {'token': _key, 'file_id': '1'}),
      sizeBytes: 1000,
      mimeType: 'audio/mpeg',
    ),
  ],
).markSecretBearingFiles((u) => '$u'.contains(_key));

void main() {
  late DownloadManagerRig rig;

  setUp(() => rig = DownloadManagerRig(allowlist: _network));
  tearDown(() => rig.close());

  Future<void> enqueue(String title, {String plugin = rigPluginId}) =>
      rig.enqueue(title, descriptor: _secretFile(title), pluginId: plugin);

  Future<void> expectHeld(String title) async {
    expect(rig.manager.descriptorOf(rig.idOf(title)), isNotNull);
    expect(rig.heldUrls(), isNotEmpty, reason: 'control');
    expect(
      rig.engine.started.any((r) => '${r.url}'.contains(_key)),
      isTrue,
      reason: 'control: the engine request carries it',
    );
  }

  void expectGone(String why) {
    expect(rig.heldUrls(), isEmpty, reason: why);
    expect(rig.engine.running, isEmpty, reason: '$why: engine holds nothing');
  }

  test(
    'the manager keeps a URL in no field but _descriptors (source pin)',
    () async {
      final uri = await Isolate.resolvePackageUri(
        Uri.parse('package:golpo_core/src/downloads/download_manager.dart'),
      );
      final source = File.fromUri(uri!).readAsStringSync();
      final workAt = source.indexOf('sealed class _Work');
      expect(workAt, greaterThan(0));
      final field = RegExp(
        r'^  (?:late )?(?:final )?([A-Za-z][^;=()]*?) (_?[a-z][A-Za-z0-9]*)'
        r'(?: =[^;]*)?;$',
        multiLine: true,
      );
      List<String> fields(String text) => [
        for (final m in field.allMatches(text))
          if (!m.group(0)!.contains('static') && m.group(1) != 'final')
            '${m.group(2)}: ${m.group(1)}',
      ];
      final managerStart = source.indexOf('  final DownloadStore _store;');
      final managerFields = fields(
        source.substring(
          managerStart,
          source.indexOf('Stream<void> get changes'),
        ),
      );
      final workFields = fields(source.substring(workAt));
      expect(managerFields, [
        '_store: DownloadStore',
        '_engine: TransferEngine',
        '_clock: Clock',
        '_paths: DownloadPaths',
        '_finisher: FileFinisher',
        '_handoff: HandoffRegistry',
        // (`_allowlistFor`, a closure over allowlists, is not a field of data.)
        '_lookup: DescriptorLookup?',
        '_newId: IdGenerator',
        '_confirmCancel: CancelConfirmation?',
        '_files: DownloadFileRemover',
        '_cleanup: DownloadCleanup?',
        '_diskFull: Map<String, int>',
        '_keys: DownloadKeyVault?',
        '_refresher: DescriptorRefresher?',
        '_asking: Set<String>',
        '_events: StreamSubscription<TransferEvent>',
        '_connectivity: NetworkConnectivity?',
        '_netSettings: DownloadNetworkSettings?',
        '_freeSpace: DownloadFreeSpaceProbe?',
        '_network: NetworkPolicy',
        '_storage: StoragePolicy',
        '_policyEvents: List<StreamSubscription<Object?>>',
        '_cellularOnce: Set<String>',
        // The one URL-capable field, read through `descriptorOf`.
        '_descriptors: Map<String, DownloadDescriptor>',
        '_work: Map<String, _Work>',
        '_transfers: Map<String, _Transfer>',
        '_side: Set<Future<void>>',
        '_tail: Future<void>',
        '_closed: bool',
        // (`_changes`, an untyped StreamController<void>, carries no data.)
      ], reason: 'a new manager field: can it hold a URL? Then prove its end.');
      expect(workFields, [
        'entryId: String',
        'ordinal: int',
        'transferId: String',
        'bytesDone: int',
        'etag: String?',
        'lastModified: String?',
        'lastFlush: DateTime',
        'ordinal: int',
        'done: Completer<void>',
      ], reason: 'work items hold ids, counts and validators only');
    },
  );

  test('the probe finds a held link (it can fail)', () async {
    await enqueue('A');
    expect(rig.heldUrls().where((u) => u.contains(_key)), hasLength(1));
  });

  test('after hand-off: gone from the manager and the tables', () async {
    await enqueue('A');
    await expectHeld('A');
    expect(await _tables(rig), isNot(contains(_key)));
    await rig.finishTitle('A');
    expect((await rig.entryOf('A')).state, DownloadEntryState.finished);
    expect(rig.audiobooks.requests, isNotEmpty, reason: 'handed to library');
    expectGone('after hand-off');
    expect(await _tables(rig), isNot(contains(_key)));
  });

  test('after cancel: gone', () async {
    await enqueue('A');
    await expectHeld('A');
    await rig.manager.cancel(rig.idOf('A'));
    await rig.settle();
    expect(rig.engine.cancelled, [rig.transferOf('A', 0)]);
    expectGone('after cancel');
  });

  test('failure keeps it in memory (needs attention), then cancel '
      'deletes it', () async {
    await enqueue('A');
    await expectHeld('A');
    rig.engine.fail(rig.transferOf('A', 0), TransferFailureKind.notFound);
    await rig.settle();
    expect((await rig.entryOf('A')).state, DownloadEntryState.needsAttention);
    // Design D9: held in memory until cancel (not at rest).
    expect(rig.heldUrls(), isNotEmpty, reason: 'control: kept');
    expect(await _tables(rig), isNot(contains(_key)));
    await rig.manager.cancel(rig.idOf('A'));
    await rig.settle();
    expectGone('after failure then cancel');
  });

  test('plugin removal cancels its downloads and only those', () async {
    await enqueue('A');
    await enqueue('B', plugin: 'other-plugin');
    await expectHeld('A');
    final report = await rig.manager.cancelAllFor(rigPluginId);
    await rig.settle();
    expect(report.cancelled, 1);
    expect(rig.engine.cancelled, [rig.transferOf('A', 0)]);
    expect(rig.manager.descriptorOf(rig.idOf('A')), isNull);
    expect(rig.manager.descriptorOf(rig.idOf('B')), isNotNull);
    // The other plugin's download still holds its link (control that the
    // removal deleted only what it should).
    expect(rig.heldUrls(), isNotEmpty);
    await rig.manager.cancelAllFor('other-plugin');
    await rig.settle();
    expectGone('after both plugins are removed');
  });
}
