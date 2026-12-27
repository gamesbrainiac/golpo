// `PluginGateway` (task 4.4 of add-plugin-runtime): typed, capability-gated
// entry points over the real scheduler and real QuickJS plugins. One plugin
// runtime serves every test that cannot fault; each test that makes a plugin
// fault gets its own plugin (faults count toward suspension per plugin).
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
final _started = <String, List<String>>{};
var _n = 0;

const _allCapabilities = {
  PluginCapability.search,
  PluginCapability.source,
  PluginCapability.account,
  PluginCapability.metadata,
  PluginCapability.progressSync,
};

final _now = DateTime.utc(2026, 12, 10, 12);
final _keyB64 = base64Encode(List.filled(16, 1));
final _ivB64 = base64Encode(List.filled(16, 2));

/// A plugin whose behaviour the test picks through its arguments: `search`
/// by `query.text`, `getDetails` and `getDownload` by id, `lookupMetadata` by
/// title, `pushProgress` by the first book id, `pullProgress` by the year of
/// `since`, and the account entry points by call number.
String get _bundleSource =>
    '''
function item(id, title) {
  return { id: id, title: title || ('T ' + id), authors: ['A'], availability: 'free' };
}
function fail(code, reason, retry) {
  throw host.PluginError(code, 'plugin <b>said</b> no', { reason: reason, retryAfterSeconds: retry });
}
var accountCalls = 0;
var signInCalls = 0;
async function search(q, page) {
  switch (q.text) {
    case 'ok': return { items: [item('a'), item('b')], nextPage: 'p2' };
    case 'echo': return { items: [item('e', JSON.stringify([q, page]))] };
    case 'drop': return { items: [
      item('a'),
      { id: 'no-title', authors: ['A'], availability: 'free' },
      { id: 'priced', title: 'SECRET-TEXT', authors: ['A'], availability: { price: { amount: 9.99, currency: 'USD' } } },
    ] };
    case 'bad': return { items: 'SECRET-TEXT' };
    case 'auth': fail('auth-required', 'cancelled');
    case 'entitled': fail('not-entitled', 'not-found');
    case 'rate': fail('rate-limited', undefined, 60);
    case 'network': fail('network', 'offline');
    case 'faultcode': fail('plugin-fault', 'whatever');
    case 'throw': throw 'oops';
    case 'hang': await new Promise(function () {}); return null;
  }
  return { items: [] };
}
async function getDetails(id) {
  switch (id) {
    case 'ok': return { id: 'ok', title: 'T', authors: ['A'], availability: 'free',
      description: 'd', sampleUrl: 'https://example.org/s.mp3', sizeBytes: 5, acquireMethods: ['free', 'credit'] };
    case 'sample': return { id: 'sample', title: 'T', authors: ['A'], availability: 'free',
      sampleUrl: 'https://evil.example/s.mp3', sizeBytes: -1 };
    case 'mismatch': return { id: 'other', title: 'T', authors: ['A'], availability: 'free' };
    case 'gone': fail('not-entitled', 'not-found');
  }
  return null;
}
async function getAccount() {
  accountCalls++;
  if (accountCalls === 1) return { signedIn: true, displayName: 'Ann', creditBalance: 3, ownedCount: 7 };
  if (accountCalls === 2) fail('auth-required');
  return { signedIn: 'yes' };
}
async function signIn() {
  signInCalls++;
  if (signInCalls === 1) return;
  if (signInCalls === 2) return { signedIn: true, displayName: 'Ann' };
  if (signInCalls === 3) fail('auth-required', 'cancelled');
  return { signedIn: 'yes' };
}
async function signOut() { return 'ignored'; }
async function acquire() { return { status: 'owned' }; }
async function getDownload(id) {
  var file = { url: 'https://example.org/f1.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' };
  switch (id) {
    case 'ok': return { files: [file] };
    case 'key': return {
      files: [Object.assign({ headers: { 'x-token': 'tok-secret-value-123' } }, file)],
      contentKey: { scheme: 'aes-128-ctr', key: '$_keyB64', iv: '$_ivB64' } };
    case 'off': return { files: [{ url: 'https://evil.example/f.mp3', sizeBytes: 1, mimeType: 'audio/mpeg' }] };
    case 'cipher': return { files: [file], contentKey: { scheme: 'plugin-js', key: '$_keyB64', iv: '$_ivB64' } };
    case 'owned': fail('not-entitled');
  }
  return null;
}
async function lookupMetadata(q) {
  var cand = function (i) {
    return { id: 'c' + i, title: 'T' + i, authors: ['A'], availability: 'free', confidence: 1 - i / 100 };
  };
  if (q.title === 'echo') {
    var c = cand(1);
    c.title = JSON.stringify(q);
    return [c];
  }
  if (q.title === 'many') {
    var all = [];
    for (var i = 0; i < 12; i++) all.push(cand(i));
    return all;
  }
  if (q.title === 'bad') return { not: 'a list' };
  fail('network', 'offline');
}
async function pushProgress(entries) {
  var id = entries[0].bookId;
  if (id === 'shape') {
    if (JSON.stringify(entries[0]) !== '{"bookId":"shape","positionSeconds":12.5,"finished":false,"updatedAt":"2026-12-01T00:00:00.000Z"}') throw new Error('shape');
    return { accepted: 1 };
  }
  if (id === 'over') return { accepted: 99 };
  if (id === 'rate') fail('rate-limited', undefined, 30);
  return { accepted: entries.length };
}
async function pullProgress(since) {
  if (since === '2001-01-01T00:00:00.000Z') return [
    { bookId: 'a', positionSeconds: 10, finished: false, updatedAt: '2026-12-01T00:00:00Z' },
    { bookId: 'future', positionSeconds: 10, finished: false, updatedAt: '2030-01-01T00:00:00Z' },
  ];
  if (since === null) return [];
  if (since === '2002-01-01T00:00:00.000Z') return 'nope';
  fail('auth-required');
}
''';

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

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

