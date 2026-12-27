// Task 1.15 of add-search-and-downloads: the gateway text search port over a
// real QuickJS plugin with the `texts` capability.
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _source = '''
function fmt(f) { return { format: f, sizeBytes: 1000 }; }
function item(id, formats) {
  return { id: id, title: 'T ' + id, authors: ['A'], formats: formats || [fmt('epub')] };
}
async function searchTexts(q, page) {
  switch (q.text) {
    case 'ok': return { items: [item('a'), item('b', [fmt('epub'), fmt('txt')])], nextPage: 'p2' };
    case 'page': return { items: [item(String(page))] };
    case 'auth': throw host.PluginError('auth-required', 'no', {});
    case 'hang': await new Promise(function () {}); return null;
  }
  return { items: [] };
}
async function getTextDownload(id, format) { return null; }
''';

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

final class _Sink implements PluginLogSink {
  @override
  void add(PluginLogEntry entry) {}
}

void main() {
  late Directory dir;
  late PluginScheduler scheduler;
  late GatewayTextSearchPort port;
  const id = 'test.texts.port';

  setUpAll(() async {
    dir = Directory.systemTemp.createTempSync('golpo-text-port-test');
    final table = GatewayPluginTable();
    scheduler = PluginScheduler(
      logSink: _Sink(),
      signInFlavour: SignInFlavour.open,
    );
    final gateway = PluginGateway(scheduler: scheduler, plugins: table);
    port = GatewayTextSearchPort(gateway);
    final file = File('${dir.path}/$id.js')..writeAsStringSync(_source);
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: const {PluginCapability.texts},
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: const ['example.org'],
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: const {PluginCapability.texts},
        allowlist: DomainAllowlist.parse(const ['example.org']),
        enabled: true,
      ),
    );
  });

  tearDownAll(() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<TextSearchAnswer> call(String q, [String? page, CancelToken? t]) =>
      port.searchTexts(id, q, page, t ?? CancelToken());

  test('a page arrives typed, with its formats and token', () async {
    final answer = await call('ok') as TextSearchPageAnswer;
    expect(answer.page.items.map((i) => i.id), ['a', 'b']);
    expect(answer.page.items.last.formats.map((o) => o.format), [
      TextFormat.epub,
      TextFormat.txt,
    ]);
    expect(answer.page.nextPage, 'p2');
  });

  test('a later page passes the token unchanged', () async {
    final answer = await call('page', 'p2') as TextSearchPageAnswer;
    expect(answer.page.items.single.id, 'p2');
  });

  test('a plugin error maps through the shared table', () async {
    expect(
      (await call('auth') as TextSearchRefusal).status,
      SourceStatus.needsSignIn,
    );
  });

  test('a cancelled token cancels the gateway call', () async {
    final live = CancelToken();
    final pending = call('hang', null, live);
    live.cancel();
    expect((await pending as TextSearchRefusal).status, SourceStatus.failed);
  });
}
