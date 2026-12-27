// A download that cannot be prepared leaves one line in the plugin's own log
// (add-librivox-debrid task 6.2), so "Its activity log says why" is true:
// the entry point, the error code and reason, and the plugin's own message.
// A preparing wait is logged once per download, not once per poll; host
// refusals and other entry points are not logged.
@Timeout(Duration(seconds: 30))
library;

import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

const _source = r'''
async function search(q, page) {
  throw host.PluginError('network', 'search broke');
}
async function getDetails(id) { return null; }
var waits = 0;
async function getDownload(id) {
  var file = { url: 'https://example.org/f1.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' };
  switch (id) {
    case 'ok': return { files: [file] };
    case 'zip': throw host.PluginError('not-entitled', "TorBox's copy lacks the file 01.mp3", { reason: 'not-found' });
    case 'net': throw host.PluginError('network', 'TorBox request failed');
    case 'bare': throw host.PluginError('network', '');
    case 'lines': throw host.PluginError('network', 'line one\nline two\u202Eevil');
    case 'boom': throw new Error('cannot read chapters of undefined');
    case 'wait':
      waits++;
      if (waits > 3) return { files: [file] };
      throw host.PluginError('rate-limited', 'Preparing at TorBox: ' + (waits * 10) + '%', { retryAfterSeconds: 30 });
  }
  return null;
}
async function searchTexts(q, page) { return { items: [] }; }
async function getTextDownload(id, format) {
  throw host.PluginError('not-entitled', 'no ' + format + ' copy of ' + id, { reason: 'not-found' });
}
''';

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

void main() {
  late Directory dir;
  late PluginScheduler scheduler;
  late PluginGateway gateway;
  late GatewayPluginTable table;
  late _Sink sink;
  var now = DateTime.utc(2026, 12, 24, 12);
  var n = 0;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo-prepare-log-');
    sink = _Sink();
    table = GatewayPluginTable();
    now = DateTime.utc(2026, 12, 24, 12);
    scheduler = PluginScheduler(
      logSink: sink,
      signInFlavour: SignInFlavour.open,
    );
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: sink,
      secrets: InMemorySecretRegistry(),
      now: () => now,
    );
  });

  tearDown(() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<String> install() async {
    final id = 'test.prepare.p${n++}';
    const caps = {
      PluginCapability.search,
      PluginCapability.source,
      PluginCapability.texts,
    };
    final file = File('${dir.path}/$id.js')..writeAsStringSync(_source);
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: caps,
        bundlePath: file.path,
        sha256: hexOf(
          const DartSha256().hashSync(file.readAsBytesSync()).bytes,
        ),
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

  List<PluginLogEntry> hostLines(String id) => [
    for (final e in sink.entries)
      if (e.pluginId == id && e.fromHost) e,
  ];

  test('a refused getDownload leaves exactly one line with the plugin\'s '
      'reason', () async {
    final id = await install();
    final r = await gateway.getDownload(id, 'zip', bookId: 'book-1');
    expect(r.errorOrNull?.code, GatewayErrorCode.notEntitled);
    final line = hostLines(id).single;
    expect(line.level, PluginLogLevel.warn);
    expect(line.entryPoint, 'getDownload');
    expect(
      line.message,
      'getDownload failed: not-entitled (not-found). The plugin said: '
      "TorBox's copy lacks the file 01.mp3",
    );
  });

  test('a network error is logged; a refresh (no book id) too', () async {
    final id = await install();
    await gateway.getDownload(id, 'net');
    expect(
      hostLines(id).single.message,
      'getDownload failed: network. The plugin said: TorBox request failed',
    );
  });

  test('an error without a message still names the code', () async {
    final id = await install();
    await gateway.getDownload(id, 'bare');
    expect(hostLines(id).single.message, 'getDownload failed: network.');
  });

  test(
    'line breaks and direction controls in the message become spaces',
    () async {
      final id = await install();
      await gateway.getDownload(id, 'lines');
      final message = hostLines(id).single.message;
      expect(message, contains('line one line two evil'));
      expect(message, isNot(contains('\n')));
      expect(message, isNot(contains('\u202E')));
    },
  );

  test('a plugin fault is one error line with the thrown message', () async {
    final id = await install();
    final r = await gateway.getDownload(id, 'boom');
    expect(r.errorOrNull?.code, GatewayErrorCode.pluginFault);
    final line = hostLines(id).single;
    expect(line.level, PluginLogLevel.error);
    expect(line.message, startsWith('getDownload failed: plugin-fault'));
    expect(line.message, contains('cannot read chapters of undefined'));
  });

  test(
    'a preparing wait is logged once per download, not once per poll',
    () async {
      final id = await install();
      for (var i = 0; i < 3; i++) {
        final r = await gateway.getDownload(id, 'wait', bookId: 'book-1');
        expect(r.errorOrNull?.code, GatewayErrorCode.rateLimited);
        now = now.add(const Duration(seconds: 31));
      }
      final line = hostLines(id).single;
      expect(line.level, PluginLogLevel.info);
      expect(
        line.message,
        'getDownload is waiting: rate-limited, next try in 30s. The plugin '
        'said: Preparing at TorBox: 10%',
      );
      // The wait ends with the descriptor; nothing more is logged.
      expect(
        await gateway.getDownload(id, 'wait', bookId: 'book-1'),
        isA<GatewaySuccess<DownloadDescriptor>>(),
      );
      expect(hostLines(id), hasLength(1));
    },
  );

  test('a back-off refusal made by the host is not logged', () async {
    final id = await install();
    await gateway.getDownload(id, 'wait');
    final r = await gateway.getDownload(id, 'wait');
    expect(r.errorOrNull?.reason, 'back-off');
    expect(hostLines(id), hasLength(1));
  });

  test('getTextDownload failures are logged the same way', () async {
    final id = await install();
    await gateway.getTextDownload(id, 'pg-1', TextFormat.epub);
    expect(
      hostLines(id).single.message,
      'getTextDownload failed: not-entitled (not-found). The plugin said: '
      'no epub copy of pg-1',
    );
  });

  test('a success and other entry points write nothing', () async {
    final id = await install();
    await gateway.getDownload(id, 'ok');
    await gateway.search(id, const PluginSearchQuery(text: 'x'));
    expect(hostLines(id), isEmpty);
  });
}
