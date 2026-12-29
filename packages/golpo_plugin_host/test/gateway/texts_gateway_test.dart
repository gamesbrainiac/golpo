// Task 4.16 of add-plugin-runtime: `PluginGateway.searchTexts`,
// `getTextDownload` and `freshTextDownload` against real QuickJS plugins, the
// real scheduler and an injected clock and connectivity port.
@Tags(['security'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

late Directory _dir;
late PluginScheduler _scheduler;
late GatewayPluginTable _table;
late PluginGateway _gateway;
late _Sink _sink;
late InMemorySecretRegistry _secrets;
final _net = _Net();
final _started = <String, List<String>>{};
var _n = 0;
var _clock = DateTime.utc(2026, 12, 10, 12);

const _textCapabilities = {PluginCapability.texts};

final class _Net implements SyncConnectivity {
  bool online = true;

  @override
  Future<bool> isOnline() async => online;
}

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);

  List<PluginLogEntry> of(String pluginId) => [
    for (final e in entries)
      if (e.pluginId == pluginId) e,
  ];
}

final class _Observer extends PluginCallObserver {
  _Observer(this.id);
  final String id;

  @override
  void callStarted(int callId, String entryPoint) =>
      (_started[id] ??= []).add(entryPoint);
}

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// A plugin that picks its behaviour from `query.text` (searchTexts) or the
/// id (getTextDownload).
const _source = '''
function fail(code, reason, retry) {
  throw host.PluginError(code, 'plugin <b>said</b> no', { reason: reason, retryAfterSeconds: retry });
}
function fmt(f) { return { format: f, sizeBytes: 1000 }; }
function item(id, formats) {
  return { id: id, title: 'T ' + id, authors: ['A'], formats: formats || [fmt('epub')] };
}
var searchCalls = 0;
async function searchTexts(q, page) {
  searchCalls++;
  switch (q.text) {
    case 'ok': return { items: [item('a'), item('b', [fmt('epub'), fmt('txt')])], nextPage: 'p2' };
    case 'echo': return { items: [{ id: 'e', title: JSON.stringify([q, page]), authors: ['A'], formats: [fmt('txt')] }] };
    case 'drop': return { items: [
      item('keep'),
      item('mixed', [fmt('epub'), fmt('pdf')]),
      item('pdf-only', [fmt('pdf'), fmt('azw3')]),
      { id: 'priced', title: 'SECRET-TEXT', authors: ['A'], formats: [fmt('epub')], price: { amount: 1, currency: 'USD' } },
    ] };
    case 'bad': return { items: 'SECRET-TEXT' };
    case 'auth': fail('auth-required', 'cancelled');
    case 'network': fail('network', 'down');
    case 'rate': fail('rate-limited', undefined, 30);
    case 'rate-default': fail('rate-limited');
    case 'rate-once': if (searchCalls === 1) fail('rate-limited', undefined, 30);
      return { items: [item('after')] };
    case 'fault': fail('plugin-fault', 'whatever');
  }
  return { items: [] };
}
var downloadCalls = {};
function iso(ms) { return new Date(ms).toISOString(); }
async function getTextDownload(id, format) {
  downloadCalls[id] = (downloadCalls[id] || 0) + 1;
  var n = downloadCalls[id];
  var file = { url: 'https://example.org/f.' + format, sizeBytes: 100 };
  var clock = Date.UTC(2026, 11, 10, 12, 0, 0);
  switch (id) {
    case 'ok': return { file: Object.assign({ headers: { 'x-token': 'tok-secret-value-123' } }, file), format: format };
    case 'key': return { file: file, format: format, contentKey: {} };
    case 'two': return { files: [file, file], format: format };
    case 'off': return { file: { url: 'https://evil.example/f.epub', sizeBytes: 1 }, format: format };
    case 'mismatch': return { file: file, format: 'txt' };
    case 'pdf': return { file: file, format: 'pdf' };
    case 'huge': return { file: { url: file.url, sizeBytes: 100 * 1024 * 1024 + 1 }, format: format };
    case 'missing': fail('not-entitled', 'not-found');
    case 'auth': fail('auth-required');
    case 'rate': fail('rate-limited', undefined, 30);
    case 'expired': return { file: file, format: format, expiresAt: iso(clock - 3600000) };
    case 'soon': return { file: file, format: format, expiresAt: iso(clock + (n === 1 ? 30000 : 3600000)) };
    case 'later': return { file: file, format: format, expiresAt: iso(clock + 3600000) };
  }
  return { file: file, format: format };
}
''';

