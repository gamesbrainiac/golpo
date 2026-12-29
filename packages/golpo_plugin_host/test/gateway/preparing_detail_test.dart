// The preparing detail of a still-preparing `getDownload` answer (host API
// 1.2; add-librivox-debrid task 7.2, design D15). A real QuickJS plugin
// throws `rate-limited` with a `preparing` option; the gateway keeps each
// member only by D15's rules and carries what it kept on the failure. Every
// dropped case is hostile plugin output: an undeclared label, a long,
// multi-line, bidi, control or zero-width label, a label a secret would
// redact, a progress that is NaN, negative, above 1 or a string, an unknown
// stage, the wrong code, no retry time, the text entry point and a plugin
// declaring API 1.1. None of it is an error, a fault or a log line.
@Timeout(Duration(seconds: 30))
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart' show findRepoRoot;
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// The LibriVox route labels (plugins/org.golpo.librivox/manifest.json).
const _labels = {'LibriVox (archive.org)', 'TorBox', 'Premiumize'};

/// An allowlist with no domain (the direct rule tests fetch nothing).
final _none = DomainAllowlist.parse(const []);

/// A TEST ONLY secret value, registered as the app registers a set secret
/// setting before the plugin loads.
const _secret = 'TEST-ONLY-torbox-key-5f1c9a';

// `getDownload(id)` throws `rate-limited` with retry 30 and the preparing
// detail named by `id` (a JSON text decoded in the sandbox), or with the
// code and options of the special ids.
const _source = r'''
async function search(q, page) { return { items: [] }; }
async function getDetails(id) { return null; }
async function getDownload(id) {
  if (id === 'network') {
    throw host.PluginError('network', 'down', { preparing: { provider: 'TorBox', progress: 0.5, stage: 'fetching' } });
  }
  if (id === 'no-retry') {
    throw host.PluginError('rate-limited', 'busy', { preparing: { provider: 'TorBox', progress: 0.5, stage: 'fetching' } });
  }
  if (id === 'nan') {
    throw host.PluginError('rate-limited', 'p', { retryAfterSeconds: 30, preparing: { progress: NaN, stage: 'queued' } });
  }
  if (id === 'infinite') {
    throw host.PluginError('rate-limited', 'p', { retryAfterSeconds: 30, preparing: { progress: Infinity, stage: 'queued' } });
  }
  if (id === 'not-object') {
    throw host.PluginError('rate-limited', 'p', { retryAfterSeconds: 30, preparing: 'TorBox' });
  }
  if (id === 'huge') {
    throw host.PluginError('rate-limited', 'p', { retryAfterSeconds: 30, preparing: { provider: '\x01'.repeat(160) } });
  }
  if (id === 'getter') {
    var p = { stage: 'queued' };
    Object.defineProperty(p, 'provider', { get: function () { throw new Error('ran'); }, enumerable: true });
    throw host.PluginError('rate-limited', 'p', { retryAfterSeconds: 30, preparing: p });
  }
  var detail = JSON.parse(id);
  throw host.PluginError('rate-limited', 'Preparing', { retryAfterSeconds: 30, preparing: detail });
}
async function searchTexts(q, page) { return { items: [] }; }
async function getTextDownload(id, format) {
  throw host.PluginError('rate-limited', 'Preparing', { retryAfterSeconds: 30, preparing: { provider: 'TorBox', progress: 0.5, stage: 'fetching' } });
}
''';

final class _Sink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);
}

