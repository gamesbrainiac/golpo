// Content keys (task 4.5 of add-plugin-runtime, PLG-405): an accepted
// descriptor's key is stored by the host under `golpo.book.<bookId>.key`,
// outside every plugin's secure-storage namespace, and is never logged or
// handed back to a plugin (plugin-host-api spec, "Content-key descriptors";
// plugin-sandbox spec, "Secret redaction in logs"; design D6).
//
// The gateway tests run the real scheduler and real QuickJS plugins, with
// the real log store on an in-memory library database.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart';

const _book = 'b7d3a1c2-5e4f-4a6b-9c8d-0e1f2a3b4c5d';
const _bookName = 'golpo.book.$_book.key';

final _keyBytes = List<int>.generate(32, (i) => (i * 37 + 11) & 0xFF);
final _ivBytes = List<int>.generate(12, (i) => (i * 53 + 5) & 0xFF);
final _key2Bytes = List<int>.generate(32, (i) => (i * 29 + 101) & 0xFF);
final _keyB64 = base64Encode(_keyBytes);
final _ivB64 = base64Encode(_ivBytes);
final _key2B64 = base64Encode(_key2Bytes);

/// Every form of the key a log, an error or an event must never show.
final _keyForms = [
  _keyB64,
  hexOf(_keyBytes),
  hexOf(_keyBytes).toUpperCase(),
  _keyB64.replaceAll('+', '-').replaceAll('/', '_'),
];

ContentKey _gcmKey([List<int>? key]) => ContentKey(
  scheme: ContentKeyScheme.aes256Gcm,
  key: key ?? _keyBytes,
  iv: _ivBytes,
);

void _expectNoKey(String text, {String? reason}) {
  for (final form in _keyForms) {
    expect(text, isNot(contains(form)), reason: reason);
  }
}