/// Installs a plugin running [source] and returns its id.
Future<String> _install({
  String? source,
  Set<PluginCapability> capabilities = _allCapabilities,
  bool enabled = true,
  List<String> network = const ['example.org'],
}) async {
  final id = 'test.gateway.p${_n++}';
  final text = source ?? _bundleSource;
  final file = File('${_dir.path}/$id.js')..writeAsStringSync(text);
  await _scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: _sha(file.readAsBytesSync()),
      networkDomains: network,
    ),
  );
  _table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: capabilities,
      allowlist: DomainAllowlist.parse(network),
      enabled: enabled,
    ),
  );
  return id;
}

int _calls(String id) => _started[id]?.length ?? 0;

const _ok = PluginSearchQuery(text: 'ok');

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

T _value<T>(GatewayResult<T> r) {
  expect(r, isA<GatewaySuccess<T>>(), reason: '$r');
  return (r as GatewaySuccess<T>).value;
}

void main() {
  late String shared;

  setUpAll(() async {
    _dir = Directory.systemTemp.createTempSync('golpo-gateway-test');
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
      now: () => _now,
    );
    shared = await _install();
  });

  tearDownAll(() async {
    await _scheduler.dispose();
    _dir.deleteSync(recursive: true);
  });

  group('search', () {
    test('returns the typed page and the next page token', () async {
      final page = _value(await _gateway.search(shared, _ok));
      expect(page.items.map((i) => i.id), ['a', 'b']);
      expect(page.nextPage, 'p2');
    });

    test('encodes the query and page token as plain JSON', () async {
      final page = _value(
        await _gateway.search(
          shared,
          const PluginSearchQuery(
            text: 'echo',
            author: 'Bram Stoker',
            narrator: 'Ann',
          ),
          page: 'p2',
        ),
      );
      expect(
        page.items.single.title,
        jsonEncode([
          {'text': 'echo', 'author': 'Bram Stoker', 'narrator': 'Ann'},
          'p2',
        ]),
      );
      final first = _value(
        await _gateway.search(shared, const PluginSearchQuery(text: 'echo')),
      );
      expect(
        first.items.single.title,
        jsonEncode([
          {'text': 'echo'},
          null,
        ]),
      );
    });

    test(
      'logs one bounded summary for dropped items, never plugin text',
      () async {
        _sink.entries.clear();
        final result = await _gateway.search(
          shared,
          const PluginSearchQuery(text: 'drop'),
        );
        expect(_value(result).items.map((i) => i.id), ['a']);
        expect((result as GatewaySuccess).issueCount, 2);
        final logs = _sink.of(shared);
        expect(logs, hasLength(1));
        final log = logs.single;
        expect(log.level, PluginLogLevel.warn);
        expect(log.fromHost, isTrue);
        expect(log.entryPoint, 'search');
        final fields = log.fields!;
        expect(fields['total'], 2);
        expect(fields['omitted'], 0);
        expect(fields['byReason'], isA<Map<String, int>>());
        expect(
          (fields['first']! as List).first,
          startsWith('item-dropped items['),
        );
        expect(jsonEncode(log.fields) + log.message, isNot(contains('SECRET')));
      },
    );

    test(
      'a result the contract refuses is a plugin-fault and is logged',
      () async {
        final id = await _install();
        final result = await _gateway.search(
          id,
          const PluginSearchQuery(text: 'bad'),
        );
        final error = _error(result);
        expect(error.code, GatewayErrorCode.pluginFault);
        expect(error.reason, 'invalid-output');
        expect(error.pluginSuspended, isFalse);
        final log = _sink.of(id).single;
        expect(log.level, PluginLogLevel.error);
        expect(log.message, contains('invalid-output'));
        expect(log.message, isNot(contains('SECRET')));
      },
    );

    test('refused results count toward suspension', () async {
      final id = await _install();
      for (var i = 0; i < pluginFaultSuspendThreshold; i++) {
        final error = _error(
          await _gateway.search(id, const PluginSearchQuery(text: 'bad')),
        );
        expect(error.code, GatewayErrorCode.pluginFault);
        expect(
          error.pluginSuspended,
          i == pluginFaultSuspendThreshold - 1,
          reason: 'call $i',
        );
      }
      expect(_scheduler.suspensionOf(id), isNotNull);
      final started = _calls(id);
      final error = _error(await _gateway.search(id, _ok));
      expect(error.code, GatewayErrorCode.suspended);
      expect(error.reason, 'repeated-faults');
      expect(error.pluginSuspended, isTrue);
      expect(_calls(id), started, reason: 'a suspended plugin is not called');
    });

    test('argument validation refuses before calling the plugin', () async {
      final id = await _install();
      Future<void> refused(
        PluginSearchQuery q, {
        String? page,
        required String argument,
      }) async {
        final error = _error(await _gateway.search(id, q, page: page));
        expect(error.code, GatewayErrorCode.invalidArgument);
        expect(error.reason, argument);
      }

      await refused(const PluginSearchQuery(text: ''), argument: 'query.text');
      await refused(
        const PluginSearchQuery(text: '  '),
        argument: 'query.text',
      );
      await refused(
        PluginSearchQuery(text: 'x' * (maxGatewayQueryChars + 1)),
        argument: 'query.text',
      );
      await refused(
        const PluginSearchQuery(text: 'a\u0000b'),
        argument: 'query.text',
      );
      await refused(
        const PluginSearchQuery(text: 'a', author: ''),
        argument: 'query.author',
      );
      await refused(
        PluginSearchQuery(text: 'a', narrator: 'n' * 300),
        argument: 'query.narrator',
      );
      await refused(_ok, page: '', argument: 'page');
      await refused(_ok, page: 'p' * 600, argument: 'page');
      await refused(_ok, page: 'a\nb', argument: 'page');
      expect(_calls(id), 0);
    });
  });

  group('capability gating', () {
    test('a plugin without the capability is not called', () async {
      final id = await _install(capabilities: {PluginCapability.search});
      for (final result in <GatewayResult<Object?>>[
        await _gateway.getDownload(id, 'ok'),
        await _gateway.getAccount(id),
        await _gateway.signIn(id),
        await _gateway.signOut(id),
        await _gateway.lookupMetadata(
          id,
          const PluginMetadataQuery(title: 'echo'),
        ),
        await _gateway.pushProgress(id, [_entry('a')]),
        await _gateway.pullProgress(id, null),
      ]) {
        final error = _error(result);
        expect(error.code, GatewayErrorCode.unsupported, reason: '$error');
        expect(error.reason, 'capability-missing');
      }
      expect(_calls(id), 0);
      // Even an empty push is refused, not silently accepted.
      expect(
        _error(await _gateway.pushProgress(id, const [])).code,
        GatewayErrorCode.unsupported,
      );
      // What it does declare works.
      expect(_value(await _gateway.search(id, _ok)).items, hasLength(2));
    });

    test(
      'search needs the search capability for both its entry points',
      () async {
        final id = await _install(capabilities: {PluginCapability.source});
        expect(
          _error(await _gateway.search(id, _ok)).code,
          GatewayErrorCode.unsupported,
        );
        expect(
          _error(await _gateway.getDetails(id, 'ok')).code,
          GatewayErrorCode.unsupported,
        );
        expect(_calls(id), 0);
      },
    );

    test('a disabled plugin is not called', () async {
      final id = await _install(enabled: false);
      final error = _error(await _gateway.search(id, _ok));
      expect(error.code, GatewayErrorCode.disabled);
      expect(_calls(id), 0);
    });

    test('an unknown plugin is not installed', () async {
      final error = _error(await _gateway.search('test.gateway.nope', _ok));
      expect(error.code, GatewayErrorCode.notInstalled);
      expect(error.pluginId, 'test.gateway.nope');
    });

    test('a plugin the scheduler no longer has is not installed', () async {
      final id = await _install();
      await _scheduler.remove(id);
      expect(
        _error(await _gateway.search(id, _ok)).code,
        GatewayErrorCode.notInstalled,
      );
    });

    test(
      'a declared entry point the bundle lacks is a missing-entry-point fault',
      () async {
        final id = await _install(
          source:
              'async function search() { return { items: [] }; }\n'
              'async function getDetails() { return null; }',
          capabilities: {PluginCapability.search, PluginCapability.source},
        );
        final error = _error(await _gateway.getDownload(id, 'ok'));
        expect(error.code, GatewayErrorCode.pluginFault);
        expect(error.reason, 'missing-entry-point');
      },
    );

    test('changes to the directory apply to the next call', () async {
      final id = await _install();
      expect(_value(await _gateway.search(id, _ok)).items, isNotEmpty);
      _table.put(
        GatewayPlugin(
          pluginId: id,
          capabilities: const {PluginCapability.source},
          allowlist: DomainAllowlist.parse(const ['example.org']),
        ),
      );
      expect(
        _error(await _gateway.search(id, _ok)).code,
        GatewayErrorCode.unsupported,
      );
    });
  });

  group('plugin-reported errors map one to one', () {
    Future<GatewayError> searchError(String text) async =>
        _error(await _gateway.search(shared, PluginSearchQuery(text: text)));

    test('auth-required', () async {
      final e = await searchError('auth');
      expect(e.code, GatewayErrorCode.authRequired);
      expect(e.code.wireName, 'auth-required');
      expect(e.reason, 'cancelled');
      expect(e.message, 'plugin <b>said</b> no');
      expect(e.code.isTaxonomy, isTrue);
    });

    test('not-entitled with reason not-found', () async {
      final e = await searchError('entitled');
      expect(e.code, GatewayErrorCode.notEntitled);
      expect(e.reason, 'not-found');
    });

    test('rate-limited carries the retry delay', () async {
      // Its own plugin: a rate-limited answer shuts the entry point (4.9).
      final e = _error(
        await _gateway.search(
          await _install(),
          const PluginSearchQuery(text: 'rate'),
        ),
      );
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.retryAfterSeconds, 60);
    });

    test('network (a plugin-made one has no reason)', () async {
      final e = await searchError('network');
      expect(e.code, GatewayErrorCode.network);
      expect(e.reason, isNull);
    });

    test('a plugin-fault code and a thrown string are faults', () async {
      final a = _error(
        await _gateway.search(
          await _install(),
          const PluginSearchQuery(text: 'faultcode'),
        ),
      );
      expect(a.code, GatewayErrorCode.pluginFault);
      expect(a.reason, 'exception');
      final b = _error(
        await _gateway.search(
          await _install(),
          const PluginSearchQuery(text: 'throw'),
        ),
      );
      expect(b.code, GatewayErrorCode.pluginFault);
      expect(b.reason, 'exception');
      expect(b.message, isNull);
    });

    test('reported errors are not faults and never suspend', () async {
      final id = await _install();
      for (var i = 0; i < pluginFaultSuspendThreshold + 2; i++) {
        final e = _error(
          await _gateway.search(id, const PluginSearchQuery(text: 'auth')),
        );
        expect(e.pluginSuspended, isFalse);
      }
      expect(_scheduler.suspensionOf(id), isNull);
    });

    test('a call that can never settle is a timeout fault', () async {
      final e = _error(
        await _gateway.search(
          await _install(),
          const PluginSearchQuery(text: 'hang'),
        ),
      );
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'timeout');
    });

    test('a cancelled call reports cancelled', () async {
      final id = await _install();
      final cancellation = CallCancellation();
      final future = _gateway.search(
        id,
        const PluginSearchQuery(text: 'hang'),
        cancellation: cancellation,
      );
      cancellation.cancel();
      expect(_error(await future).code, GatewayErrorCode.cancelled);
      final already = CallCancellation()..cancel();
      expect(
        _error(await _gateway.search(id, _ok, cancellation: already)).code,
        GatewayErrorCode.cancelled,
      );
    });

    test('a suspended plugin reports why', () async {
      final id = await _install();
      await _scheduler.suspend(id, SuspensionReason.unexplainedCreditDrop);
      final e = _error(await _gateway.search(id, _ok));
      expect(e.code, GatewayErrorCode.suspended);
      expect(e.reason, 'unexplained-credit-drop');
      expect(e.pluginSuspended, isTrue);
      expect(e.suspensionReason, SuspensionReason.unexplainedCreditDrop);
    });

    test('the failure mapping covers every runtime failure', () {
      GatewayError map(PluginRuntimeException e) =>
          PluginGateway.failureOf('p', 'search', e, _scheduler);
      expect(
        map(
          const PluginRateLimited(
            RateLimitReason.queueFull,
            retryAfterSeconds: 1,
          ),
        ),
        isA<GatewayError>()
            .having((e) => e.code, 'code', GatewayErrorCode.rateLimited)
            .having((e) => e.reason, 'reason', 'queue-full')
            .having((e) => e.retryAfterSeconds, 'retry', 1),
      );
      expect(map(const PluginReplaced('p')).code, GatewayErrorCode.unavailable);
      expect(
        map(const PluginRuntimeDisposed()).code,
        GatewayErrorCode.unavailable,
      );
      expect(map(const PluginCallCancelled()).code, GatewayErrorCode.cancelled);
      expect(
        map(const PluginNotInstalled('p')).code,
        GatewayErrorCode.notInstalled,
      );
      expect(
        map(const PluginSuspended(SuspensionReason.repeatedFaults)).code,
        GatewayErrorCode.suspended,
      );
      expect(
        map(const PluginFault(PluginFaultReason.cpuLimit)).reason,
        'cpu-limit',
      );
    });
  });

  group('getDetails', () {
    test('returns the typed details and passes the id', () async {
      final d = _value(await _gateway.getDetails(shared, 'ok'));
      expect(d.id, 'ok');
      expect(d.description, 'd');
      expect(d.sizeBytes, 5);
      expect(d.sampleUrl, Uri.parse('https://example.org/s.mp3'));
      expect(d.acquireMethods, [AcquireMethod.free, AcquireMethod.credit]);
    });

    test('drops an invalid sample and size and logs the drop', () async {
      _sink.entries.clear();
      final result = await _gateway.getDetails(shared, 'sample');
      final d = _value(result);
      expect(d.sampleUrl, isNull);
      expect(d.sizeBytes, isNull);
      expect((result as GatewaySuccess).issueCount, 2);
      expect(_sink.of(shared).single.fields!['first'], hasLength(2));
    });

    test('an unknown id is not-entitled not-found', () async {
      final e = _error(await _gateway.getDetails(shared, 'gone'));
      expect(e.code, GatewayErrorCode.notEntitled);
      expect(e.reason, 'not-found');
    });

    test('details for another id are refused', () async {
      final id = await _install();
      final e = _error(await _gateway.getDetails(id, 'mismatch'));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'invalid-output');
    });

    test('the id is validated', () async {
      for (final bad in ['', ' x', 'a\nb', 'x' * 300]) {
        final e = _error(await _gateway.getDetails(shared, bad));
        expect(e.code, GatewayErrorCode.invalidArgument);
        expect(e.reason, 'id');
      }
    });
  });

  group('account', () {
    late String account;

    setUpAll(() async => account = await _install());

    test('getAccount, in the order the plugin scripts it', () async {
      final summary = _value(await _gateway.getAccount(account));
      expect(summary.signedIn, isTrue);
      expect(summary.displayName, 'Ann');
      expect(summary.creditBalance, 3);
      expect(summary.ownedCount, 7);
      // Expired session.
      expect(
        _error(await _gateway.getAccount(account)).code,
        GatewayErrorCode.authRequired,
      );
      // Invalid summary: refused as a fault.
      final bad = _error(await _gateway.getAccount(account));
      expect(bad.code, GatewayErrorCode.pluginFault);
      expect(bad.reason, 'invalid-output');
    });

    test(
      'signIn: nothing, a summary, a cancelled sheet, a bad summary',
      () async {
        expect(_value(await _gateway.signIn(account)), isNull);
        expect(_value(await _gateway.signIn(account))!.displayName, 'Ann');
        final cancelled = _error(await _gateway.signIn(account));
        expect(cancelled.code, GatewayErrorCode.authRequired);
        expect(cancelled.reason, 'cancelled');
        final bad = _error(await _gateway.signIn(account));
        expect(bad.code, GatewayErrorCode.pluginFault);
        expect(bad.reason, 'invalid-output');
      },
    );

    test('signOut succeeds and ignores what the plugin resolves to', () async {
      expect(await _gateway.signOut(account), isA<GatewaySuccess<void>>());
    });
  });

  group('getDownload', () {
    test('returns the validated descriptor', () async {
      final d = _value(await _gateway.getDownload(shared, 'ok'));
      expect(d.files.single.url, Uri.parse('https://example.org/f1.mp3'));
      expect(d.contentKey, isNull);
    });

    test(
      'registers key, IV and header values with the secret registry',
      () async {
        final id = await _install();
        final d = _value(await _gateway.getDownload(id, 'key'));
        expect(d.contentKey!.key, hasLength(16));
        final redactor = SecretRedactor(_secrets);
        PluginLogEntry entry(String text) => PluginLogEntry(
          pluginId: id,
          time: _now,
          level: PluginLogLevel.info,
          message: text,
        );
        final hexKey = hexOf(List.filled(16, 1));
        final hexIv = hexOf(List.filled(16, 2));
        for (final secret in [hexKey, hexIv, _keyB64, 'tok-secret-value-123']) {
          final out = redactor.redact(entry('value=$secret end'));
          expect(out.message, 'value=$redactionMarker end', reason: secret);
        }
        // Another plugin's log is untouched.
        final other = redactor.redact(
          PluginLogEntry(
            pluginId: 'someone.else',
            time: _now,
            level: PluginLogLevel.info,
            message: hexKey,
          ),
        );
        expect(other.message, hexKey);
      },
    );

    test(
      'an off-allowlist file is invalid-descriptor and counts as a fault',
      () async {
        final id = await _install();
        final e = _error(await _gateway.getDownload(id, 'off'));
        expect(e.code, GatewayErrorCode.pluginFault);
        expect(e.reason, 'invalid-descriptor');
        expect(_sink.of(id).single.message, contains('invalid-descriptor'));
      },
    );

    test('a custom cipher is unsupported-cipher', () async {
      final e = _error(await _gateway.getDownload(await _install(), 'cipher'));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'unsupported-cipher');
    });

    test('not owned is not-entitled', () async {
      expect(
        _error(await _gateway.getDownload(shared, 'owned')).code,
        GatewayErrorCode.notEntitled,
      );
    });
  });

  group('lookupMetadata', () {
    test('encodes the query and returns candidates', () async {
      final r = _value(
        await _gateway.lookupMetadata(
          shared,
          const PluginMetadataQuery(
            title: 'echo',
            authors: ['Bram Stoker'],
            isbn: '978-0-14-143984-1',
            asin: 'B000FC0PDA',
          ),
        ),
      );
      expect(
        r.single.details.item.title,
        jsonEncode({
          'title': 'echo',
          'authors': ['Bram Stoker'],
          'isbn': '9780141439841',
          'asin': 'B000FC0PDA',
        }),
      );
    });

    test('keeps the first 10 candidates and logs the truncation', () async {
      _sink.entries.clear();
      final r = _value(
        await _gateway.lookupMetadata(
          shared,
          const PluginMetadataQuery(title: 'many'),
        ),
      );
      expect(r, hasLength(10));
      expect(_sink.of(shared).single.message, contains('dropped or cut'));
    });

    test('a non-list result is refused; plugin errors map', () async {
      final bad = _error(
        await _gateway.lookupMetadata(
          await _install(),
          const PluginMetadataQuery(title: 'bad'),
        ),
      );
      expect(bad.reason, 'invalid-output');
      expect(
        _error(
          await _gateway.lookupMetadata(
            shared,
            const PluginMetadataQuery(title: 'other'),
          ),
        ).code,
        GatewayErrorCode.network,
      );
    });

    test('the query is validated', () async {
      Future<void> refused(PluginMetadataQuery q, String argument) async {
        final e = _error(await _gateway.lookupMetadata(shared, q));
        expect(e.code, GatewayErrorCode.invalidArgument);
        expect(e.reason, argument);
      }

      await refused(const PluginMetadataQuery(title: ''), 'query.title');
      await refused(PluginMetadataQuery(title: 't' * 301), 'query.title');
      await refused(
        const PluginMetadataQuery(title: 't', authors: ['']),
        'query.authors',
      );
      await refused(
        PluginMetadataQuery(title: 't', authors: List.filled(21, 'a')),
        'query.authors',
      );
      await refused(
        const PluginMetadataQuery(title: 't', isbn: '12345'),
        'query.isbn',
      );
      await refused(
        const PluginMetadataQuery(title: 't', asin: 'short'),
        'query.asin',
      );
    });
  });

  group('progress sync', () {
    test(
      'pushProgress encodes entries and returns the accepted count',
      () async {
        final r = _value(
          await _gateway.pushProgress(shared, [
            PluginProgressEntry(
              bookId: 'shape',
              positionSeconds: 12.5,
              finished: false,
              updatedAt: DateTime.utc(2026, 12),
            ),
          ]),
        );
        expect(r.accepted, 1);
        expect(
          _value(
            await _gateway.pushProgress(shared, [_entry('x'), _entry('y')]),
          ).accepted,
          2,
        );
      },
    );

    test('an empty push succeeds without calling the plugin', () async {
      final id = await _install();
      expect(_value(await _gateway.pushProgress(id, const [])).accepted, 0);
      expect(_calls(id), 0);
    });

    test('accepting more than was pushed is refused', () async {
      final e = _error(
        await _gateway.pushProgress(await _install(), [_entry('over')]),
      );
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'invalid-output');
    });

    test('rate-limited maps with its delay', () async {
      final e = _error(
        await _gateway.pushProgress(await _install(), [_entry('rate')]),
      );
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.retryAfterSeconds, 30);
    });

    test('outgoing entries are validated', () async {
      Future<void> refused(
        List<PluginProgressEntry> entries,
        String arg,
      ) async {
        final e = _error(await _gateway.pushProgress(shared, entries));
        expect(e.code, GatewayErrorCode.invalidArgument);
        expect(e.reason, arg);
      }

      await refused([_entry('a'), _entry('a')], 'entries.bookId');
      await refused([_entry('')], 'entries.bookId');
      await refused([_entry('a', position: -1)], 'entries.positionSeconds');
      await refused([
        _entry('a', position: double.nan),
      ], 'entries.positionSeconds');
      await refused([
        _entry('a', position: double.infinity),
      ], 'entries.positionSeconds');
      await refused([for (var i = 0; i < 1001; i++) _entry('b$i')], 'entries');
    });

    test('pullProgress passes since and drops future entries by the injected clock', () async {
      _sink.entries.clear();
      final result = await _gateway.pullProgress(shared, DateTime.utc(2001));
      expect(_value(result).map((e) => e.bookId), ['a']);
      final log = _sink.of(shared).single;
      expect(
        (log.fields!['first']! as List).single,
        'item-dropped [1].updatedAt future-timestamp',
      );
      expect(_value(await _gateway.pullProgress(shared, null)), isEmpty);
      expect(
        _error(await _gateway.pullProgress(shared, DateTime.utc(2003))).code,
        GatewayErrorCode.authRequired,
      );
      expect(
        _error(
          await _gateway.pullProgress(await _install(), DateTime.utc(2002)),
        ).reason,
        'invalid-output',
      );
    });
  });
}

PluginProgressEntry _entry(String id, {double position = 1}) =>
    PluginProgressEntry(
      bookId: id,
      positionSeconds: position,
      finished: false,
      updatedAt: DateTime.utc(2026, 12),
    );