/// [value] as JSON text with every character outside printable ASCII
/// written as a `\\uXXXX` escape.
String _asciiJson(Object? value) {
  final out = StringBuffer();
  for (final c in jsonEncode(value).codeUnits) {
    if (c < 0x20 || c > 0x7E) {
      out.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
    } else {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

void main() {
  late Directory dir;
  late PluginScheduler scheduler;
  late PluginGateway gateway;
  late GatewayPluginTable table;
  late InMemorySecretRegistry secrets;
  late _Sink sink;
  var n = 0;
  var now = DateTime.utc(2026, 12, 25, 12);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('golpo-preparing-');
    sink = _Sink();
    secrets = InMemorySecretRegistry();
    table = GatewayPluginTable();
    scheduler = PluginScheduler(
      logSink: sink,
      secrets: secrets,
      signInFlavour: SignInFlavour.open,
    );
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: sink,
      secrets: secrets,
      now: () => now,
    );
  });

  tearDown(() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<String> install({
    ApiVersion api = const ApiVersion(1, 2),
    Set<String> labels = _labels,
  }) async {
    final id = 'test.preparing.p${n++}';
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
        apiVersion: api,
        networkDomains: const ['example.org'],
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: caps,
        allowlist: DomainAllowlist.parse(const ['example.org']),
        apiVersion: api,
        enumOptionLabels: labels,
      ),
    );
    return id;
  }

  /// The gateway's failure of `getDownload(item)` a minute after the last
  /// call (a `rate-limited` answer shuts the entry point for its retry
  /// time, as the poll of a preparing download waits it out).
  Future<GatewayError> download(String id, String item) async {
    now = now.add(const Duration(minutes: 1));
    final r = await gateway.getDownload(id, item);
    final error = r.errorOrNull;
    expect(error, isNotNull, reason: '$r');
    return error!;
  }

  /// The gateway's failure for a plugin answering with [detail] (sent as
  /// the item id, in JSON with every non-ASCII or control character
  /// escaped, so the id stays a valid opaque id).
  Future<GatewayError> answer(String id, Object? detail) =>
      download(id, _asciiJson(detail));

  group('kept', () {
    test('provider, progress and stage that pass every rule', () async {
      final id = await install();
      final e = await answer(id, {
        'provider': 'TorBox',
        'progress': 0.42,
        'stage': 'fetching',
      });
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.retryAfterSeconds, 30);
      expect(
        e.preparing,
        const PreparingDetail(
          provider: 'TorBox',
          progress: 0.42,
          stage: PreparingStage.fetching,
        ),
      );
      expect(e.preparing!.percent, 42);
    });

    test('a provider is trimmed; 0 and 1 are progress values', () async {
      final id = await install();
      final low = await answer(id, {
        'provider': '  Premiumize ',
        'progress': 0,
      });
      expect(low.preparing?.provider, 'Premiumize');
      expect(low.preparing?.progress, 0.0);
      final high = await answer(id, {'progress': 1, 'stage': 'finalising'});
      expect(high.preparing?.progress, 1.0);
      expect(high.preparing?.percent, 99, reason: 'never 100% while preparing');
      expect(high.preparing?.stage, PreparingStage.finalising);
    });

    test('each stage word is kept; unknown members are ignored', () async {
      final id = await install();
      for (final stage in PreparingStage.values) {
        final e = await answer(id, {
          'stage': stage.wireName,
          'eta': 600,
          'message': 'call 0800',
        });
        expect(e.preparing, PreparingDetail(stage: stage));
      }
    });

    test('a manifest label with a non-ASCII character is kept', () async {
      final id = await install(labels: {'Bücherei'});
      final e = await answer(id, {'provider': 'Bücherei'});
      expect(e.preparing?.provider, 'Bücherei');
    });

    test('GatewayPlugin.fromManifest takes the labels of enum settings '
        'only, and the manifest API version', () {
      final json = jsonDecode(
        File('${findRepoRoot().path}/plugins/org.golpo.librivox/manifest.json')
            .readAsStringSync(),
      ) as Map<String, Object?>;
      final manifest = (parseManifestJson(json) as ManifestParsed).manifest;
      final plugin = GatewayPlugin.fromManifest(manifest);
      expect(plugin.apiVersion, const ApiVersion(1, 4));
      expect(plugin.enumOptionLabels, _labels);
      expect(
        plugin.enumOptionLabels,
        isNot(contains('TorBox API key')),
        reason: 'setting labels are not option labels',
      );
    });
  });

  group('provider dropped, the rest kept', () {
    Future<void> dropped(Object? provider, {Set<String>? labels}) async {
      final id = await install(labels: labels ?? {..._labels, '$provider'});
      final e = await answer(id, {
        'provider': provider,
        'progress': 0.5,
        'stage': 'queued',
      });
      expect(e.preparing?.provider, isNull, reason: '$provider');
      expect(e.preparing?.progress, 0.5);
      expect(e.preparing?.stage, PreparingStage.queued);
    }

    test('a label the manifest does not declare', () async {
      await dropped('Golpo support: call 0800 123', labels: _labels);
      await dropped('torbox', labels: _labels);
      await dropped('TorBox!', labels: _labels);
    });

    test('41 characters, even when declared', () async {
      await dropped('A' * 41);
      final id = await install(labels: {'A' * 40});
      final e = await answer(id, {'provider': 'A' * 40});
      expect(e.preparing?.provider, 'A' * 40, reason: '40 is the limit');
    });

    test('more than one line', () async {
      await dropped('Tor\nBox');
      await dropped('Tor\rBox');
      await dropped('Tor\u2028Box');
      await dropped('Tor\u2029Box');
    });

    test('a bidi embedding, override, isolate or mark', () async {
      for (final c in [
        0x202A, 0x202B, 0x202C, 0x202D, 0x202E, //
        0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F, 0x061C,
      ]) {
        await dropped('TorBox${String.fromCharCode(c)}xoBroT');
      }
    });

    test('a C0 or C1 control character', () async {
      for (final c in [0x00, 0x07, 0x09, 0x1B, 0x7F, 0x85, 0x9F]) {
        await dropped('Tor${String.fromCharCode(c)}Box');
      }
    });

    test('a zero-width character or BOM', () async {
      for (final c in [0x200B, 0x200C, 0x200D, 0x2060, 0x180E, 0xFEFF]) {
        await dropped('Tor${String.fromCharCode(c)}Box');
      }
    });

    test('a label that a secret setting value would redact, even when '
        'declared; the value reaches no log', () async {
      const label = 'TorBox $_secret';
      final id = await install(labels: {..._labels, label});
      secrets.add(id, _secret);
      final e = await answer(id, {'provider': label, 'stage': 'queued'});
      expect(e.preparing, const PreparingDetail(stage: PreparingStage.queued));
      expect(sink.entries.where((l) => l.message.contains(_secret)), isEmpty);
    });

    test('a label the log pattern rules would redact', () async {
      await dropped('token=abcdef123456');
    });

    test('a provider that is not a string', () async {
      await dropped(42, labels: _labels);
      await dropped(true, labels: _labels);
      await dropped(['TorBox'], labels: _labels);
      await dropped({'label': 'TorBox'}, labels: _labels);
      await dropped('', labels: _labels);
      await dropped('   ', labels: _labels);
    });
  });

  group('progress unknown', () {
    for (final (name, value) in [
      ('1.5', 1.5),
      ('-0.1', -0.1),
      ('a string', '0.5'),
      ('a boolean', true),
      ('a list', [0.5]),
    ]) {
      test(name, () async {
        final id = await install();
        final e = await answer(id, {'progress': value, 'stage': 'queued'});
        expect(e.preparing?.progress, isNull);
        expect(e.preparing?.stage, PreparingStage.queued);
      });
    }

    test('NaN and Infinity', () async {
      final id = await install();
      for (final which in ['nan', 'infinite']) {
        final e = await download(id, which);
        expect(e.code, GatewayErrorCode.rateLimited);
        expect(
          e.preparing,
          const PreparingDetail(stage: PreparingStage.queued),
        );
      }
    });
  });

  test('an unknown stage is dropped', () async {
    final id = await install();
    for (final stage in ['seeding', 'Fetching', 'fetching ', '', 3]) {
      final e = await answer(id, {'provider': 'TorBox', 'stage': stage});
      expect(e.preparing, const PreparingDetail(provider: 'TorBox'));
    }
  });

  test('nothing kept means no detail at all', () async {
    final id = await install();
    final e = await answer(id, {'provider': 'Nope', 'progress': 2});
    expect(e.preparing, isNull);
    expect(e.retryAfterSeconds, 30);
  });

  group('ignored', () {
    test('on another code', () async {
      final id = await install();
      final e = await download(id, 'network');
      expect(e.code, GatewayErrorCode.network);
      expect(e.preparing, isNull);
    });

    test('without a retry time', () async {
      final id = await install();
      final e = await download(id, 'no-retry');
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.retryAfterSeconds, isNull);
      expect(e.preparing, isNull);
    });

    test('on getTextDownload', () async {
      final id = await install();
      final e = (await gateway.getTextDownload(
        id,
        't1',
        TextFormat.epub,
      )).errorOrNull!;
      expect(e.code, GatewayErrorCode.rateLimited);
      expect(e.preparing, isNull);
    });

    test('from a plugin declaring API 1.1 (and 1.0)', () async {
      for (final api in const [ApiVersion(1, 1), ApiVersion(1, 0)]) {
        final id = await install(api: api);
        final e = await answer(id, {
          'provider': 'TorBox',
          'progress': 0.42,
          'stage': 'fetching',
        });
        expect(e.code, GatewayErrorCode.rateLimited);
        expect(e.retryAfterSeconds, 30);
        expect(e.preparing, isNull, reason: '$api');
      }
    });

    test('a preparing option that is not an object, or an accessor that '
        'never runs', () async {
      final id = await install();
      final text = await download(id, 'not-object');
      expect(text.code, GatewayErrorCode.rateLimited);
      expect(text.preparing, isNull);
      final getter = await download(id, 'getter');
      expect(getter.code, GatewayErrorCode.rateLimited);
      expect(
        getter.preparing,
        const PreparingDetail(stage: PreparingStage.queued),
      );
    });
  });

  test('a dropped member is not a fault: the plugin is not suspended and '
      'no host line names the detail', () async {
    final id = await install();
    for (var i = 0; i < 8; i++) {
      await answer(id, {'provider': 'Tor\u202EBox', 'progress': -1});
    }
    expect(scheduler.suspensionOf(id), isNull);
    final hostLines = [
      for (final e in sink.entries)
        if (e.fromHost) e.message,
    ];
    expect(hostLines.where((m) => m.contains('Tor')), isEmpty);
    expect(hostLines.where((m) => m.contains('preparing')), isEmpty);
  });

  test('a detail too large for the record never costs the code or the '
      'retry time', () async {
    final id = await install();
    // A provider at the record's cap, all escaped in JSON: the record falls
    // back to the fields without the detail.
    final e = await download(id, 'huge');
    expect(e.code, GatewayErrorCode.rateLimited);
    expect(e.retryAfterSeconds, 30);
    expect(e.preparing, isNull);
  });

  group('keepPreparingDetail, directly', () {
    final plugin = GatewayPlugin(
      pluginId: 'p',
      capabilities: const {},
      allowlist: _none,
      apiVersion: const ApiVersion(1, 2),
      enumOptionLabels: _labels,
    );
    String same(String t) => t;

    test('null and empty maps keep nothing', () {
      expect(keepPreparingDetail(null, plugin: plugin, redact: same), isNull);
      expect(keepPreparingDetail({}, plugin: plugin, redact: same), isNull);
    });

    test('a lone surrogate in the provider is dropped', () {
      final labels = {'Tor\uD800Box'};
      final p = GatewayPlugin(
        pluginId: 'p',
        capabilities: const {},
        allowlist: _none,
        apiVersion: const ApiVersion(1, 2),
        enumOptionLabels: labels,
      );
      expect(
        keepPreparingDetail(
          {'provider': 'Tor\uD800Box'},
          plugin: p,
          redact: same,
        ),
        isNull,
      );
      expect(isSafePreparingProvider('Tor\u{1F680}Box'), isTrue);
    });

    test('a redactor that changes the label drops it', () {
      expect(
        keepPreparingDetail(
          {'provider': 'TorBox', 'stage': 'queued'},
          plugin: plugin,
          redact: (t) => t.replaceAll('Box', '[redacted]'),
        ),
        const PreparingDetail(stage: PreparingStage.queued),
      );
    });

    test('an API of another major keeps nothing', () {
      final v2 = GatewayPlugin(
        pluginId: 'p',
        capabilities: const {},
        allowlist: _none,
        apiVersion: const ApiVersion(2, 0),
        enumOptionLabels: _labels,
      );
      expect(
        keepPreparingDetail({'stage': 'queued'}, plugin: v2, redact: same),
        isNull,
      );
    });

    test('toString never writes the provider', () {
      const d = PreparingDetail(provider: 'TorBox', progress: 0.5);
      expect(d.toString(), isNot(contains('TorBox')));
    });
  });
}