void main() {
  group('ContentKeyStore', () {
    late InMemorySecureKeyValueStore store;
    late InMemorySecretRegistry secrets;
    late ContentKeyStore keys;

    setUp(() {
      store = InMemorySecureKeyValueStore();
      secrets = InMemorySecretRegistry();
      keys = ContentKeyStore(store: store, secrets: secrets);
    });

    test('stores the key under exactly golpo.book.<bookId>.key', () async {
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
      expect(contentKeyItemName(_book), _bookName);
      expect(store.items.keys, [_bookName]);
      expect(store.journal, ['write $_bookName']);
      expect(await keys.read(_book), _gcmKey());
    });

    test('a per-file key round-trips without a book IV', () async {
      final perFile = ContentKey(
        scheme: ContentKeyScheme.aes128Ctr,
        key: List.filled(16, 9),
        perFile: true,
      );
      await keys.save(_book, perFile, pluginId: 'org.example.a');
      expect(await keys.read(_book), perFile);
    });

    test('saving again replaces the key (re-acquire)', () async {
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
      await keys.save(_book, _gcmKey(_key2Bytes), pluginId: 'org.example.a');
      expect(store.items.keys, [_bookName]);
      expect(await keys.read(_book), _gcmKey(_key2Bytes));
    });

    test('delete removes the key; deleting a missing key succeeds', () async {
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
      await keys.delete(_book);
      expect(store.items, isEmpty);
      expect(await keys.read(_book), isNull);
      await keys.delete(_book);
    });

    test('a book id that could escape its name is refused', () async {
      for (final bad in ['', 'a.b', 'x.key', '../a', 'a b', 'é', 'a' * 65]) {
        expect(
          () => keys.save(bad, _gcmKey(), pluginId: 'org.example.a'),
          throwsArgumentError,
          reason: bad,
        );
        expect(() => keys.read(bad), throwsArgumentError, reason: bad);
        expect(() => keys.delete(bad), throwsArgumentError, reason: bad);
      }
      expect(store.journal, isEmpty);
    });

    test('an undecryptable or malformed item reads as absent and is '
        'deleted', () async {
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
      store.corrupt(_bookName);
      expect(await keys.read(_book), isNull);
      expect(store.items, isEmpty);
      store.seed(_bookName, '{"v":1,"scheme":"plugin-js"}');
      expect(await keys.read(_book), isNull);
      expect(store.items, isEmpty);
    });

    test('a locked keystore fails with SecureStoreException', () async {
      store.failure = SecureStoreFailure.locked;
      await expectLater(
        keys.save(_book, _gcmKey(), pluginId: 'org.example.a'),
        throwsA(isA<SecureStoreException>()),
      );
      await expectLater(keys.read(_book), throwsA(isA<SecureStoreException>()));
    });

    test('a read registers the key for redaction under the plugin that '
        'supplied it (after a restart)', () async {
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
      final later = InMemorySecretRegistry();
      final restarted = ContentKeyStore(store: store, secrets: later);
      await restarted.read(_book);
      final redactor = SecretRedactor(later);
      for (final form in _keyForms) {
        expect(
          redactor.redactText('org.example.a', 'k=$form'),
          'k=$redactionMarker',
        );
        expect(redactor.redactText('org.example.b', form), form);
      }
    });

    test('toString never shows a key', () async {
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
      _expectNoKey('$keys $store');
    });
  });

  group('plugin secure storage cannot reach a content key', () {
    late InMemorySecureKeyValueStore store;
    late PluginSecureStorageService plugins;
    late ContentKeyStore keys;

    setUp(() async {
      store = InMemorySecureKeyValueStore();
      final secrets = InMemorySecretRegistry();
      plugins = PluginSecureStorageService(store: store, secrets: secrets);
      keys = ContentKeyStore(store: store, secrets: secrets);
      await keys.save(_book, _gcmKey(), pluginId: 'org.example.a');
    });

    Future<void> expectKeyIntact() async {
      expect(await keys.read(_book), _gcmKey());
    }

    test('the literal name is refused as a key', () async {
      for (final name in [_bookName, 'golpo.book.$_book', '$_book.key']) {
        await expectLater(
          plugins.get('org.example.a', name),
          throwsA(
            isA<HostCallError>().having(
              (e) => e.reason,
              'reason',
              'invalid-argument',
            ),
          ),
        );
        await expectLater(
          plugins.set('org.example.a', name, 'overwrite'),
          throwsA(isA<HostCallError>()),
        );
        await expectLater(
          plugins.remove('org.example.a', name),
          throwsA(isA<HostCallError>()),
        );
      }
      await expectKeyIntact();
    });

    test('the supplying plugin, a second plugin and a plugin named '
        '"golpo.book" reach only their own namespace', () async {
      for (final id in ['org.example.a', 'org.example.b', 'golpo.book']) {
        for (final k in ['key', _book]) {
          expect(await plugins.get(id, k), isNull, reason: '$id $k');
          await plugins.set(id, k, 'plugin value');
          expect(await plugins.get(id, k), 'plugin value');
          await plugins.remove(id, k);
        }
      }
      await plugins.set('golpo.book', 'key', 'plugin value');
      expect(store.items.keys, contains('golpo.plugin.golpo.book.key'));
      await expectKeyIntact();
    });

    test('an account wipe and a plugin removal leave content keys', () async {
      await plugins.set('org.example.a', 'refresh', 'tok-abcdefgh');
      await plugins.clear('org.example.a');
      await plugins.deleteForPlugin('org.example.a');
      await plugins.deleteForPlugin('golpo.book');
      expect(store.items.keys, [_bookName]);
      await expectKeyIntact();
    });

    test('through the real runtime (QuickJS)', () async {
      final dir = Directory.systemTemp.createTempSync('golpo-ck-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/p.js')
        ..writeAsStringSync('''
async function getDetails(id) { return null; }
async function search(q) {
  const errOf = async (p) => {
    try { return { value: await p }; }
    catch (e) { return { code: e.code, reason: e.reason }; }
  };
  return {
    literal: await errOf(host.secureStorage.get('$_bookName')),
    overwrite: await errOf(host.secureStorage.set('$_bookName', 'x')),
    key: await errOf(host.secureStorage.get('key')),
    book: await errOf(host.secureStorage.get('$_book')),
  };
}
''');
      final rt = PluginRuntime(
        PluginBundle(
          pluginId: 'org.example.a',
          capabilities: const {PluginCapability.search},
          bundlePath: file.path,
          sha256: hexOf(
            const DartSha256().hashSync(file.readAsBytesSync()).bytes,
          ),
          secureStorage: true,
        ),
        hostDispatcher: HostServiceRouter()..addAll(plugins.handlers),
        signInFlavour: SignInFlavour.open,
      );
      addTearDown(rt.dispose);
      await rt.load();
      final refused = {'code': 'plugin-fault', 'reason': 'invalid-argument'};
      expect(await rt.call('search', ['q']), {
        'literal': refused,
        'overwrite': refused,
        'key': {'value': null},
        'book': {'value': null},
      });
      await expectKeyIntact();
    });
  });

  group('PluginGateway.getDownload with a book id', () {
    late HostWorld world;
    late Directory dir;
    late InMemorySecretRegistry secrets;
    late InMemorySecureKeyValueStore store;
    late ContentKeyStore keys;
    late PluginLogStore logs;
    late PluginScheduler scheduler;
    late GatewayPluginTable table;
    late PluginGateway gateway;
    late List<PluginFaultEvent> faults;
    var n = 0;

    final now = DateTime.utc(2026, 12, 19, 12);

    String source() =>
        '''
var seen = [];
function file(n) { return { url: 'https://example.org/f' + n + '.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' }; }
function keyed(key) {
  return { files: [file(1), file(2)], contentKey: { scheme: 'aes-256-gcm', key: key, iv: '$_ivB64' } };
}
async function getDownload(id) {
  seen.push(JSON.stringify(Array.prototype.slice.call(arguments)));
  switch (id) {
    case 'key': return keyed('$_keyB64');
    case 'key2': return keyed('$_key2B64');
    case 'plain': return { files: [file(1)] };
    case 'echo':
      host.log.info('got key $_keyB64');
      host.log.warn('hex ${hexOf(_keyBytes)}', { key: '$_keyB64' });
      return keyed('$_keyB64');
    case 'off': return { files: [{ url: 'https://evil.example/f.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' }],
      contentKey: { scheme: 'aes-256-gcm', key: '$_key2B64', iv: '$_ivB64' } };
    case 'cipher': return { files: [file(1)], contentKey: { scheme: 'plugin-js', key: '$_key2B64', iv: '$_ivB64' } };
    case 'short': return { files: [file(1)], contentKey: { scheme: 'aes-256-gcm', key: '${base64Encode(List.filled(16, 3))}', iv: '$_ivB64' } };
  }
  return null;
}
async function getDetails(id) { return null; }
async function search(q) {
  switch (q.text) {
    case 'log':
      host.log.error('later ' + '$_keyB64' + ' and ${hexOf(_keyBytes).toUpperCase()}');
      return { items: [] };
    case 'network': throw host.PluginError('network', 'failed with $_keyB64', { reason: 'offline' });
    case 'throw': throw new Error('boom $_keyB64');
    case 'seen': return { items: [{ id: 's', title: JSON.stringify(seen), authors: ['A'], availability: 'free' }] };
  }
  return { items: [] };
}
''';

    String sha(List<int> bytes) =>
        hexOf(const DartSha256().hashSync(bytes).bytes);

    Future<String> install() async {
      final id = 'test.contentkey.p${n++}';
      final file = File('${dir.path}/$id.js')..writeAsStringSync(source());
      const caps = {PluginCapability.search, PluginCapability.source};
      await scheduler.register(
        PluginBundle(
          pluginId: id,
          capabilities: caps,
          bundlePath: file.path,
          sha256: sha(file.readAsBytesSync()),
          networkDomains: const ['example.org'],
        ),
      );
      table.put(
        GatewayPlugin(
          pluginId: id,
          capabilities: caps,
          allowlist: DomainAllowlist.parse(const ['example.org']),
        ),
      );
      return id;
    }

    setUp(() async {
      world = await HostWorld.create();
      dir = Directory.systemTemp.createTempSync('golpo-ck-gateway-');
      secrets = InMemorySecretRegistry();
      store = InMemorySecureKeyValueStore();
      keys = ContentKeyStore(store: store, secrets: secrets);
      logs = PluginLogStore(
        world.db,
        secrets: secrets,
        flushDelay: const Duration(days: 1),
      );
      faults = [];
      scheduler = PluginScheduler(
        logSink: logs,
        secrets: secrets,
        observerFor: (_) => _FaultRecorder(faults),
        signInFlavour: SignInFlavour.open,
      );
      table = GatewayPluginTable();
      gateway = PluginGateway(
        scheduler: scheduler,
        plugins: table,
        logSink: logs,
        secrets: secrets,
        contentKeys: keys,
        now: () => now,
      );
    });

    tearDown(() async {
      await scheduler.dispose();
      await logs.dispose();
      dir.deleteSync(recursive: true);
      await world.close();
    });

    DownloadDescriptor value(GatewayResult<DownloadDescriptor> r) {
      expect(r, isA<GatewaySuccess<DownloadDescriptor>>(), reason: '$r');
      return (r as GatewaySuccess<DownloadDescriptor>).value;
    }

    GatewayError error<T>(GatewayResult<T> r) {
      expect(r, isA<GatewayFailure<T>>(), reason: '$r');
      return r.errorOrNull!;
    }

    test('an accepted descriptor stores its key before the result '
        'returns', () async {
      final id = await install();
      final d = value(await gateway.getDownload(id, 'key', bookId: _book));
      expect(d.contentKey, _gcmKey());
      expect(store.items.keys, [_bookName]);
      expect(await keys.read(_book), _gcmKey());
    });

    test('without a book id nothing is stored', () async {
      final id = await install();
      value(await gateway.getDownload(id, 'key'));
      expect(store.items, isEmpty);
    });

    test('a rejected descriptor stores nothing and keeps the stored '
        'key', () async {
      final id = await install();
      value(await gateway.getDownload(id, 'key', bookId: _book));
      for (final (call, reason) in [
        ('off', 'invalid-descriptor'),
        ('cipher', 'unsupported-cipher'),
        ('short', 'invalid-descriptor'),
      ]) {
        final e = error(
          await gateway.getDownload(await install(), call, bookId: _book),
        );
        expect(e.reason, reason);
      }
      expect(store.items.keys, [_bookName]);
      expect(await keys.read(_book), _gcmKey());
    });

    test('a new descriptor replaces the key (re-acquire)', () async {
      final id = await install();
      value(await gateway.getDownload(id, 'key', bookId: _book));
      value(await gateway.getDownload(id, 'key2', bookId: _book));
      expect(store.items.keys, [_bookName]);
      expect(await keys.read(_book), _gcmKey(_key2Bytes));
    });

    test('a plain descriptor for the book deletes a stale key', () async {
      final id = await install();
      value(await gateway.getDownload(id, 'key', bookId: _book));
      value(await gateway.getDownload(id, 'plain', bookId: _book));
      expect(store.items, isEmpty);
    });

    test('a store failure is unavailable and names no key', () async {
      final id = await install();
      store.failure = SecureStoreFailure.locked;
      final e = error(await gateway.getDownload(id, 'key', bookId: _book));
      expect(e.code, GatewayErrorCode.unavailable);
      expect(e.reason, 'secure-storage-locked');
      store.failure = SecureStoreFailure.unavailable;
      final e2 = error(await gateway.getDownload(id, 'key', bookId: _book));
      expect(e2.reason, 'secure-storage-unavailable');
      _expectNoKey('$e $e2 ${e.message} ${e2.message}');
      store.failure = null;
      expect(store.items, isEmpty);
    });

    test('an invalid book id is invalid-argument and the plugin is not '
        'called', () async {
      final id = await install();
      final e = error(await gateway.getDownload(id, 'key', bookId: 'a.b'));
      expect(e.code, GatewayErrorCode.invalidArgument);
      expect(e.reason, 'bookId');
      final seen = await gateway.search(
        id,
        const PluginSearchQuery(text: 'seen'),
      );
      expect(
        (seen as GatewaySuccess<PluginSearchPage>).value.items.single.title,
        '[]',
      );
    });

    test('a plugin that echoes the key never gets it into a log, an error '
        'or an observer event', () async {
      final id = await install();
      // Logged during the very call that returns it.
      value(await gateway.getDownload(id, 'echo', bookId: _book));
      // Logged, reported and thrown in later calls.
      await gateway.search(id, const PluginSearchQuery(text: 'log'));
      final network = error(
        await gateway.search(id, const PluginSearchQuery(text: 'network')),
      );
      expect(network.code, GatewayErrorCode.network);
      final thrown = error(
        await gateway.search(id, const PluginSearchQuery(text: 'throw')),
      );
      expect(thrown.code, GatewayErrorCode.pluginFault);
      final errors = [
        for (final e in [network, thrown]) ...[
          '$e',
          '${e.message}',
          describeGatewayError(e, pluginName: 'P').pluginMessage ?? '',
        ],
      ];
      for (final text in errors) {
        _expectNoKey(text, reason: text);
      }
      expect(network.message, contains(redactionMarker));

      expect(faults, isNotEmpty);
      for (final f in faults) {
        _expectNoKey('${f.fault} ${f.fault.message}');
      }

      final exported = await logs.export(id);
      expect(exported, isNotEmpty);
      final shown = exported
          .map((r) => '${r.message} ${r.fieldsJson}')
          .join('\n');
      _expectNoKey(shown, reason: shown);
      expect(shown, contains(redactionMarker));
      // The rows as written, not only as read back.
      final rows = await world.db
          .customSelect('SELECT * FROM plugin_logs')
          .get();
      final raw = rows.map((r) => r.data.values.join(' ')).join('\n');
      expect(raw, contains('got key'));
      _expectNoKey(raw, reason: raw);
    });

    test('the key is never passed back into a plugin call', () async {
      final id = await install();
      value(await gateway.getDownload(id, 'key', bookId: _book));
      value(await gateway.getDownload(id, 'key2', bookId: _book));
      final seen = await gateway.search(
        id,
        const PluginSearchQuery(text: 'seen'),
      );
      final title =
          (seen as GatewaySuccess<PluginSearchPage>).value.items.single.title;
      expect(title, jsonEncode(['["key"]', '["key2"]']));
    });

    test('content keys survive plugin removal (design D6)', () async {
      final id = await install();
      value(await gateway.getDownload(id, 'key', bookId: _book));
      final pluginStorage = PluginSecureStorageService(
        store: store,
        secrets: secrets,
      );
      await pluginStorage.deleteForPlugin(id);
      await scheduler.remove(id);
      table.remove(id);
      expect(await keys.read(_book), _gcmKey());
      // Deleting the book (or finishing its download) removes it.
      await keys.delete(_book);
      expect(store.items, isEmpty);
    });
  });
}

final class _FaultRecorder extends PluginCallObserver {
  _FaultRecorder(this.events);
  final List<PluginFaultEvent> events;

  @override
  void faulted(PluginFaultEvent event) => events.add(event);
}
