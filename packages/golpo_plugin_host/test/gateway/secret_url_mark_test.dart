// Files whose address carries a secret (add-librivox-debrid task 2.4,
// design D11): the gateway marks each accepted descriptor file whose URL
// contains a value registered as a secret of the plugin (as
// `host.settings.secret` registers a key before returning it), at the first
// request and at every refresh, and only for that plugin's secrets. The mark
// adds no URL or key to the plugin log.
//
// Runs the real scheduler and a real QuickJS plugin, with the real log store
// on an in-memory library database.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart';

const _key = 'TEST-KEY';
const _book = 'b7d3a1c2-5e4f-4a6b-9c8d-0e1f2a3b4c5d';
const _network = [
  'archive.org',
  '*.archive.org',
  'api.torbox.app',
  '*.weur.tb-cdn.st',
];

const _source =
    '''
var cdn = 'https://nexus-1.weur.tb-cdn.st/dl/';
var archive = 'https://archive.org/download/beacon/';
function f(url) { return { url: url, sizeBytes: 100, mimeType: 'audio/mpeg' }; }
async function getDownload(id) {
  switch (id) {
    case 'mixed': return { files: [
      f(cdn + 'f1.mp3?token=$_key&file_id=1'),
      f(archive + 'f2.mp3'),
      f(cdn + 'f3.mp3?file_id=3'),
    ] };
    case 'percent': return { files: [f(cdn + 'f1.mp3?token=TEST%2DKEY')] };
    case 'form': return { files: [f(cdn + 'f1.mp3?token=TEST+KEY')] };
    case 'path': return { files: [f(cdn + '$_key/f1.mp3')] };
  }
  return null;
}
''';

void main() {
  late HostWorld world;
  late Directory dir;
  late InMemorySecretRegistry secrets;
  late PluginLogStore logs;
  late PluginScheduler scheduler;
  late GatewayPluginTable table;
  late PluginGateway gateway;
  var n = 0;

  String sha(List<int> bytes) =>
      hexOf(const DartSha256().hashSync(bytes).bytes);

  Future<String> install() async {
    final id = 'test.secreturl.p${n++}';
    final file = File('${dir.path}/$id.js')..writeAsStringSync(_source);
    const caps = {PluginCapability.source};
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: caps,
        bundlePath: file.path,
        sha256: sha(file.readAsBytesSync()),
        networkDomains: _network,
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: caps,
        allowlist: DomainAllowlist.parse(_network),
      ),
    );
    return id;
  }

  setUp(() async {
    world = await HostWorld.create();
    dir = Directory.systemTemp.createTempSync('golpo-secret-url-');
    secrets = InMemorySecretRegistry();
    logs = PluginLogStore(
      world.db,
      secrets: secrets,
      flushDelay: const Duration(days: 1),
    );
    scheduler = PluginScheduler(
      logSink: logs,
      secrets: secrets,
      signInFlavour: SignInFlavour.open,
    );
    table = GatewayPluginTable();
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: logs,
      secrets: secrets,
      contentKeys: ContentKeyStore(
        store: InMemorySecureKeyValueStore(),
        secrets: secrets,
      ),
      now: () => DateTime.utc(2026, 12, 24, 12),
    );
  });

  tearDown(() async {
    await scheduler.dispose();
    await logs.dispose();
    dir.deleteSync(recursive: true);
    await world.close();
  });

  Future<List<bool>> marks(
    String pluginId,
    String call, {
    String? bookId,
  }) async {
    final r = await gateway.getDownload(pluginId, call, bookId: bookId);
    expect(r, isA<GatewaySuccess<DownloadDescriptor>>(), reason: '$r');
    final d = (r as GatewaySuccess<DownloadDescriptor>).value;
    return [for (final f in d.files) f.secretBearing];
  }

  test('marks exactly the files whose URL contains a registered secret, at '
      'acceptance with a book id', () async {
    final id = await install();
    secrets.add(id, _key);
    expect(await marks(id, 'mixed', bookId: _book), [true, false, false]);
  });

  test('a refresh (no book id) is marked the same way', () async {
    final id = await install();
    secrets.add(id, _key);
    expect(await marks(id, 'mixed'), [true, false, false]);
    final source = GatewayDescriptorSource(gateway);
    final fetched = await source.fetch(
      DownloadEntry(
        id: 'e1',
        kind: DownloadKind.audiobook,
        bookId: _book,
        pluginId: id,
        itemId: 'mixed',
        title: 'Beacon',
        state: DownloadEntryState.active,
        queueOrder: 0,
        cellularOnce: false,
        enqueuedAt: DateTime.utc(2026, 12, 24),
        updatedAt: DateTime.utc(2026, 12, 24),
      ),
      CancelToken(),
    );
    expect(fetched, isA<DescriptorFetched>());
    expect(
      (fetched as DescriptorFetched).descriptor.files.map(
        (f) => f.secretBearing,
      ),
      [true, false, false],
    );
  });

  test(
    'percent-encoded, form-encoded and in-path forms are recognised',
    () async {
      final id = await install();
      secrets
        ..add(id, _key)
        ..add(id, 'TEST KEY');
      expect(await marks(id, 'percent'), [true]);
      expect(await marks(id, 'form'), [true]);
      expect(await marks(id, 'path'), [true]);
    },
  );

  test('nothing is marked without a registered secret, or with only another '
      'plugin\'s secret', () async {
    final id = await install();
    final other = await install();
    expect(await marks(id, 'mixed'), [false, false, false]);
    secrets.add(other, _key);
    expect(await marks(id, 'mixed'), [false, false, false]);
    expect(await marks(other, 'mixed'), [true, false, false]);
  });

  test('a gateway without a registry marks nothing', () async {
    final id = await install();
    final bare = PluginGateway(scheduler: scheduler, plugins: table);
    final r = await bare.getDownload(id, 'mixed');
    final d = (r as GatewaySuccess<DownloadDescriptor>).value;
    expect(d.files.map((f) => f.secretBearing), everyElement(isFalse));
  });

  test('urlCarriesSecret names no URL or key in the plugin log', () async {
    final id = await install();
    secrets.add(id, _key);
    await marks(id, 'mixed', bookId: _book);
    await marks(id, 'percent');
    final exported = await logs.export(id);
    final shown = exported.map((r) => '${r.message} ${r.fieldsJson}').join();
    expect(shown, isNot(contains(_key)));
    expect(shown, isNot(contains('TEST%2DKEY')));
    expect(shown, isNot(contains('tb-cdn')));
    final rows = await world.db.customSelect('SELECT * FROM plugin_logs').get();
    final raw = rows.map((r) => r.data.values.join(' ')).join('\n');
    expect(raw, isNot(contains(_key)));
    expect(raw, isNot(contains('/dl/')));
  });
}