Future<String> _install({
  Set<PluginCapability> capabilities = _textCapabilities,
  bool enabled = true,
}) async {
  final id = 'test.texts.p${_n++}';
  final file = File('${_dir.path}/$id.js')..writeAsStringSync(_source);
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: const ['example.org'],
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: capabilities,
      allowlist: DomainAllowlist.parse(const ['example.org']),
      enabled: enabled,
    ),
  );
  return id;
}

int _calls(String id, [String? entryPoint]) => [
  for (final e in _started[id] ?? const <String>[])
    if (entryPoint == null || e == entryPoint) e,
].length;

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

T _value<T>(GatewayResult<T> r) {
  expect(r, isA<GatewaySuccess<T>>(), reason: '$r');
  return (r as GatewaySuccess<T>).value;
}

PluginTextQuery _q(String text) => PluginTextQuery(text: text);

void main() {
  late String shared;

  setUpAll(() async {
    _dir = Directory.systemTemp.createTempSync('golpo-texts-gateway-test');
    _sink = _Sink();
    _secrets = InMemorySecretRegistry();
    _table = GatewayPluginTable();
    _scheduler = PluginScheduler(
      observerFor: _Observer.new,
      logSink: _sink,
      signInFlavour: SignInFlavour.open,
    );
    _gateway = PluginGateway(
      scheduler: _scheduler,
      plugins: _table,
      logSink: _sink,
      secrets: _secrets,
      now: () => _clock,
      connectivity: _net,
    );
    shared = await _install();
  });

  tearDownAll(() async {
    await _scheduler.dispose();
    _dir.deleteSync(recursive: true);
  });

  setUp(() {
    _clock = DateTime.utc(2026, 12, 10, 12);
    _net.online = true;
  });

  group('searchTexts', () {
    test('returns the typed page and the next page token', () async {
      final page = _value(await _gateway.searchTexts(shared, _q('ok')));
      expect(page.items.map((i) => i.id), ['a', 'b']);
      expect(page.nextPage, 'p2');
      expect(page.items.last.formats.map((f) => f.format), [
        TextFormat.epub,
        TextFormat.txt,
      ]);
    });

    test('encodes query and page token as plain JSON', () async {
      final page = _value(
        await _gateway.searchTexts(
          shared,
          const PluginTextQuery(
            text: 'echo',
            author: 'Bram Stoker',
            language: 'PT-br',
          ),
          page: 'p2',
        ),
      );
      expect(jsonDecode(page.items.single.title), [
        {'text': 'echo', 'author': 'Bram Stoker', 'language': 'pt-BR'},
        'p2',
      ]);
    });

    test('a text entry refreshes through getTextDownload, sized by the '
        'offer, and a first descriptor maps the same way', () async {
      final id = await _install();
      final entry = DownloadEntry(
        id: 'e',
        kind: DownloadKind.text,
        bookId: 'b',
        pluginId: id,
        itemId: 'plain',
        title: 'Text for T',
        state: DownloadEntryState.active,
        queueOrder: 0,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        targetBookId: 'book',
        metadataJson: const TextDownloadMetadata(
          format: TextFormat.txt,
          offeredSizeBytes: 100,
        ).encode(),
      );
      final fetched = await GatewayDescriptorSource(_gateway)
          .fetch(entry, CancelToken());
      final file = (fetched as DescriptorFetched).descriptor.files.single;
      expect(file.sizeBytes, 100);
      expect(file.mimeType, 'text/plain');
      expect(file.url.host, 'example.org');
      // Metadata of another shape is refused, not guessed.
      final other = DownloadEntry(
        id: 'e2',
        kind: DownloadKind.text,
        bookId: 'b',
        pluginId: id,
        itemId: 'plain',
        title: 't',
        state: DownloadEntryState.active,
        queueOrder: 0,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      expect(
        await GatewayDescriptorSource(_gateway).fetch(other, CancelToken()),
        isA<DescriptorFetchFailed>(),
      );
      final started = await GatewayTextDescriptorPort(_gateway).fetch(
        TextDownloadChoice(
          pluginId: id,
          itemId: 'ok',
          format: TextFormat.epub,
          bookId: 'book',
          bookTitle: 'T',
        ),
        CancelToken(),
      );
      expect(
        (started as StartDescriptorFetched).descriptor.files.single.mimeType,
        'application/epub+zip',
      );
      final missing = await GatewayTextDescriptorPort(_gateway).fetch(
        TextDownloadChoice(
          pluginId: id,
          itemId: 'missing',
          format: TextFormat.epub,
          bookId: 'book',
          bookTitle: 'T',
        ),
        CancelToken(),
      );
      expect((missing as StartDescriptorFailed).code, 'not-entitled');
    });

    test('without the texts capability the plugin is never called', () async {
      final id = await _install(capabilities: {PluginCapability.search});
      final e = _error(await _gateway.searchTexts(id, _q('ok')));
      expect(e.code, GatewayErrorCode.unsupported);
      expect(e.reason, 'capability-missing');
      final d = _error(
        await _gateway.getTextDownload(id, 'ok', TextFormat.epub),
      );
      expect(d.code, GatewayErrorCode.unsupported);
      expect(_calls(id), 0);
    });

    test('a disabled, unknown or suspended plugin is not called', () async {
      final id = await _install(enabled: false);
      expect(
        _error(await _gateway.searchTexts(id, _q('ok'))).code,
        GatewayErrorCode.disabled,
      );
      expect(
        _error(await _gateway.searchTexts('nobody', _q('ok'))).code,
        GatewayErrorCode.notInstalled,
      );
      expect(_calls(id), 0);
    });

    test('bad arguments are refused before the plugin is called', () async {
      final id = await _install();
      Future<void> refused(
        Future<GatewayResult<Object?>> call,
        String argument,
      ) async {
        final e = _error(await call);
        expect(e.code, GatewayErrorCode.invalidArgument);
        expect(e.reason, argument);
      }

      await refused(_gateway.searchTexts(id, _q('')), 'query.text');
      await refused(_gateway.searchTexts(id, _q('a' * 257)), 'query.text');
      await refused(
        _gateway.searchTexts(
          id,
          const PluginTextQuery(text: 'x', author: 'a\nb'),
        ),
        'query.author',
      );
      await refused(
        _gateway.searchTexts(
          id,
          const PluginTextQuery(text: 'x', language: 'english-ish!'),
        ),
        'query.language',
      );
      await refused(_gateway.searchTexts(id, _q('x'), page: ''), 'page');
      await refused(_gateway.getTextDownload(id, '', TextFormat.epub), 'id');
      await refused(
        _gateway.getTextDownload(id, 'a b\n', TextFormat.epub),
        'id',
      );
      expect(_calls(id), 0);
    });

    test('a refused result is a plugin-fault and counts as a fault', () async {
      final id = await _install();
      final e = _error(await _gateway.searchTexts(id, _q('bad')));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'invalid-output');
      final log = _sink.of(id).single;
      expect(log.level, PluginLogLevel.error);
      expect(log.message, isNot(contains('SECRET')));
      for (var i = 1; i < pluginFaultSuspendThreshold; i++) {
        await _gateway.searchTexts(id, _q('bad'));
      }
      expect(_scheduler.suspensionOf(id), isNotNull);
      final started = _calls(id);
      expect(
        _error(await _gateway.searchTexts(id, _q('ok'))).code,
        GatewayErrorCode.suspended,
      );
      expect(_calls(id), started);
    });

    test('dropped items and formats are logged without plugin text', () async {
      final id = await _install();
      final result = await _gateway.searchTexts(id, _q('drop'));
      final page = _value(result);
      expect(page.items.map((i) => i.id), ['keep', 'mixed']);
      expect(page.items.last.formats.map((f) => f.format), [TextFormat.epub]);
      expect((result as GatewaySuccess).issueCount, greaterThanOrEqualTo(3));
      final log = _sink.of(id).single;
      expect(log.level, PluginLogLevel.warn);
      expect(log.entryPoint, 'searchTexts');
      expect(log.fromHost, isTrue);
      expect(log.message, contains('dropped or cut'));
      expect(jsonEncode(log.fields), isNot(contains('SECRET')));
    });

    test('each plugin error maps one to one', () async {
      final id = await _install();
      expect(
        _error(await _gateway.searchTexts(id, _q('auth'))).code,
        GatewayErrorCode.authRequired,
      );
      final net = _error(await _gateway.searchTexts(id, _q('network')));
      expect(net.code, GatewayErrorCode.network);
      final fault = _error(await _gateway.searchTexts(id, _q('fault')));
      expect(fault.code, GatewayErrorCode.pluginFault);
      final rate = _error(await _gateway.searchTexts(id, _q('rate')));
      expect(rate.code, GatewayErrorCode.rateLimited);
      expect(rate.retryAfterSeconds, 30);
      expect(rate.message, 'plugin <b>said</b> no');
    });
  });

  group('getTextDownload', () {
    test('returns the descriptor for the requested format', () async {
      final d = _value(
        await _gateway.getTextDownload(shared, 'plain', TextFormat.mobi),
      );
      expect(d.format, TextFormat.mobi);
      expect(d.file.url.toString(), 'https://example.org/f.mobi');
      expect(d.file.sizeBytes, 100);
      expect(d.expiresAt, isNull);
    });

    test('registers header values with the secret registry', () async {
      final id = await _install();
      final d = _value(
        await _gateway.getTextDownload(id, 'ok', TextFormat.epub),
      );
      expect(d.file.headers['x-token'], 'tok-secret-value-123');
      final out = SecretRedactor(_secrets).redact(
        PluginLogEntry(
          pluginId: id,
          time: _clock,
          level: PluginLogLevel.info,
          message: 'value=tok-secret-value-123 end',
        ),
      );
      expect(out.message, 'value=$redactionMarker end');
    });

    test('a format the text lacks is not-entitled, not-found', () async {
      final e = _error(
        await _gateway.getTextDownload(shared, 'missing', TextFormat.txt),
      );
      expect(e.code, GatewayErrorCode.notEntitled);
      expect(e.reason, 'not-found');
      expect(
        _error(await _gateway.getTextDownload(shared, 'auth', TextFormat.txt))
            .code,
        GatewayErrorCode.authRequired,
      );
    });

    test('invalid descriptors are invalid-descriptor faults', () async {
      for (final id in ['key', 'two', 'off', 'mismatch', 'pdf', 'huge']) {
        final plugin = await _install();
        final e = _error(
          await _gateway.getTextDownload(plugin, id, TextFormat.epub),
        );
        expect(e.code, GatewayErrorCode.pluginFault, reason: id);
        expect(e.reason, 'invalid-descriptor', reason: id);
        final log = _sink.of(plugin).single;
        expect(log.level, PluginLogLevel.error, reason: id);
        expect(log.message, contains('invalid-descriptor'), reason: id);
      }
    });
  });

  group('rate-limit back-off', () {
    test('fails fast with the remaining wait, per entry point', () async {
      final id = await _install();
      final first = _error(await _gateway.searchTexts(id, _q('rate')));
      expect(first.retryAfterSeconds, 30);
      expect(_calls(id, 'searchTexts'), 1);

      _clock = _clock.add(const Duration(seconds: 10));
      final blocked = _error(await _gateway.searchTexts(id, _q('ok')));
      expect(blocked.code, GatewayErrorCode.rateLimited);
      expect(blocked.retryAfterSeconds, 20);
      expect(blocked.entryPoint, 'searchTexts');
      expect(_calls(id, 'searchTexts'), 1, reason: 'plugin not called');

      // getTextDownload stays callable.
      _value(await _gateway.getTextDownload(id, 'plain', TextFormat.epub));

      // 29.5 seconds in: still shut, one second left (rounded up).
      _clock = _clock.add(const Duration(milliseconds: 19500));
      expect(
        _error(await _gateway.searchTexts(id, _q('ok'))).retryAfterSeconds,
        1,
      );
      expect(_calls(id, 'searchTexts'), 1);

      // Exactly at the deadline the plugin is called again.
      _clock = DateTime.utc(2026, 12, 10, 12, 0, 30);
      _value(await _gateway.searchTexts(id, _q('ok')));
      expect(_calls(id, 'searchTexts'), 2);
      // And the entry is cleared.
      _value(await _gateway.searchTexts(id, _q('ok')));
    });

    test('download rate limits do not shut search', () async {
      final id = await _install();
      final e = _error(
        await _gateway.getTextDownload(id, 'rate', TextFormat.epub),
      );
      expect(e.retryAfterSeconds, 30);
      expect(
        _error(await _gateway.getTextDownload(id, 'plain', TextFormat.epub))
            .code,
        GatewayErrorCode.rateLimited,
      );
      _value(await _gateway.searchTexts(id, _q('ok')));
    });

    test('state is per plugin', () async {
      final a = await _install();
      final b = await _install();
      await _gateway.searchTexts(a, _q('rate'));
      _value(await _gateway.searchTexts(b, _q('ok')));
    });

    test('a plugin that gave no wait gets the default', () async {
      final id = await _install();
      final first = _error(await _gateway.searchTexts(id, _q('rate-default')));
      expect(first.retryAfterSeconds, isNull);
      _clock = _clock.add(gatewayDefaultBackoff - const Duration(seconds: 5));
      expect(
        _error(await _gateway.searchTexts(id, _q('ok'))).retryAfterSeconds,
        5,
      );
      _clock = _clock.add(const Duration(seconds: 5));
      _value(await _gateway.searchTexts(id, _q('ok')));
    });

    test('a success after the time passes clears it', () async {
      final id = await _install();
      await _gateway.searchTexts(id, _q('rate-once'));
      _clock = _clock.add(const Duration(seconds: 31));
      _value(await _gateway.searchTexts(id, _q('rate-once')));
      // Cleared: the next call goes straight through even at the same time.
      _value(await _gateway.searchTexts(id, _q('ok')));
    });

    test('capability and argument checks come before the back-off', () async {
      final id = await _install();
      await _gateway.searchTexts(id, _q('rate'));
      expect(
        _error(await _gateway.searchTexts(id, _q(''))).code,
        GatewayErrorCode.invalidArgument,
      );
    });
  });

  group('offline', () {
    test('both methods answer network/offline without a plugin call', () async {
      final id = await _install();
      _net.online = false;
      final s = _error(await _gateway.searchTexts(id, _q('ok')));
      expect(s.code, GatewayErrorCode.network);
      expect(s.reason, 'offline');
      final d = _error(
        await _gateway.getTextDownload(id, 'plain', TextFormat.epub),
      );
      expect(d.code, GatewayErrorCode.network);
      expect(d.reason, 'offline');
      expect(_calls(id), 0);
      _net.online = true;
      _value(await _gateway.searchTexts(id, _q('ok')));
    });

    test('the gate and argument checks still come first', () async {
      final id = await _install(capabilities: {PluginCapability.search});
      _net.online = false;
      expect(
        _error(await _gateway.searchTexts(id, _q('ok'))).code,
        GatewayErrorCode.unsupported,
      );
    });
  });

  group('freshTextDownload', () {
    Future<TextDownloadDescriptor> fetch(String plugin, String id) async =>
        _value(await _gateway.getTextDownload(plugin, id, TextFormat.epub));

    test('returns the current descriptor when it is fresh', () async {
      final id = await _install();
      final current = await fetch(id, 'later');
      final before = _calls(id);
      final result = await _gateway.freshTextDownload(
        id,
        'later',
        TextFormat.epub,
        current: current,
      );
      expect(_value(result), same(current));
      expect(_calls(id), before);
      // No expiry never refreshes.
      final plain = await fetch(id, 'plain');
      expect(
        _value(
          await _gateway.freshTextDownload(
            id,
            'plain',
            TextFormat.epub,
            current: plain,
          ),
        ),
        same(plain),
      );
    });

    test('refreshes within the 60 second margin, not before', () async {
      final id = await _install();
      final current = await fetch(id, 'soon'); // expires in 30 s
      expect(current.needsRefresh(_clock), isTrue);
      final fresh = _value(
        await _gateway.freshTextDownload(
          id,
          'soon',
          TextFormat.epub,
          current: current,
        ),
      );
      expect(fresh, isNot(same(current)));
      expect(fresh.expiresAt, DateTime.utc(2026, 12, 10, 13));
      expect(_calls(id, 'getTextDownload'), 2);

      // Just over 60 seconds left: still usable; 60 seconds left: refresh.
      _clock = DateTime.utc(2026, 12, 10, 12, 58, 59, 999);
      expect(fresh.needsRefresh(_clock), isFalse);
      _clock = DateTime.utc(2026, 12, 10, 12, 59);
      expect(fresh.needsRefresh(_clock), isTrue);
    });

    test('a plugin that always answers expired is asked 3 times', () async {
      final id = await _install();
      final current = await fetch(id, 'expired');
      final before = _calls(id, 'getTextDownload');
      final e = _error(
        await _gateway.freshTextDownload(
          id,
          'expired',
          TextFormat.epub,
          current: current,
        ),
      );
      expect(e.code, GatewayErrorCode.unavailable);
      expect(e.reason, 'descriptor-expired');
      expect(
        _calls(id, 'getTextDownload') - before,
        maxTextDescriptorRefreshAttempts,
      );
      expect(_scheduler.suspensionOf(id), isNull, reason: 'not a fault');
    });

    test('a descriptor of another format is replaced', () async {
      final id = await _install();
      final txt = _value(
        await _gateway.getTextDownload(id, 'plain', TextFormat.txt),
      );
      final result = _value(
        await _gateway.freshTextDownload(
          id,
          'plain',
          TextFormat.epub,
          current: txt,
        ),
      );
      expect(result.format, TextFormat.epub);
    });

    test('failures of the refresh are returned as they are', () async {
      final id = await _install();
      final current = await fetch(id, 'expired');
      _net.online = false;
      final e = _error(
        await _gateway.freshTextDownload(
          id,
          'expired',
          TextFormat.epub,
          current: current,
        ),
      );
      expect(e.code, GatewayErrorCode.network);
      expect(e.reason, 'offline');
    });
  });
}
