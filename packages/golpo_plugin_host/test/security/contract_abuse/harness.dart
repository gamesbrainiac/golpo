// The shared rig of the contract abuse tests (task 4.12 of
// add-plugin-runtime; entry: `../contract_abuse_test.dart`).
//
// One real [PluginScheduler] (default QuickJS runtimes, given the secret
// registry), one real [PluginGateway] with a real [ContentKeyStore] over an
// in-memory secure store, and a log sink. Each hostile plugin is a small
// inline JavaScript bundle registered under a fresh id, so the faults one
// vector earns never suspend the plugin of the next.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

/// The allowlist every plugin of these tests declares.
const abuseNetwork = ['example.org', '*.cdn.example.org'];

const abuseCapabilities = {
  PluginCapability.search,
  PluginCapability.account,
  PluginCapability.source,
};

/// A book id the downloader would assign (a UUID).
const abuseBookId = 'b7d3a1c2-5e4f-4a6b-9c8d-0e1f2a3b4c5d';

/// Text the plugin puts in hostile values; it must never come back in a
/// host error, a host log entry or an error a plugin sees.
const abuseMarker = 'HOSTILEMARK';

/// Host internals a plugin-facing or caller-facing text must not show:
/// file paths, Dart source names, stack frames and exception type names.
final hostInternals = RegExp(
  r'/Users/|/home/|/private/|\.dart\b|#\d+\s|package:|_[A-Z][A-Za-z]+\b|'
  r'Exception|StackTrace',
);

/// The common part of every hostile plugin. `S[q.text]`, `G[id]`, `D[id]`
/// and `A[id]` pick the behaviour of `search`, `getDetails`, `getDownload`
/// and `acquire`; `calls` records every `acquire` and `getDownload` call
/// and `search({ text: 'calls' })` hands the record back, one JSON object
/// per item title.
const _base = r'''
var calls = [];
var S = Object.create(null);
var G = Object.create(null);
var D = Object.create(null);
var A = Object.create(null);
var BALANCE = 3;
function file(extra) {
  var f = { url: 'https://example.org/a.mp3', sizeBytes: 100, mimeType: 'audio/mpeg' };
  if (extra) for (var k in extra) f[k] = extra[k];
  return f;
}
function desc(extra, fileExtra) {
  var d = { files: [file(fileExtra)] };
  if (extra) for (var k in extra) d[k] = extra[k];
  return d;
}
function item(id, availability) {
  return { id: id, title: 'Dracula', authors: ['Bram Stoker'], availability: availability };
}
async function search(q, p) {
  if (q.text === 'calls') {
    return { items: calls.map(function (c, i) {
      return { id: 'c' + i, title: JSON.stringify(c), authors: ['A'], availability: 'free' };
    }) };
  }
  var f = S[q.text];
  if (f) return f(q, p);
  return { items: [item('ok', 'free')] };
}
async function getDetails(id) {
  var f = G[id];
  if (f) return f(id);
  return { id: id, title: 'Dracula', authors: ['Bram Stoker'],
    availability: { credits: 1 }, acquireMethods: ['credit'] };
}
async function getDownload(id) {
  calls.push({ e: 'getDownload', id: id, n: arguments.length });
  var f = D[id];
  if (f) return f(id);
  return desc();
}
async function signIn() {}
async function signOut() {}
async function getAccount() { return { signedIn: true, creditBalance: BALANCE }; }
async function acquire(id, method, options) {
  calls.push({ e: 'acquire', id: id, m: method,
    t: options && options.confirmationToken, n: arguments.length });
  var f = A[id];
  if (f) return f(id, method, options);
  BALANCE -= 1;
  return { status: 'owned' };
}
''';

/// A hostile plugin's source: [_base] plus [extra] top-level code (entries
/// of `S`, `G`, `D`, `A`).
String abuseSource([String extra = '']) => '$_base\n$extra\n';

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

/// A log sink that keeps every entry.
final class AbuseSink implements PluginLogSink {
  final entries = <PluginLogEntry>[];

  @override
  void add(PluginLogEntry entry) => entries.add(entry);

  List<PluginLogEntry> of(String pluginId) => [
    for (final e in entries)
      if (e.pluginId == pluginId) e,
  ];
}

/// The rig. Build it in `setUpAll` and dispose it in `tearDownAll`.
final class AbuseRig {
  AbuseRig._(this.dir);

  static Future<AbuseRig> create() async {
    final rig = AbuseRig._(
      Directory.systemTemp.createTempSync('golpo-contract-abuse-'),
    );
    rig._wire();
    return rig;
  }

  final Directory dir;
  final table = GatewayPluginTable();
  final secrets = InMemorySecretRegistry();
  final sink = AbuseSink();
  final vault = InMemorySecureKeyValueStore();
  late final ContentKeyStore keys;
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  var _n = 0;

  /// Every content key name written since the rig was built.
  List<String> get vaultWrites => [
    for (final j in vault.journal)
      if (j.startsWith('write ')) j,
  ];

  void _wire() {
    keys = ContentKeyStore(store: vault, secrets: secrets);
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
      contentKeys: keys,
      now: () => DateTime.utc(2026, 12, 22, 12),
    );
  }

  /// Registers a plugin running [abuseSource] of [extra]; returns its id.
  Future<String> install([String extra = '', String prefix = 'p']) async {
    final id = 'test.abuse.$prefix${_n++}';
    final file = File('${dir.path}/$id.js')
      ..writeAsStringSync(abuseSource(extra));
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: abuseCapabilities,
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: abuseNetwork,
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: abuseCapabilities,
        allowlist: DomainAllowlist.parse(abuseNetwork),
        enabled: true,
      ),
    );
    return id;
  }

  /// The `acquire` and `getDownload` calls plugin [id] received, in order.
  Future<List<Map<String, Object?>>> received(String id) async {
    final page = await gateway.search(
      id,
      const PluginSearchQuery(text: 'calls'),
    );
    return [
      for (final item in page.valueOrNull!.items)
        jsonDecode(item.title) as Map<String, Object?>,
    ];
  }

  Future<List<Map<String, Object?>>> acquires(String id) async => [
    for (final c in await received(id))
      if (c['e'] == 'acquire') c,
  ];

  Future<void> dispose() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  }
}

/// The failure of [r]; fails the test when [r] succeeded.
GatewayError failureOf<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

/// Asserts that what a caller or a plugin gets back from the host about a
/// refusal is bounded host vocabulary: no plugin text ([abuseMarker]), no
/// host internals, nothing over [max] characters.
void expectNoLeak(String? text, {int max = 300, String? what}) {
  if (text == null) return;
  expect(text, isNot(contains(abuseMarker)), reason: what);
  expect(text, isNot(matches(hostInternals)), reason: '$what: $text');
  expect(text.length, lessThanOrEqualTo(max), reason: what);
}

/// [expectNoLeak] over a gateway error and the host's log entries of
/// [pluginId].
void expectCleanRefusal(AbuseRig rig, String pluginId, GatewayError error) {
  expect(error.message, isNull, reason: 'a host decision carries no text');
  expectNoLeak(error.reason, what: 'reason');
  for (final e in rig.sink.of(pluginId)) {
    if (e.fromHost) expectNoLeak(e.message, what: 'host log entry');
  }
}
