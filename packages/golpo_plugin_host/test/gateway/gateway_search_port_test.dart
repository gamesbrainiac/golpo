// Task 1.5 of add-search-and-downloads: the gateway search port, the
// error-code table and the plugin-log writer, over real QuickJS plugins.
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing/fake_clock.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _source = '''
function item(id) { return { id: id, title: 'T ' + id, authors: ['A'], availability: 'free' }; }
function fail(code, reason, retry) {
  throw host.PluginError(code, 'no', { reason: reason, retryAfterSeconds: retry });
}
async function search(q, page) {
  switch (q.text) {
    case 'ok': return { items: [item('a'), item('a'), item('b')] };
    case 'invalid': return { items: [{ id: 'x' }, { title: 5 }] };
    case 'notalist': return { items: 'nope' };
    case 'auth': fail('auth-required');
    case 'rate': fail('rate-limited', undefined, 30);
    case 'offline': fail('network', 'offline');
    case 'network': fail('network', 'down');
    case 'hang': await new Promise(function () {}); return null;
  }
  return { items: [] };
}
async function getDetails(id) { return null; }
''';

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];
  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

void main() {
  late Directory dir;
  late PluginScheduler scheduler;
  late PluginGateway gateway;
  late GatewaySearchPort port;
  const id = 'test.search.port';

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('golpo-search-port-test');
    final table = GatewayPluginTable();
    scheduler = PluginScheduler(
      logSink: _Sink(),
      signInFlavour: SignInFlavour.open,
    );
    gateway = PluginGateway(scheduler: scheduler, plugins: table);
    port = GatewaySearchPort(gateway);
    final file = File('${dir.path}/$id.js')..writeAsStringSync(_source);
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: const {PluginCapability.search},
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: const ['example.org'],
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: const {PluginCapability.search},
        allowlist: DomainAllowlist.parse(const ['example.org']),
        enabled: true,
      ),
    );
  });

  tearDownAll(() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  });

  test('every gateway error code has a status (none is forgotten)', () {
    const problems = {
      SourceStatus.failed,
      SourceStatus.rateLimited,
      SourceStatus.needsSignIn,
      SourceStatus.offline,
      SourceStatus.timedOut,
      SourceStatus.invalidResponse,
    };
    for (final code in GatewayErrorCode.values) {
      final status = searchStatusForGatewayError(
        GatewayError(code: code, pluginId: 'p'),
      );
      expect(problems, contains(status), reason: code.name);
    }
  });

  test('the table, code by code', () {
    SourceStatus of(GatewayErrorCode code, [String? reason]) =>
        searchStatusForGatewayError(
          GatewayError(code: code, pluginId: 'p', reason: reason),
        );
    expect(of(GatewayErrorCode.authRequired), SourceStatus.needsSignIn);
    expect(of(GatewayErrorCode.rateLimited), SourceStatus.rateLimited);
    expect(
      of(GatewayErrorCode.rateLimited, 'back-off'),
      SourceStatus.rateLimited,
    );
    expect(of(GatewayErrorCode.network, 'offline'), SourceStatus.offline);
    expect(of(GatewayErrorCode.network, 'down'), SourceStatus.failed);
    expect(of(GatewayErrorCode.network), SourceStatus.failed);
    expect(of(GatewayErrorCode.pluginFault, 'timeout'), SourceStatus.timedOut);
    expect(
      of(GatewayErrorCode.pluginFault, 'invalid-output'),
      SourceStatus.invalidResponse,
    );
    expect(of(GatewayErrorCode.pluginFault, 'exception'), SourceStatus.failed);
    expect(of(GatewayErrorCode.notEntitled), SourceStatus.failed);
    expect(of(GatewayErrorCode.suspended), SourceStatus.failed);
    expect(of(GatewayErrorCode.disabled), SourceStatus.failed);
  });

  Future<PluginSearchAnswer> call(String q, [CancelToken? t]) =>
      port.search(id, q, t ?? CancelToken());

  test('a page arrives typed, with the validator drop count', () async {
    final answer = await call('ok') as PluginSearchPageAnswer;
    expect(answer.page.items.map((i) => i.id), ['a', 'b']);
    expect(answer.droppedCount, 1);
  });

  test('a wholly invalid list arrives empty with drops', () async {
    final answer = await call('invalid') as PluginSearchPageAnswer;
    expect(answer.page.items, isEmpty);
    expect(answer.droppedCount, 2);
  });

  test('a response that is not a list is an invalid response', () async {
    final answer = await call('notalist') as PluginSearchRefusal;
    expect(answer.status, SourceStatus.invalidResponse);
  });

  test('a cancelled token cancels the gateway call', () async {
    final token = CancelToken()..cancel();
    final answer = await call('hang', token) as PluginSearchRefusal;
    expect(answer.status, SourceStatus.failed);
    final live = CancelToken();
    final pending = call('hang', live);
    live.cancel();
    expect((await pending as PluginSearchRefusal).status, SourceStatus.failed);
  });

  test('plugin errors map through the table (rate limit last: it shuts the plugin)', () async {
    expect(
      (await call('auth') as PluginSearchRefusal).status,
      SourceStatus.needsSignIn,
    );
    // The gateway drops a plugin-made reason of `network`: only the host's
    // own `offline` reason maps to the offline state (see the table test).
    expect(
      (await call('network') as PluginSearchRefusal).status,
      SourceStatus.failed,
    );
    final rate = await call('rate') as PluginSearchRefusal;
    expect(rate.status, SourceStatus.rateLimited);
    expect(rate.retryAfterSeconds, 30);
  });

  test('the log writer makes host entries with counts and no text', () {
    final log = _Sink();
    PluginLogSearchLog(log, now: FakeClock().now).add(
      id,
      PluginSearchLogLevel.warn,
      'search page truncated to 50 items',
      counts: {'dropped': 450},
    );
    final e = log.entries.single;
    expect(e.pluginId, id);
    expect(e.level, PluginLogLevel.warn);
    expect(e.fromHost, isTrue);
    expect(e.entryPoint, 'search');
    expect(e.fields, {'dropped': 450});
  });
}
