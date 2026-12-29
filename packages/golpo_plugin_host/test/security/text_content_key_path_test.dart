// A text descriptor with a content key never reaches the download manager
// (add-companion-texts task 5.4; design D15; plugin-host-api spec, "Text
// download descriptor contract").
//
// The path is the app's own: plugin code in a real QuickJS worker, the real
// `PluginGateway` with its content-key store, `GatewayTextDescriptorPort`,
// `TextDownloadStarter`, and the real `DownloadManager` over its database;
// for a link that has to be renewed, `GatewayDescriptorSource`. Only the
// transfer engine is a fake: it counts what it was asked to fetch.
//
// `contentKey` refuses the descriptor. The contract ignores fields it does
// not know (`drm`, `licenseUrl`, a key inside `file`), so those are dropped:
// the test shows that nothing of them reaches the queue, the database, the
// secure store or the log. A file that really is protected is refused when
// it is linked (`packages/golpo_core/test/companion/hostile_corpus_test.dart`).
//
// Run this file alone, never two `dart test` processes in this package.
@Tags(['security'])
@Timeout(Duration(seconds: 60))
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../../../golpo_core/test/support/download_manager_rig.dart';

/// In every key, licence and address a hostile answer carries.
const _marker = 'SECRET';

const _key =
    "{ scheme: 'aes-256-ctr', "
    "key: 'SECRETk3yAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=', "
    "iv: 'AAAAAAAAAAAAAAAAAAAAAA==' }";

/// Answers that carry a `contentKey`, by item id.
const _withKey = {
  'key': 'd.contentKey = $_key; return d;',
  'key-per-file':
      "d.contentKey = { scheme: 'aes-256-ctr', key: 'SECRET', perFile: true }; "
      "d.file.iv = 'SECRET'; return d;",
  'key-unknown-scheme': "d.contentKey = { scheme: 'adept-SECRET' }; return d;",
  'key-string': "d.contentKey = 'SECRET'; return d;",
  'key-empty': 'd.contentKey = {}; return d;',
  'key-false': 'd.contentKey = false; return d;',
  'key-in-audio-shape':
      'return { files: [{ url: d.file.url, sizeBytes: 100, '
      "mimeType: 'audio/mpeg' }], contentKey: $_key };",
};

/// Answers that hint at protection in fields the contract does not know.
const _withHint = {
  'hint-drm': "d.drm = { system: 'adept', token: 'SECRET' }; return d;",
  'hint-licence':
      "d.license = 'SECRET'; "
      "d.licenseUrl = 'https://evil.example/SECRET'; return d;",
  'hint-encryption': "d.encryption = 'aes SECRET'; return d;",
  'hint-other-spelling':
      'd.ContentKey = $_key; d.content_key = $_key; return d;',
  'hint-in-file':
      "d.file.contentKey = $_key; d.file.iv = 'SECRET'; "
      "d.file.drm = 'SECRET'; return d;",
};

String _source() => [
  'var calls = {}; var DOWNLOAD = {};',
  'function plain(format) { return { '
      "file: { url: 'https://example.org/f.epub', sizeBytes: 100 }, "
      'format: format }; }',
  for (final MapEntry(:key, :value) in {..._withKey, ..._withHint}.entries)
    'DOWNLOAD[${jsonEncode(key)}] = function (d) { $value };',
  // A good answer first, a content key whenever the link is renewed.
  "DOWNLOAD['key-later'] = function (d) { "
      "if (calls['key-later'] > 1) d.contentKey = $_key; return d; };",
  'async function searchTexts() { return { items: [] }; }',
  'async function getTextDownload(id, format) { '
      'calls[id] = (calls[id] || 0) + 1; '
      'var f = DOWNLOAD[id]; var d = plain(format); return f ? f(d) : d; }',
].join('\n');

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

const _pluginId = 'test.text-key';

final class _World {
  _World._(this.dir, this.scheduler, this.table);

  static Future<_World> create() async {
    final dir = Directory.systemTemp.createTempSync('golpo-text-key-');
    final sink = _Sink();
    final w = _World._(
      dir,
      PluginScheduler(logSink: sink, signInFlavour: SignInFlavour.open),
      GatewayPluginTable(),
    ).._sink = sink;
    addTearDown(() async {
      await w.rig.close();
      await w.scheduler.dispose();
      dir.deleteSync(recursive: true);
    });
    final file = File('${dir.path}/plugin.js')..writeAsStringSync(_source());
    await w.scheduler.register(
      PluginBundle(
        pluginId: _pluginId,
        capabilities: const {PluginCapability.texts},
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
        networkDomains: const ['example.org'],
      ),
    );
    w.table.put(
      GatewayPlugin(
        pluginId: _pluginId,
        capabilities: const {PluginCapability.texts},
        allowlist: DomainAllowlist.parse(const ['example.org']),
      ),
    );
    await w.rig.db
        .into(w.rig.db.items)
        .insert(
          ItemsCompanion.insert(
            id: 'book',
            kind: ItemKind.book,
            title: 'Dracula',
            addedAt: DateTime.utc(2026),
          ),
        );
    return w;
  }

  final Directory dir;
  final PluginScheduler scheduler;
  final GatewayPluginTable table;
  late final _Sink _sink;
  final vault = InMemorySecureKeyValueStore();

  late final gateway = PluginGateway(
    scheduler: scheduler,
    plugins: table,
    logSink: _sink,
    contentKeys: ContentKeyStore(store: vault),
  );
  late final rig = DownloadManagerRig(
    allowlist: const ['example.org'],
    descriptorSource: GatewayDescriptorSource(gateway),
  );
  late final starter = TextDownloadStarter(
    descriptors: GatewayTextDescriptorPort(gateway),
    manager: DownloadManagerSink(rig.manager),
  );

  Future<TextDownloadStart> start(String item) async {
    final result = await starter.start(
      TextDownloadChoice(
        pluginId: _pluginId,
        itemId: item,
        format: TextFormat.epub,
        bookId: 'book',
        bookTitle: 'Dracula',
      ),
    );
    await rig.settle();
    return result;
  }

  /// Every row of every table, as text.
  Future<List<String>> rows() async => [
    for (final t in rig.db.allTables)
      for (final row
          in await rig.db
              .customSelect('SELECT * FROM "${t.actualTableName}"')
              .get())
        '${t.actualTableName} ${row.data}',
  ];

  /// Nothing of the answer was kept or written down.
  Future<void> expectNoTrace() async {
    expect(vault.journal, isEmpty, reason: 'the secure store was used');
    for (final row in await rows()) {
      expect(row, isNot(contains(_marker)));
    }
    for (final e in _sink.entries) {
      expect(e.message, isNot(contains(_marker)));
      expect(jsonEncode(e.fields), isNot(contains(_marker)));
    }
  }
}

Future<void> _until(Future<bool> Function() done, String what) async {
  final watch = Stopwatch()..start();
  while (!await done()) {
    if (watch.elapsed > const Duration(seconds: 30)) fail('never: $what');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

void main() {
  test(
    'the path works: a plain text is queued and its transfer starts',
    () async {
      final w = await _World.create();
      final started = await w.start('plain');
      expect(started, isA<TextDownloadQueued>(), reason: '$started');
      final entry = (await w.rig.store.queue()).single;
      expect(entry.kind, DownloadKind.text);
      expect(entry.targetBookId, 'book');
      expect(w.rig.engine.started, hasLength(1));
    },
  );

  for (final item in _withKey.keys) {
    test('$item is refused before anything is queued, stored or '
        'logged', () async {
      final w = await _World.create();
      final before = await w.rows();

      final started = await w.start(item);

      expect(started, isA<TextDownloadRefused>(), reason: '$started');
      expect(
        (started as TextDownloadRefused).message,
        isNot(contains(_marker)),
      );
      expect(await w.rig.store.queue(), isEmpty);
      expect(await w.rows(), before);
      expect(w.rig.engine.started, isEmpty);
      await w.expectNoTrace();
      // The refusal itself is in the plugin's log, by field name only.
      expect(
        [for (final e in w._sink.entries) e.message].join('\n'),
        contains('contentKey'),
      );
    });
  }

  for (final item in _withHint.keys) {
    test('$item: the hint is dropped before the queue', () async {
      final w = await _World.create();

      final started = await w.start(item);

      expect(started, isA<TextDownloadQueued>(), reason: '$started');
      final entry = (await w.rig.store.queue()).single;
      expect(entry.encryptionScheme, isNull);
      final kept = w.rig.manager.descriptorOf(entry.id)!;
      expect(kept.contentKey, isNull);
      expect(kept.files.single.iv, isNull);
      expect(kept.files.single.url, Uri.parse('https://example.org/f.epub'));
      await w.expectNoTrace();
    });
  }

  test('a content key in a renewed descriptor is refused: nothing is '
      'transferred with it and no key is stored', () async {
    final w = await _World.create();
    final started = await w.start('key-later') as TextDownloadQueued;
    expect(w.rig.engine.started, hasLength(1));

    w.rig.engine.fail(
      w.rig.engine.started.single.id,
      TransferFailureKind.linkRejected,
    );
    await _until(() async {
      w.rig.clock.advance(DownloadLimits.descriptorRefreshRetryDelay);
      final entry = (await w.rig.store.find(started.entryId))!.entry;
      return entry.state == DownloadEntryState.needsAttention;
    }, 'the renewal is given up');

    expect(w.rig.engine.started, hasLength(1));
    final entry = (await w.rig.store.find(started.entryId))!.entry;
    expect(entry.encryptionScheme, isNull);
    expect(w.rig.manager.descriptorOf(entry.id)?.contentKey, isNull);
    await w.expectNoTrace();
  });
}
