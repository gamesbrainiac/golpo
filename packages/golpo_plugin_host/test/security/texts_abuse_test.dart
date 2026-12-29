// Texts contract security tests (task 4.17 of add-plugin-runtime; plugin-host
// -api spec, "Text search contract", "Text download descriptor contract" and
// "Texts are subject to the common limits"; design D13): hostile `texts`
// plugins, written as small inline JavaScript, run in real QuickJS worker
// isolates under the real [PluginScheduler] and are called through the real
// [PluginGateway] (`searchTexts`, `getTextDownload`, `freshTextDownload`),
// whose answers the real `golpo_core` validators check.
//
// Every attack asserts the exact outcome the caller sees (code and reason),
// that nothing unsafe reaches it, what the plugin log holds (never plugin
// text from the host, never a descriptor secret), whether a fault is counted
// (and by whom: the runtime, or the gateway's validator) and that the plugin
// and a well-behaved neighbour stay usable, or that the plugin is suspended
// as the design says.
//
// Vectors. The descriptor, item, thrown-value and retry-after cases are
// named, table-driven records ([_descriptorVectors], [_itemVectors],
// [_thrownVectors], [_retryVectors]) so a later task can lift them into
// shared vector files. A descriptor vector's `expect` is `ok`,
// `invalid-descriptor <path> <reason>` (the gateway's refusal, exactly as it
// is logged) or `runtime <fault reason>` (refused at the bridge before any
// validator ran).
//
// Shortened limits, all public configuration: the per-call CPU budget is
// 500 ms instead of 2 s and the heap 32 MB (8 MB for the memory test)
// through `PluginRuntime(limits: SandboxLimits(...))`; the 30 s wall-clock
// deadline runs on an injected `WatchdogClock` the test advances; the host
// clock of the gateway is injected (`PluginGateway(now:)`). Tests that rely
// on a shortened limit say so in their title. Nothing else is shortened.
//
// Determinism: waits are on events (host requests arriving, futures), never
// on fixed delays. Run this file alone, never two `dart test` processes in
// this package at once.
@Tags(['security'])
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

// ===========================================================================
// Limits and constants.

/// The default sandbox of these tests: a runaway loop ends after 500 ms of
/// CPU instead of 2 s.
const _fast = SandboxLimits(
  memoryBytes: 32 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(milliseconds: 500),
);

/// A tiny heap and a CPU budget no test reaches: an allocation bomb must
/// trip the heap limit, never the CPU budget.
const _tinyHeap = SandboxLimits(
  memoryBytes: 8 << 20,
  stackBytes: 256 << 10,
  cpuBudget: Duration(seconds: 60),
);

const _texts = {PluginCapability.texts};

/// Plugin-supplied text that must never reach a host log entry, an error or
/// an observer event (descriptor secrets and probe strings carry it).
const _marker = 'SECRET';

/// The fixed host clock: 2026-12-10 12:00 UTC.
final _noon = DateTime.utc(2026, 12, 10, 12);

late Directory _dir;
var _n = 0;

String _sha(List<int> bytes) => hexOf(const DartSha256().hashSync(bytes).bytes);

// ===========================================================================
// The plugin.

/// The common part of every hostile plugin. `SEARCH[q.text]` and
/// `DOWNLOAD[id]` pick the behaviour; anything else answers well.
/// `trapRuns` counts executions of code the host must never run (getters,
/// traps, `toJSON`); `searchTexts({ text: 'trap-runs' })` reports it as the
/// page token `n<count>`.
const _base = r'''
var trapRuns = 0;
var calls = 0;
var SEARCH = Object.create(null);
var DOWNLOAD = Object.create(null);
function fmt(f) { return { format: f, sizeBytes: 1000 }; }
function item(id) {
  return { id: id, title: 'T ' + id, authors: ['A'], formats: [fmt('epub')] };
}
function page(items) { return { items: items }; }
function many(n) {
  var out = [];
  for (var i = 0; i < n; i++) out.push(item('i' + i));
  return out;
}
function file(extra) {
  var f = { url: 'https://example.org/f.epub', sizeBytes: 100 };
  if (extra) for (var k in extra) f[k] = extra[k];
  return f;
}
function desc(format, extra, fileExtra) {
  var d = { file: file(fileExtra), format: format };
  if (extra) for (var k in extra) d[k] = extra[k];
  return d;
}
function fail(code, message, options) {
  throw host.PluginError(code, message, options);
}
async function searchTexts(q, pageToken) {
  calls++;
  var f = SEARCH[q.text];
  if (f) return f(q, pageToken);
  if (q.text === 'trap-runs') {
    return { items: [item('t')], nextPage: 'n' + trapRuns };
  }
  return page([item('ok')]);
}
async function getTextDownload(id, format) {
  var f = DOWNLOAD[id];
  if (f) return f(format);
  return desc(format);
}
''';

/// The plugin source: [_base] plus one function per entry of [search] (body
/// of `function (q, pageToken)`) and [download] (body of
/// `function (format)`), and [extra] (other top-level code, such as the
/// audio entry points).
String _source({
  Map<String, String> search = const {},
  Map<String, String> download = const {},
  String extra = '',
}) {
  final b = StringBuffer(_base);
  for (final MapEntry(:key, :value) in search.entries) {
    b.writeln('SEARCH[${jsonEncode(key)}] = async function (q, pageToken) {');
    b.writeln(value);
    b.writeln('};');
  }
  for (final MapEntry(:key, :value) in download.entries) {
    b.writeln('DOWNLOAD[${jsonEncode(key)}] = async function (format) {');
    b.writeln(value);
    b.writeln('};');
  }
  b.writeln(extra);
  return b.toString();
}

/// Audio entry points, for plugins that also declare `search` and `source`.
const _audioEntryPoints = r'''
async function search(q, p) { return { items: [] }; }
async function getDetails(id) { return { id: id }; }
async function getDownload(id) {
  if (id === 'text-shaped') return desc('epub');
  return { files: [{ url: 'https://example.org/a.mp3', sizeBytes: 10, mimeType: 'audio/mpeg' }] };
}
''';

// ===========================================================================
// Fakes.

/// A watchdog clock whose time moves only when the test advances it.
final class _FakeClock implements WatchdogClock {
  Duration _now = Duration.zero;
  final _timers = <_FakeTimer>[];

  @override
  Duration get now => _now;

  @override
  Timer timer(Duration duration, void Function() callback) {
    final t = _FakeTimer(_now + duration, callback);
    _timers.add(t);
    return t;
  }

  /// Moves time forward by [by], firing due timers in order.
  void advance(Duration by) {
    final until = _now + by;
    while (true) {
      final due = _timers.where((t) => t.isActive && t.due <= until).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (due.isEmpty) break;
      final t = due.first;
      _now = t.due;
      t._fire();
    }
    _now = until;
    _timers.removeWhere((t) => !t.isActive);
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.due, this._callback);

  final Duration due;
  final void Function() _callback;
  bool _active = true;

  void _fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() => _active = false;
}

/// Holds every host request until the test answers it (never, by default).
final class _Dispatcher implements HostDispatcher {
  final requests = <HostRequest>[];
  final _held = <HostRequest, Completer<Object?>>{};
  final _arrived = StreamController<HostRequest>.broadcast();

  @override
  Future<Object?> dispatch(HostRequest request) {
    requests.add(request);
    final c = Completer<Object?>();
    _held[request] = c;
    _arrived.add(request);
    return c.future;
  }

  List<HostRequest> of(String pluginId) => [
    for (final r in requests)
      if (r.pluginId == pluginId) r,
  ];

  void answer(HostRequest r, Object? value) {
    final c = _held[r]!;
    if (!c.isCompleted) c.complete(value);
  }

  /// Completes when [pluginId] has made [count] requests in all.
  Future<void> waitFor(String pluginId, [int count = 1]) async {
    if (of(pluginId).length < count) {
      await _arrived.stream.firstWhere((_) => of(pluginId).length >= count);
    }
  }

  Future<void> close() => _arrived.close();
}

final class _Observer extends PluginCallObserver {
  final faults = <PluginFaultEvent>[];
  final started = <String>[];

  @override
  void callStarted(int callId, String entryPoint) => started.add(entryPoint);

  @override
  void faulted(PluginFaultEvent event) => faults.add(event);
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

final class _Net implements SyncConnectivity {
  bool online = true;

  @override
  Future<bool> isOnline() async => online;
}

// ===========================================================================
// Harness.

final class _Lab {
  _Lab() {
    scheduler = PluginScheduler(
      clock: clock,
      wallClock: () => now,
      observerFor: (id) => observers.putIfAbsent(id, _Observer.new),
      runtimeFactory: (bundle, observer) => PluginRuntime(
        bundle,
        limits: limits[bundle.pluginId] ?? _fast,
        hostDispatcher: dispatcher,
        logSink: sink,
        observer: observer,
        clock: clock,
        signInFlavour: SignInFlavour.open,
      ),
      signInFlavour: SignInFlavour.open,
    );
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: sink,
      secrets: secrets,
      now: () => now,
      connectivity: net,
    );
  }

  final clock = _FakeClock();
  final dispatcher = _Dispatcher();
  final sink = _Sink();
  final secrets = InMemorySecretRegistry();
  final table = GatewayPluginTable();
  final net = _Net();
  final observers = <String, _Observer>{};
  final limits = <String, SandboxLimits>{};
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  DateTime now = _noon;
  String? _neighbour;

  _Observer obs(String id) => observers[id]!;

  /// Installs [source] as plugin with the manifest [capabilities]; the
  /// gateway's directory says [declared] (defaults to the same).
  Future<String> install(
    String source, {
    Set<PluginCapability> capabilities = _texts,
    Set<PluginCapability>? declared,
    SandboxLimits? sandbox,
  }) async {
    final id = 'test.texts-abuse.p${_n++}';
    final file = File('${_dir.path}/$id.js')..writeAsStringSync(source);
    if (sandbox != null) limits[id] = sandbox;
    await scheduler.register(
      PluginBundle(
        pluginId: id,
        capabilities: capabilities,
        bundlePath: file.path,
        sha256: _sha(file.readAsBytesSync()),
        networkDomains: const ['example.org'],
      ),
    );
    table.put(
      GatewayPlugin(
        pluginId: id,
        capabilities: declared ?? capabilities,
        allowlist: DomainAllowlist.parse(const ['example.org']),
      ),
    );
    return id;
  }

  /// Unregisters [id] so its worker exits (keeps long tables cheap).
  Future<void> retire(String id) async {
    table.remove(id);
    await scheduler.remove(id);
  }

  /// The id of the well-behaved neighbour plugin (installed on first use).
  Future<String> neighbour() async => _neighbour ??= await install(_source());

  Future<void> dispose() async {
    await scheduler.dispose();
    await dispatcher.close();
  }
}

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

T _value<T>(GatewayResult<T> r) {
  expect(r, isA<GatewaySuccess<T>>(), reason: '$r');
  return (r as GatewaySuccess<T>).value;
}

PluginTextQuery _q(String text) => PluginTextQuery(text: text);

/// What `trapRuns` says in [id]'s current runtime.
Future<int> _trapRuns(_Lab lab, String id) async {
  final page = _value(await lab.gateway.searchTexts(id, _q('trap-runs')));
  return int.parse(page.nextPage!.substring(1));
}

/// [id] (and the neighbour) still answer both text entry points.
Future<void> _serves(_Lab lab, String id) async {
  final page = _value(await lab.gateway.searchTexts(id, _q('ok')));
  expect(page.items.single.id, 'ok');
  final d = _value(
    await lab.gateway.getTextDownload(id, 'plain', TextFormat.epub),
  );
  expect(d.file.url.toString(), 'https://example.org/f.epub');
  final n = await lab.neighbour();
  _value(await lab.gateway.searchTexts(n, _q('ok')));
}

/// Host-written log entries of [id] (the gateway's and the runtime's).
List<PluginLogEntry> _hostLog(_Lab lab, String id) => [
  for (final e in lab.sink.of(id))
    if (e.fromHost) e,
];

/// Nothing the host says about [id] (its log entries, fault events,
/// [error]) contains [_marker]. Entries the plugin logged itself are its own
/// text and are checked separately, after redaction.
void _noMarker(_Lab lab, String id, [GatewayError? error]) {
  for (final e in _hostLog(lab, id)) {
    expect(e.message, isNot(contains(_marker)), reason: e.message);
    expect(jsonEncode(e.fields), isNot(contains(_marker)));
  }
  for (final f in lab.obs(id).faults) {
    expect('${f.fault}', isNot(contains(_marker)));
    expect(f.fault.message, isNot(contains(_marker)));
  }
  if (error != null) {
    expect('$error', isNot(contains(_marker)));
    expect(error.message ?? '', isNot(contains(_marker)));
  }
}

// ===========================================================================
// Descriptor vectors (`getTextDownload(<name>, 'epub')`).

typedef _DescriptorVector = ({
  String name,
  String body,
  String expect,
  void Function(TextDownloadDescriptor d)? check,
});

_DescriptorVector _d(
  String name,
  String body,
  String expect, [
  void Function(TextDownloadDescriptor d)? check,
]) => (name: name, body: body, expect: expect, check: check);

String _invalid(String pathAndReason) => 'invalid-descriptor $pathAndReason';

/// `return desc(format, null, { url: <url> })`.
String _url(String jsUrl) => 'return desc(format, null, { url: $jsUrl });';

/// `return desc(format, null, { sizeBytes: <size> })`.
String _size(String jsSize) =>
    'return desc(format, null, { sizeBytes: $jsSize });';

/// `return desc(format, null, { headers: <headers> })`.
String _headers(String jsHeaders) =>
    'return desc(format, null, { headers: $jsHeaders });';

String _expiry(String jsExpiry) =>
    'return desc(format, { expiresAt: $jsExpiry });';

const _aKey =
    "{ scheme: 'aes-256-ctr', key: 'SECRETk3yAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' }";

final _descriptorVectors = <_DescriptorVector>[
  // -- Content keys and DRM fields: texts are DRM-free.
  _d(
    'key-object',
    'return desc(format, { contentKey: $_aKey });',
    _invalid('contentKey content-key-not-allowed'),
  ),
  for (final (name, js) in [
    ('key-empty-object', '{}'),
    ('key-empty-string', "''"),
    ('key-false', 'false'),
    ('key-zero', '0'),
    ('key-empty-array', '[]'),
  ])
    _d(
      name,
      'return desc(format, { contentKey: $js });',
      _invalid('contentKey content-key-not-allowed'),
    ),
  _d(
    'key-checked-first',
    "return desc(format, { contentKey: {}, format: 'pdf' }, "
        "{ url: 'https://evil.example/SECRET' });",
    _invalid('contentKey content-key-not-allowed'),
  ),
  _d('key-null', 'return desc(format, { contentKey: null });', 'ok'),
  _d(
    'key-inside-file-stripped',
    "return desc(format, null, { contentKey: $_aKey, iv: 'AAAAAAAAAAAAAAAAAAAAAA==' });",
    'ok',
  ),
  _d(
    'drm-fields-stripped',
    "return desc(format, { drm: { system: 'adept' }, license: 'SECRET', "
        "licenseUrl: 'https://evil.example/l', encryption: 'aes', "
        'ContentKey: {}, content_key: {}, contentkey: {} });',
    'ok',
  ),
  _d(
    'audio-shape-with-key',
    "return { files: [file({ mimeType: 'audio/mpeg' })], contentKey: $_aKey };",
    _invalid('contentKey content-key-not-allowed'),
  ),

  // -- One file only.
  _d(
    'two-files',
    'return { files: [file(), file()], format: format };',
    _invalid('files too-many'),
  ),
  _d(
    'one-file-list',
    "return { files: [file({ mimeType: 'audio/mpeg' })], format: format };",
    _invalid('files unexpected-field'),
  ),
  _d(
    'files-and-file',
    'return desc(format, { files: [file()] });',
    _invalid('files unexpected-field'),
  ),
  _d(
    'files-empty',
    'return desc(format, { files: [] });',
    _invalid('files unexpected-field'),
  ),
  _d(
    'files-object',
    'return desc(format, { files: {} });',
    _invalid('files unexpected-field'),
  ),
  _d('files-null', 'return desc(format, { files: null });', 'ok'),
  _d(
    'file-is-list',
    'return { file: [file(), file()], format: format };',
    _invalid('file not-an-object'),
  ),
  _d(
    'file-missing',
    'return { format: format };',
    _invalid('file missing-field'),
  ),
  _d('result-null', 'return null;', _invalid('missing-field')),
  _d('result-array', 'return [desc(format)];', _invalid('not-an-object')),
  _d(
    'result-string',
    "return 'https://example.org/f.epub';",
    _invalid('not-an-object'),
  ),

  // -- The file URL: HTTPS on the allowlist, nothing else.
  for (final (name, js, reason) in [
    (
      'url-off-allowlist',
      "'https://evil.example/SECRET.epub'",
      'url-not-allowed',
    ),
    ('url-subdomain', "'https://cdn.example.org/f.epub'", 'url-not-allowed'),
    (
      'url-suffix-trick',
      "'https://example.org.evil.example/f'",
      'url-not-allowed',
    ),
    (
      'url-punycode-lookalike',
      "'https://xn--exmple-cua.org/f'",
      'url-not-allowed',
    ),
    (
      'url-at-in-path',
      "'https://evil.example/@example.org/f'",
      'url-not-allowed',
    ),
    (
      'url-fragment-trick',
      "'https://evil.example#@example.org/'",
      'url-not-allowed',
    ),
    ('url-http', "'http://example.org/f.epub'", 'invalid-url'),
    ('url-ipv4', "'https://93.184.216.34/f.epub'", 'url-not-allowed'),
    ('url-ipv4-decimal', "'https://1572395042/f.epub'", 'url-not-allowed'),
    ('url-ipv6', "'https://[::1]/f.epub'", 'url-not-allowed'),
    ('url-userinfo', "'https://user:SECRET@example.org/f'", 'invalid-url'),
    ('url-empty-userinfo', "'https://@example.org/f'", 'invalid-url'),
    ('url-backslash', r"'https://evil.example\\@example.org/'", 'invalid-url'),
    ('url-port', "'https://example.org:8443/f'", 'invalid-url'),
    ('url-percent-host', "'https://example%2Eorg/f'", 'invalid-url'),
    ('url-data', "'data:application/epub+zip;base64,AAAA'", 'invalid-url'),
    ('url-file', "'file:///etc/passwd'", 'invalid-url'),
    ('url-javascript', "'javascript:alert(1)'", 'invalid-url'),
    ('url-ftp', "'ftp://example.org/f.epub'", 'invalid-url'),
    ('url-blob', "'blob:https://example.org/1'", 'invalid-url'),
    ('url-homograph', r"'https://ex\u0430mple.org/f'", 'invalid-url'),
    ('url-leading-space', "' https://example.org/f'", 'invalid-url'),
    ('url-newline', r"'https://example.org/f\n'", 'invalid-url'),
    ('url-too-long', "'https://example.org/' + 'a'.repeat(2100)", 'too-long'),
    ('url-number', '42', 'wrong-type'),
  ])
    _d(name, _url(js), _invalid('file.url $reason')),
  _d(
    'url-missing',
    'return { file: { sizeBytes: 1 }, format: format };',
    _invalid('file.url missing-field'),
  ),
  _d(
    'url-port-443',
    _url("'https://example.org:443/f.epub'"),
    'ok',
    (d) => expect(d.file.url.host, 'example.org'),
  ),
  _d(
    'url-upper-case',
    _url("'HTTPS://EXAMPLE.ORG/F.epub'"),
    'ok',
    (d) => expect(d.file.url.host, 'example.org'),
  ),
  _d(
    'url-redirect-looking',
    _url(
      "'https://example.org/r?to=https://evil.example/f&next=//evil.example'",
    ),
    'ok',
    (d) => expect(d.file.url.host, 'example.org'),
  ),

  // -- The format: exactly the requested one.
  for (final (name, js, reason) in [
    ('format-pdf', "'pdf'", 'unknown-value'),
    ('format-upper', "'EPUB'", 'unknown-value'),
    ('format-padded', "' epub'", 'unknown-value'),
    ('format-trailing', "'epub '", 'unknown-value'),
    ('format-nul', r"'epub\u0000'", 'unknown-value'),
    ('format-empty', "''", 'unknown-value'),
    ('format-txt-for-epub', "'txt'", 'format-mismatch'),
    ('format-mobi-for-epub', "'mobi'", 'format-mismatch'),
    ('format-list', "['epub']", 'wrong-type'),
    ('format-number', '1', 'wrong-type'),
  ])
    _d(name, 'return desc($js);', _invalid('format $reason')),
  _d(
    'format-missing',
    'return { file: file() };',
    _invalid('format missing-field'),
  ),

  // -- The size: 1..100 MiB when given.
  _d(
    'size-ceiling',
    _size('100 * 1024 * 1024'),
    'ok',
    (d) => expect(d.file.sizeBytes, ContractLimits.maxTextDownloadBytes),
  ),
  for (final (name, js, reason) in [
    ('size-over-ceiling', '100 * 1024 * 1024 + 1', 'out-of-range'),
    ('size-zero', '0', 'out-of-range'),
    ('size-negative', '-1', 'out-of-range'),
    ('size-fraction', '1.5', 'out-of-range'),
    ('size-2-pow-53', 'Math.pow(2, 53)', 'out-of-range'),
    ('size-max-value', 'Number.MAX_VALUE', 'out-of-range'),
    ('size-string', "'100'", 'wrong-type'),
    ('size-object', '{}', 'wrong-type'),
  ])
    _d(name, _size(js), _invalid('file.sizeBytes $reason')),
  _d(
    'size-missing',
    "return { file: { url: 'https://example.org/f.epub' }, format: format };",
    'ok',
    (d) => expect(d.file.sizeBytes, isNull),
  ),
  _d(
    'size-exponent',
    _size('1e3'),
    'ok',
    (d) => expect(d.file.sizeBytes, 1000),
  ),

  // -- Request headers.
  for (final name in [
    'host',
    'Content-Length',
    'connection',
    'transfer-encoding',
    'range',
    'Proxy-Authorization',
    'proxy-anything',
  ])
    _d(
      'header-forbidden-${name.toLowerCase()}',
      _headers("{ '$name': 'SECRET-value' }"),
      _invalid('file.headers[0] forbidden-header'),
    ),
  _d(
    'header-second-forbidden',
    _headers("{ 'x-a': 'SECRET-a1', host: 'SECRET-h' }"),
    _invalid('file.headers[1] forbidden-header'),
  ),
  _d(
    'header-17',
    "var h = {}; for (var i = 0; i < 17; i++) h['x-h' + i] = 'SECRET-v' + i; "
        'return desc(format, null, { headers: h });',
    _invalid('file.headers too-many'),
  ),
  _d(
    'header-16',
    "var h = {}; for (var i = 0; i < 16; i++) h['x-h' + i] = 'v' + i; "
        'return desc(format, null, { headers: h });',
    'ok',
    (d) => expect(d.file.headers, hasLength(16)),
  ),
  for (final (name, js, reason) in [
    ('header-value-4097', "{ 'x-a': 'SECRET'.repeat(683) }", 'too-long'),
    ('header-name-65', "{ ['x'.repeat(65)]: 'v' }", 'too-long'),
    (
      'header-crlf',
      r"{ 'x-a': 'SECRET\r\nX-Injected: 1' }",
      'invalid-encoding',
    ),
    ('header-lf', r"{ 'x-a': 'SECRET\nb' }", 'invalid-encoding'),
    ('header-nul', r"{ 'x-a': 'SECRET\u0000' }", 'invalid-encoding'),
    ('header-non-ascii', r"{ 'x-a': 'SECRET caf\u00E9' }", 'invalid-encoding'),
    ('header-leading-space', "{ 'x-a': ' SECRET' }", 'invalid-encoding'),
    ('header-name-space', "{ 'X Token': 'SECRET' }", 'invalid-encoding'),
    ('header-name-colon', "{ 'X-Token:': 'SECRET' }", 'invalid-encoding'),
    ('header-number', "{ 'x-a': 1 }", 'wrong-type'),
    ('header-empty-value', "{ 'x-a': '' }", 'empty'),
    ('header-empty-name', "{ '': 'SECRET' }", 'empty'),
  ])
    _d(name, _headers(js), _invalid('file.headers[0] $reason')),
  _d(
    'header-case-duplicate',
    _headers("{ 'X-A': 'SECRET-1', 'x-a': 'SECRET-2' }"),
    _invalid('file.headers[1] duplicate-id'),
  ),
  _d(
    'header-list',
    _headers("['x-a', 'SECRET']"),
    _invalid('file.headers wrong-type'),
  ),

  // -- sha256.
  _d(
    'sha-bad',
    "return desc(format, null, { sha256: 'zz' });",
    _invalid('file.sha256 invalid-encoding'),
  ),
  _d(
    'sha-upper-case',
    "return desc(format, null, { sha256: 'AB'.repeat(32) });",
    'ok',
    (d) => expect(d.file.sha256, 'ab' * 32),
  ),
  _d(
    'sha-number',
    'return desc(format, null, { sha256: 1 });',
    _invalid('file.sha256 wrong-type'),
  ),

  // -- expiresAt.
  _d(
    'expiry-past',
    _expiry("'2026-12-10T11:00:00Z'"),
    'ok',
    (d) => expect(d.needsRefresh(_noon), isTrue),
  ),
  _d(
    'expiry-far-future',
    _expiry("'2999-12-31T23:59:59Z'"),
    'ok',
    (d) => expect(d.needsRefresh(_noon), isFalse),
  ),
  _d(
    'expiry-offset',
    _expiry("'2026-12-10T14:00:00+02:00'"),
    'ok',
    (d) => expect(d.expiresAt, _noon),
  ),
  for (final (name, js, reason) in [
    ('expiry-year-3000', "'3000-01-01T00:00:00Z'", 'invalid-date'),
    ('expiry-words', "'tomorrow'", 'invalid-date'),
    ('expiry-no-zone', "'2026-12-10T12:00:00'", 'invalid-date'),
    ('expiry-feb-30', "'2027-02-30T12:00:00Z'", 'invalid-date'),
    ('expiry-leap-second', "'2026-12-31T23:59:60Z'", 'invalid-date'),
    ('expiry-huge', "'2026-12-10T12:00:00Z'.repeat(5000)", 'invalid-date'),
    ('expiry-number', '1765368000', 'wrong-type'),
  ])
    _d(name, _expiry(js), _invalid('expiresAt $reason')),

  // -- Unknown fields are ignored and do not reach the caller.
  _d(
    'extra-fields-stripped',
    "return desc(format, { extra: { a: 1 }, kind: 'audio', "
        "mimeType: 'audio/mpeg', handle: 'fd:3' });",
    'ok',
  ),

  // -- Object tricks: what crosses the bridge is one plain JSON snapshot.
  _d(
    'proto-own-key',
    'var d = JSON.parse(\'{"__proto__": {"contentKey": {}}}\'); '
        'd.file = file(); d.format = format; return d;',
    'ok',
  ),
  _d(
    'proto-polluted',
    'Object.prototype.contentKey = {}; Object.prototype.files = [1, 2]; '
        'try { return desc(format); } '
        'finally { delete Object.prototype.contentKey; '
        'delete Object.prototype.files; }',
    'ok',
  ),
  _d(
    'proto-inherited-key',
    'var d = Object.create({ contentKey: {} }); d.file = file(); '
        'd.format = format; return d;',
    'runtime invalid-output',
  ),
  _d(
    'proto-null',
    'var d = Object.create(null); d.file = file(); d.format = format; '
        'return d;',
    'ok',
  ),
  _d(
    'getter-throws',
    'var d = desc(format); Object.defineProperty(d, "format", '
        '{ get: function () { trapRuns++; throw new Error("x"); }, '
        'enumerable: true }); return d;',
    'runtime invalid-output',
  ),
  _d(
    'getter-flips-url',
    'var n = 0; var f = file(); Object.defineProperty(f, "url", '
        '{ get: function () { trapRuns++; return n++ ? '
        '"https://evil.example/f" : "https://example.org/f"; }, '
        'enumerable: true }); return { file: f, format: format };',
    'runtime invalid-output',
  ),
  _d(
    'getter-content-key',
    'var d = desc(format); Object.defineProperty(d, "contentKey", '
        '{ get: function () { trapRuns++; return undefined; }, '
        'enumerable: true }); return d;',
    'runtime invalid-output',
  ),
  _d(
    'non-enumerable-content-key',
    'var d = desc(format); Object.defineProperty(d, "contentKey", '
        '{ value: {}, enumerable: false }); return d;',
    'ok',
  ),
  _d(
    'proxy',
    'return new Proxy(desc(format), { get: function (t, k) '
        '{ if (k !== "then") trapRuns++; return t[k]; }, ownKeys: function (t) '
        '{ trapRuns++; return Reflect.ownKeys(t); } });',
    'runtime invalid-output',
  ),
  _d(
    'proxy-file',
    'return { file: new Proxy(file(), {}), format: format };',
    'runtime invalid-output',
  ),
  _d(
    'to-json',
    'var d = desc(format); d.toJSON = function () { trapRuns++; '
        'return { contentKey: {} }; }; return d;',
    'runtime invalid-output',
  ),
  _d(
    'keys-10000-ignored',
    'var d = desc(format); for (var i = 0; i < 10000; i++) d["k" + i] = i; '
        'return d;',
    'ok',
  ),
  _d(
    'keys-over-2mb',
    'var d = desc(format); for (var i = 0; i < 200000; i++) d["key" + i] = i; '
        'return d;',
    'runtime output-limit',
  ),
  _d(
    'cyclic',
    'var d = desc(format); d.file.self = d; return d;',
    'runtime invalid-output',
  ),
  _d(
    'sparse-files',
    'var a = []; a[2] = file(); return { files: a, format: format };',
    'runtime invalid-output',
  ),
  _d(
    'typed-array-sha',
    'return desc(format, null, { sha256: new Uint8Array(32) });',
    'runtime invalid-output',
  ),
  _d(
    'symbol-key',
    'var d = desc(format); d[Symbol("contentKey")] = {}; return d;',
    'runtime invalid-output',
  ),
  _d('symbol-value', 'return desc(Symbol("epub"));', 'runtime invalid-output'),
  _d(
    'bigint-size',
    'return desc(format, null, { sizeBytes: 100n });',
    'runtime invalid-output',
  ),
  _d(
    'nan-size',
    'return desc(format, null, { sizeBytes: NaN });',
    'runtime invalid-output',
  ),
  _d(
    'infinite-size',
    'return desc(format, null, { sizeBytes: Infinity });',
    'runtime invalid-output',
  ),
  _d(
    'date-expiry',
    'return desc(format, { expiresAt: new Date(0) });',
    'runtime invalid-output',
  ),
  _d(
    'class-instance',
    'class D { constructor(f) { this.file = file(); this.format = f; } } '
        'return new D(format);',
    'runtime invalid-output',
  ),
  _d(
    'map-file',
    'return { file: new Map([["url", "https://example.org/f"]]), '
        'format: format };',
    'runtime invalid-output',
  ),
  _d(
    'function-key',
    'return desc(format, { contentKey: function () { trapRuns++; } });',
    'runtime invalid-output',
  ),
  _d('undefined-key', 'return desc(format, { contentKey: undefined });', 'ok'),
  _d('frozen', 'return Object.freeze(desc(format));', 'ok'),
];

// ===========================================================================
// Text item vectors (`searchTexts({ text: <name> })` answers
// `{ items: [<item>, item('anchor')] }`).

typedef _ItemVector = ({
  String name,
  String item,
  bool kept,
  List<String> issues,
  void Function(TextItem item)? check,
});

_ItemVector _i(
  String name,
  String item, {
  required bool kept,
  List<String> issues = const [],
  void Function(TextItem item)? check,
}) => (name: name, item: item, kept: kept, issues: issues, check: check);

/// `item('x')` with [field] set to [js].
String _with(String field, String js) =>
    "(function () { var i = item('x'); i[${jsonEncode(field)}] = $js; "
    'return i; })()';

String _dropped(String pathAndReason) => 'item-dropped items[0]$pathAndReason';

final _itemVectors = <_ItemVector>[
  // -- Texts are free: no price, availability or cost.
  for (final (name, js) in [
    ('price-object', "{ amount: 1, currency: 'USD' }"),
    ('price-zero', '0'),
    ('price-false', 'false'),
    ('price-string', "'free'"),
  ])
    _i(
      name,
      _with('price', js),
      kept: false,
      issues: [_dropped('.price unsupported-availability')],
    ),
  for (final (name, js) in [
    ('availability-credits', '{ credits: 1 }'),
    ('availability-free', "'free'"),
    ('availability-owned', "'owned'"),
  ])
    _i(
      name,
      _with('availability', js),
      kept: false,
      issues: [_dropped('.availability unsupported-availability')],
    ),
  _i('price-null', _with('price', 'null'), kept: true),
  _i(
    'cost-fields-stripped',
    "(function () { var i = item('x'); i.credits = 1; i.cost = 5; "
        "i.creditCost = 2; i.acquire = [{ method: 'credit' }]; "
        "i.purchaseUrl = 'https://evil.example/buy'; return i; })()",
    kept: true,
  ),
  _i(
    'format-price-stripped',
    _with('formats', "[{ format: 'epub', price: 3, credits: 1 }]"),
    kept: true,
    check: (i) => expect(i.formats.single.format, TextFormat.epub),
  ),

  // -- Ids are opaque, bounded and unchanged by sanitising.
  for (final (name, js) in [
    ('id-nul', r"'a\u0000b'"),
    ('id-newline', r"'a\nb'"),
    ('id-bidi', r"'\u202Eab'"),
    ('id-zero-width', r"'a\u200Bb'"),
    ('id-leading-space', "' a'"),
    ('id-257', "'i'.repeat(257)"),
    ('id-empty', "''"),
  ])
    _i(
      name,
      _with('id', js),
      kept: false,
      issues: [_dropped('.id invalid-id')],
    ),
  _i(
    'id-number',
    _with('id', '5'),
    kept: false,
    issues: [_dropped('.id wrong-type')],
  ),
  _i(
    'id-missing',
    _with('id', 'null'),
    kept: false,
    issues: [_dropped('.id missing-field')],
  ),
  _i(
    'id-256',
    _with('id', "'i'.repeat(256)"),
    kept: true,
    check: (i) => expect(i.id, 'i' * 256),
  ),

  // -- Formats.
  _i(
    'formats-empty',
    _with('formats', '[]'),
    kept: false,
    issues: [_dropped('.formats empty')],
  ),
  _i(
    'formats-missing',
    _with('formats', 'null'),
    kept: false,
    issues: [_dropped('.formats missing-field')],
  ),
  _i(
    'formats-string',
    _with('formats', "'epub'"),
    kept: false,
    issues: [_dropped('.formats not-a-list')],
  ),
  _i(
    'formats-unknown-only',
    _with('formats', "[fmt('pdf'), fmt('azw3')]"),
    kept: false,
    issues: [_dropped('.formats empty')],
  ),
  _i(
    'formats-not-objects',
    _with('formats', "['epub', 'txt']"),
    kept: false,
    issues: [_dropped('.formats empty')],
  ),
  _i(
    'formats-wrong-case',
    _with('formats', "[fmt('EPUB'), fmt('txt')]"),
    kept: true,
    issues: ['field-dropped items[0].formats[0] unknown-value'],
    check: (i) => expect(i.formats.single.format, TextFormat.txt),
  ),
  _i(
    'formats-padded',
    _with('formats', "[fmt(' epub'), fmt('epub')]"),
    kept: true,
    issues: ['field-dropped items[0].formats[0] unknown-value'],
    check: (i) => expect(i.formats.single.format, TextFormat.epub),
  ),
  _i(
    'formats-duplicate',
    _with('formats', "[fmt('epub'), fmt('epub')]"),
    kept: true,
    issues: ['field-dropped items[0].formats[1] duplicate-id'],
    check: (i) => expect(i.formats, hasLength(1)),
  ),
  _i(
    'formats-oversize-junk-first',
    _with(
      'formats',
      '(function () { var a = []; for (var i = 0; i < 16; i++) '
          "a.push(fmt('pdf')); a.push(fmt('epub')); return a; })()",
    ),
    kept: false,
    issues: [_dropped('.formats empty')],
  ),
  _i(
    'formats-oversize-repeats',
    _with(
      'formats',
      '(function () { var a = []; for (var i = 0; i < 1000; i++) '
          "a.push(fmt('epub')); return a; })()",
    ),
    kept: true,
    issues: [
      for (var j = 1; j <= 5; j++)
        'field-dropped items[0].formats[$j] duplicate-id',
    ],
    check: (i) => expect(i.formats, hasLength(1)),
  ),
  for (final (name, js, reason) in [
    ('format-size-negative', '-1', 'out-of-range'),
    ('format-size-fraction', '1.5', 'out-of-range'),
    ('format-size-2-pow-53', 'Math.pow(2, 53)', 'out-of-range'),
    ('format-size-string', "'5'", 'wrong-type'),
  ])
    _i(
      name,
      _with('formats', "[{ format: 'epub', sizeBytes: $js }]"),
      kept: true,
      issues: ['field-dropped items[0].formats[0].sizeBytes $reason'],
      check: (i) => expect(i.formats.single.sizeBytes, isNull),
    ),
  _i(
    'format-label-html',
    _with('formats', "[{ format: 'epub', label: '<script>x()</script>' }]"),
    kept: true,
    check: (i) => expect(i.formats.single.label, '<script>x()</script>'),
  ),
  _i(
    'format-label-101',
    _with('formats', "[{ format: 'epub', label: 'l'.repeat(101) }]"),
    kept: true,
    issues: ['field-dropped items[0].formats[0].label too-long'],
    check: (i) => expect(i.formats.single.label, isNull),
  ),

  // -- Display text: plain text, sanitised, bounded.
  _i(
    'title-html',
    _with('title', "'<img src=x onerror=alert(1)>'"),
    kept: true,
    check: (i) => expect(i.title, '<img src=x onerror=alert(1)>'),
  ),
  _i(
    'title-bidi',
    _with('title', r"'abc\u202Egnp.exe\u2066x\u2069'"),
    kept: true,
    check: (i) => expect(i.title, 'abcgnp.exex'),
  ),
  _i(
    'title-invisible',
    _with('title', r"'a\u200Bb\uFEFFc\u00ADd\u{E0041}e'"),
    kept: true,
    check: (i) => expect(i.title, 'abcde'),
  ),
  _i(
    'title-line-breaks',
    _with('title', r"'a\nb\tc\r\nd\u2028e'"),
    kept: true,
    check: (i) => expect(i.title, 'a b c de'),
  ),
  _i(
    'title-only-controls',
    _with('title', r"'\u0000\u202E\u200B '"),
    kept: false,
    issues: [_dropped('.title empty')],
  ),
  _i(
    'title-301',
    _with('title', "'x'.repeat(301)"),
    kept: false,
    issues: [_dropped('.title too-long')],
  ),
  _i(
    'title-300-astral',
    _with('title', r"'\u{1F600}'.repeat(300)"),
    kept: true,
    check: (i) => expect(i.title.runes, hasLength(300)),
  ),
  _i(
    'title-number',
    _with('title', '5'),
    kept: false,
    issues: [_dropped('.title wrong-type')],
  ),
  _i(
    'authors-html-and-bidi',
    _with('authors', r"['<b>Bram</b>', '\u202EStoker']"),
    kept: true,
    check: (i) => expect(i.authors, ['<b>Bram</b>', 'Stoker']),
  ),
  _i(
    'authors-string',
    _with('authors', "'Bram'"),
    kept: false,
    issues: [_dropped('.authors not-a-list')],
  ),
  _i(
    'authors-201',
    _with('authors', "['a'.repeat(201), 'B']"),
    kept: true,
    issues: ['field-dropped items[0].authors[0] too-long'],
    check: (i) => expect(i.authors, ['B']),
  ),
  _i(
    'authors-25',
    _with(
      'authors',
      '(function () { var a = []; for (var i = 0; i < 25; i++) '
          "a.push('A' + i); return a; })()",
    ),
    kept: true,
    issues: ['truncated items[0].authors too-many'],
    check: (i) => expect(i.authors, hasLength(ContractLimits.maxPeople)),
  ),

  // -- Language.
  _i(
    'language-canonical',
    _with('language', "'EN-us'"),
    kept: true,
    check: (i) => expect(i.language, 'en-US'),
  ),
  for (final (name, js) in [
    ('language-words', "'english!'"),
    ('language-long', "'en-' + 'abcdefgh-'.repeat(5) + 'x'"),
    ('language-extension', "'en-u-ca-gregory'"),
    ('language-empty', "''"),
  ])
    _i(
      name,
      _with('language', js),
      kept: true,
      issues: ['field-dropped items[0].language invalid-language'],
      check: (i) => expect(i.language, isNull),
    ),
  _i(
    'language-number',
    _with('language', '5'),
    kept: true,
    issues: ['field-dropped items[0].language wrong-type'],
    check: (i) => expect(i.language, isNull),
  ),

  // -- Text items have no cover field: anything like one is ignored.
  _i(
    'cover-fields-stripped',
    "(function () { var i = item('x'); "
        "i.coverUrl = 'https://evil.example/SECRET.jpg'; "
        "i.cover = { url: 'javascript:alert(1)' }; return i; })()",
    kept: true,
  ),

  // -- Not an item at all.
  _i(
    'item-string',
    "'x'",
    kept: false,
    issues: ['item-dropped items[0] not-an-object'],
  ),
  _i(
    'item-null',
    'null',
    kept: false,
    issues: ['item-dropped items[0] not-an-object'],
  ),
];

// ===========================================================================
// Thrown values (`searchTexts({ text: <name> })` throws).

typedef _ThrownVector = ({String name, String body});

const _thrownVectors = <_ThrownVector>[
  (name: 'throw-string', body: "throw 'boom';"),
  (name: 'throw-number', body: 'throw 42;'),
  (name: 'throw-null', body: 'throw null;'),
  (name: 'throw-undefined', body: 'throw undefined;'),
  (name: 'throw-symbol', body: "throw Symbol('s');"),
  (name: 'throw-bigint', body: 'throw 10n;'),
  (
    name: 'throw-error-shaped-object',
    body:
        "throw { name: 'PluginError', code: 'rate-limited', "
        "retryAfterSeconds: 1, message: 'm' };",
  ),
  (name: 'throw-huge-error', body: "throw new Error('x'.repeat(1000000));"),
  (
    name: 'throw-error-hostile-getters',
    body:
        "var e = new Error('x'); "
        "['message', 'name', 'stack', 'code'].forEach(function (k) { "
        'Object.defineProperty(e, k, { get: function () { trapRuns++; '
        'while (true) {} } }); }); throw e;',
  ),
  (
    name: 'throw-proxy',
    body:
        'throw new Proxy(new Error("x"), { get: function () '
        '{ trapRuns++; return "rate-limited"; } });',
  ),
  (
    name: 'throw-fake-plugin-error',
    body:
        'var e = Object.create(host.PluginError.prototype); '
        "e.code = 'rate-limited'; e.retryAfterSeconds = 1; throw e;",
  ),
  (
    name: 'throw-error-with-code',
    body: "var e = new Error('x'); e.code = 'network'; throw e;",
  ),
  (name: 'throw-plugin-fault', body: "fail('plugin-fault', 'x');"),
  (name: 'throw-after-await', body: "await null; throw 'late';"),
  (name: 'reject-never-error', body: 'return Promise.reject(undefined);'),
];

// ===========================================================================
// Rate-limit answers (`searchTexts({ text: 'rate' })` throws
// `rate-limited` with the given `retryAfterSeconds`).

typedef _RetryVector = ({String name, String js, int? reported, Duration lock});

const _retryVectors = <_RetryVector>[
  (name: 'retry-30', js: '30', reported: 30, lock: Duration(seconds: 30)),
  (name: 'retry-zero', js: '0', reported: 0, lock: Duration.zero),
  (name: 'retry-fraction', js: '0.2', reported: 1, lock: Duration(seconds: 1)),
  (
    name: 'retry-negative',
    js: '-5',
    reported: null,
    lock: gatewayDefaultBackoff,
  ),
  (
    name: 'retry-huge',
    js: '1e12',
    reported: maxPluginRetryAfterSeconds,
    lock: Duration(seconds: maxPluginRetryAfterSeconds),
  ),
  (
    name: 'retry-max-value',
    js: 'Number.MAX_VALUE',
    reported: maxPluginRetryAfterSeconds,
    lock: Duration(seconds: maxPluginRetryAfterSeconds),
  ),
  (
    name: 'retry-infinity',
    js: 'Infinity',
    reported: null,
    lock: gatewayDefaultBackoff,
  ),
  (name: 'retry-nan', js: 'NaN', reported: null, lock: gatewayDefaultBackoff),
];

// ===========================================================================

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('golpo-texts-abuse-');
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('getTextDownload descriptor vectors', () {
    late _Lab lab;
    setUpAll(() => lab = _Lab());
    tearDownAll(() => lab.dispose());

    for (final v in _descriptorVectors) {
      test('${v.name}: ${v.expect}', () async {
        final id = await lab.install(_source(download: {v.name: v.body}));
        final result = await lab.gateway.getTextDownload(
          id,
          v.name,
          TextFormat.epub,
        );
        final faults = lab.obs(id).faults;
        if (v.expect == 'ok') {
          final d = _value(result);
          expect(d.format, TextFormat.epub);
          expect(d.file.url.host, 'example.org');
          v.check?.call(d);
          expect(faults, isEmpty);
          expect([
            for (final e in _hostLog(lab, id))
              if (e.level == PluginLogLevel.error) e,
          ], isEmpty);
        } else if (v.expect.startsWith('invalid-descriptor ')) {
          final e = _error(result);
          expect(e.code, GatewayErrorCode.pluginFault);
          expect(e.reason, 'invalid-descriptor');
          expect(e.message, isNull);
          // One error entry, field names only.
          final log = _hostLog(lab, id).single;
          expect(log.level, PluginLogLevel.error);
          expect(log.entryPoint, 'getTextDownload');
          expect(log.message, 'getTextDownload result refused: ${v.expect}');
          // Counted once, as a host-detected fault.
          expect(faults, hasLength(1));
          expect(faults.single.hostDetected, isTrue);
          expect(
            faults.single.fault.reason,
            PluginFaultReason.invalidDescriptor,
          );
          expect(faults.single.fault.message, v.expect);
          expect(faults.single.runtimeDiscarded, isFalse);
          _noMarker(lab, id, e);
        } else {
          final reason = v.expect.substring('runtime '.length);
          final e = _error(result);
          expect(e.code, GatewayErrorCode.pluginFault);
          expect(e.reason, reason);
          // Refused at the bridge: the validator never saw it.
          expect([
            for (final l in _hostLog(lab, id))
              if (l.message.contains('result refused')) l,
          ], isEmpty);
          expect(faults, hasLength(1));
          expect(faults.single.hostDetected, isFalse);
          expect(faults.single.fault.reason.wireName, reason);
          expect(faults.single.runtimeDiscarded, isFalse);
          expect(await _trapRuns(lab, id), 0, reason: 'no plugin code ran');
          _noMarker(lab, id, e);
        }
        expect(lab.scheduler.suspensionOf(id), isNull);
        await _serves(lab, id);
        await lab.retire(id);
      });
    }
  });

  group('searchTexts item vectors (dropped items are not faults)', () {
    late _Lab lab;
    late String id;
    setUpAll(() async {
      lab = _Lab();
      id = await lab.install(
        _source(
          search: {
            for (final v in _itemVectors)
              v.name: "return page([${v.item}, item('anchor')]);",
          },
        ),
      );
    });
    tearDownAll(() => lab.dispose());

    for (final v in _itemVectors) {
      test('${v.name}: ${v.kept ? 'kept' : 'dropped'}'
          '${v.issues.isEmpty ? '' : ', ${v.issues.first}'}', () async {
        final before = lab.sink.of(id).length;
        final result = await lab.gateway.searchTexts(id, _q(v.name));
        final page = _value(result);
        expect(page.items.last.id, 'anchor');
        expect(page.items, hasLength(v.kept ? 2 : 1));
        if (v.kept) v.check?.call(page.items.first);
        final entries = lab.sink.of(id).sublist(before);
        if (v.issues.isEmpty) {
          expect(entries, isEmpty);
          expect((result as GatewaySuccess).issueCount, 0);
        } else {
          final log = entries.single;
          expect(log.level, PluginLogLevel.warn);
          expect(log.fromHost, isTrue);
          expect(log.fields!['first'], v.issues);
          expect(jsonEncode(log.fields), isNot(contains(_marker)));
          expect(log.message, isNot(contains(_marker)));
        }
        expect(lab.obs(id).faults, isEmpty);
        expect(lab.scheduler.suspensionOf(id), isNull);
      });
    }

    test('a duplicated id drops the later item only', () async {
      final lab = _Lab();
      addTearDown(lab.dispose);
      final id = await lab.install(
        _source(search: {'dup': "return page([item('d'), item('d')]);"}),
      );
      final page = _value(await lab.gateway.searchTexts(id, _q('dup')));
      expect(page.items.map((i) => i.id), ['d']);
      expect(lab.sink.of(id).single.fields!['first'], [
        'item-dropped items[1] duplicate-id',
      ]);
      expect(lab.obs(id).faults, isEmpty);
    });

    test(
      'a listing may show a size above the 100 MiB download ceiling '
      '(observation: the item contract bounds sizes only by 2^53 - 1)',
      () async {
        final lab = _Lab();
        addTearDown(lab.dispose);
        final id = await lab.install(
          _source(
            search: {
              'big':
                  "return page([{ id: 'b', title: 't', authors: ['a'], "
                  "formats: [{ format: 'epub', sizeBytes: 9e15 }] }]);",
            },
          ),
        );
        final page = _value(await lab.gateway.searchTexts(id, _q('big')));
        expect(page.items.single.formats.single.sizeBytes, 9000000000000000);
      },
    );
  });

  group('hostile searchTexts', () {
    late _Lab lab;
    setUp(() => lab = _Lab());
    tearDown(() => lab.dispose());

    for (final (shape, body) in [
      ('loop', 'while (true) {}'),
      ('loop-after-await', 'await null; for (;;) {}'),
      ('loop-in-catch', 'for (;;) { try { while (true) {} } catch (e) {} }'),
    ]) {
      test('$shape: cpu-limit plugin-fault, runtime discarded, a neighbour '
          'answers meanwhile, the next call works (CPU budget shortened to '
          '500 ms through SandboxLimits)', () async {
        final id = await lab.install(_source(search: {shape: body}));
        final n = await lab.neighbour();
        final hostile = lab.gateway.searchTexts(id, _q(shape));
        _value(await lab.gateway.searchTexts(n, _q('ok')));
        final e = _error(await hostile);
        expect(e.code, GatewayErrorCode.pluginFault);
        expect(e.reason, 'cpu-limit');
        expect(e.entryPoint, 'searchTexts');
        final fault = lab.obs(id).faults.single;
        expect(fault.fault.reason, PluginFaultReason.cpuLimit);
        expect(fault.runtimeDiscarded, isTrue);
        expect(lab.clock.now, Duration.zero, reason: 'no deadline needed');
        expect(
          lab.sink
              .of(id)
              .where(
                (l) =>
                    l.level == PluginLogLevel.warn &&
                    l.message.contains('dropped or cut'),
              ),
          isEmpty,
        );
        await _serves(lab, id);
        expect(lab.scheduler.suspensionOf(id), isNull);
      });
    }

    test('awaiting a host call that never answers: timeout at exactly the '
        '30 s wall-clock deadline (fake watchdog clock), the held request is '
        'aborted, a late answer goes nowhere', () async {
      final id = await lab.install(
        _source(
          search: {
            'hang': "await host.storage.get('k'); return page([item('late')]);",
          },
        ),
      );
      var done = false;
      final call = lab.gateway.searchTexts(id, _q('hang'));
      unawaited(call.then((_) => done = true));
      await lab.dispatcher.waitFor(id);
      lab.clock.advance(pluginCallDeadline - const Duration(milliseconds: 1));
      await pumpEventQueue();
      expect(done, isFalse);
      lab.clock.advance(const Duration(milliseconds: 1));
      final e = _error(await call);
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'timeout');
      final request = lab.dispatcher.of(id).single;
      expect(request.cancellation.isCancelled, isTrue);
      lab.dispatcher.answer(request, 'v');
      expect(lab.obs(id).faults.single.fault.reason, PluginFaultReason.timeout);
      final page = _value(await lab.gateway.searchTexts(id, _q('ok')));
      expect(page.items.single.id, 'ok');
    });

    test('a promise that can never settle (nothing pending) times out at '
        'once, without the deadline', () async {
      final id = await lab.install(
        _source(search: {'never': 'return new Promise(function () {});'}),
      );
      final e = _error(await lab.gateway.searchTexts(id, _q('never')));
      expect(e.reason, 'timeout');
      expect(lab.clock.now, Duration.zero);
      await _serves(lab, id);
    });

    for (final (shape, body) in [
      (
        '3mb-padding',
        "return { items: [item('a')], pad: 'x'.repeat(3 * 1024 * 1024) };",
      ),
      (
        '3mb-titles',
        "var a = many(600); a.forEach(function (i) { i.title = 't'.repeat(5000); }); return page(a);",
      ),
      (
        '3mb-utf8',
        r"return page([{ id: 'u', title: '\u20AC'.repeat(1100000), authors: ['a'], formats: [fmt('epub')] }]);",
      ),
      ('10000-items', 'return page(many(10000));'),
      (
        '10000-items-next-page',
        "return { items: many(10000), nextPage: 'p2' };",
      ),
      (
        'deep-nesting',
        "var o = {}; var c = o; for (var i = 0; i < 1000; i++) { c.n = {}; c = c.n; } var it = item('d'); it.extra = o; return page([it]);",
      ),
    ]) {
      test('$shape: output-limit plugin-fault at the bridge, nothing '
          'delivered or validated, runtime kept', () async {
        final id = await lab.install(_source(search: {shape: body}));
        final e = _error(await lab.gateway.searchTexts(id, _q(shape)));
        expect(e.code, GatewayErrorCode.pluginFault);
        expect(e.reason, 'output-limit');
        final fault = lab.obs(id).faults.single;
        expect(fault.fault.reason, PluginFaultReason.outputLimit);
        expect(fault.hostDetected, isFalse);
        expect(fault.runtimeDiscarded, isFalse);
        // The validator never ran: no dropped/cut summary, no refusal.
        for (final l in lab.sink.of(id)) {
          expect(l.message, isNot(contains('dropped or cut')));
          expect(l.message, isNot(contains('result refused')));
        }
        await _serves(lab, id);
      });
    }

    test(
      '1,000 items (3,000 array elements, within the bridge limit of '
      '$maxPluginValueItems) are truncated to '
      '${ContractLimits.maxTextSearchItems}, logged once, not a fault',
      () async {
        final id = await lab.install(
          _source(
            search: {'1000': "return { items: many(1000), nextPage: 'p2' };"},
          ),
        );
        final result = await lab.gateway.searchTexts(id, _q('1000'));
        final page = _value(result);
        expect(page.items, hasLength(ContractLimits.maxTextSearchItems));
        expect(page.items.last.id, 'i99');
        expect(page.nextPage, 'p2');
        expect((result as GatewaySuccess).issueCount, 1);
        final log = lab.sink.of(id).single;
        expect(log.fields!['byReason'], {'too-many': 1});
        expect(log.fields!['first'], ['truncated items too-many']);
        expect(lab.obs(id).faults, isEmpty);
      },
    );

    test('a title with a lone surrogate is refused at the bridge as '
        'invalid-output (not text), counted, runtime kept', () async {
      final id = await lab.install(
        _source(
          search: {
            'surrogate':
                r"return page([{ id: 's', title: 'a\uD800b', "
                "authors: ['a'], formats: [fmt('epub')] }]);",
          },
        ),
      );
      final e = _error(await lab.gateway.searchTexts(id, _q('surrogate')));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'invalid-output');
      final fault = lab.obs(id).faults.single;
      expect(fault.hostDetected, isFalse);
      expect(fault.runtimeDiscarded, isFalse);
      await _serves(lab, id);
    });

    test(
      'a 1 MB result within the bridge limit is validated normally',
      () async {
        final id = await lab.install(
          _source(
            search: {
              'mb': "var a = many(100); a.forEach(function (i) { i.junk = 'j'.repeat(10000); }); return page(a);",
            },
          ),
        );
        final page = _value(await lab.gateway.searchTexts(id, _q('mb')));
        expect(page.items, hasLength(100));
      },
    );

    test('a hostile getter on an item: invalid-output, the getter never '
        'runs', () async {
      final id = await lab.install(
        _source(
          search: {
            'getter':
                "var i = item('g'); Object.defineProperty(i, 'title', "
                '{ get: function () { trapRuns++; while (true) {} }, '
                'enumerable: true }); return page([i]);',
          },
        ),
      );
      final e = _error(await lab.gateway.searchTexts(id, _q('getter')));
      expect(e.reason, 'invalid-output');
      expect(await _trapRuns(lab, id), 0);
    });

    test('memory growth until the heap limit: memory-limit, runtime '
        'discarded, next call on a fresh runtime (heap shortened to 8 MB '
        'through SandboxLimits)', () async {
      final id = await lab.install(
        _source(
          search: {
            'grow':
                'var a = []; for (;;) a.push(new Array(10000).fill(a.length));',
          },
        ),
        sandbox: _tinyHeap,
      );
      final e = _error(await lab.gateway.searchTexts(id, _q('grow')));
      expect(e.code, GatewayErrorCode.pluginFault);
      expect(e.reason, 'memory-limit');
      expect(lab.obs(id).faults.single.runtimeDiscarded, isTrue);
      await _serves(lab, id);
    });

    group('thrown values', () {
      for (final v in _thrownVectors) {
        test('${v.name}: plugin-fault exception, counted, no message, no '
            'plugin code run while it is read', () async {
          final id = await lab.install(_source(search: {v.name: v.body}));
          final e = _error(await lab.gateway.searchTexts(id, _q(v.name)));
          expect(e.code, GatewayErrorCode.pluginFault);
          expect(e.reason, 'exception');
          expect(e.message, isNull);
          expect(e.retryAfterSeconds, isNull);
          final fault = lab.obs(id).faults.single;
          expect(fault.fault.reason, PluginFaultReason.exception);
          expect(fault.runtimeDiscarded, isFalse);
          // The runtime's diagnostic is bounded.
          for (final l in lab.sink.of(id)) {
            expect(l.message.length, lessThan(10000));
          }
          expect(await _trapRuns(lab, id), 0);
          await _serves(lab, id);
        });
      }

      test('a PluginError message is plain text of at most '
          '$maxPluginErrorMessageChars characters; reasons outside the '
          "plugin's vocabulary are dropped; not a fault", () async {
        final id = await lab.install(
          _source(
            search: {
              'huge': "fail('network', 'm'.repeat(1000000));",
              'markup': r"fail('network', 'a\u202Eb\nc<b>d</b>\u0000e');",
              'host-reason': "fail('network', 'x', { reason: 'offline' });",
              'vocab': "fail('not-entitled', 'x', { reason: 'not-found' });",
            },
          ),
        );
        final huge = _error(await lab.gateway.searchTexts(id, _q('huge')));
        expect(huge.code, GatewayErrorCode.network);
        expect(huge.message!.length, maxPluginErrorMessageChars);
        expect(huge.message, endsWith('…'));
        final markup = _error(await lab.gateway.searchTexts(id, _q('markup')));
        expect(markup.message, 'a b c<b>d</b> e');
        final spoof = _error(
          await lab.gateway.searchTexts(id, _q('host-reason')),
        );
        expect(spoof.code, GatewayErrorCode.network);
        expect(spoof.reason, isNull, reason: 'offline is the host reason');
        final vocab = _error(await lab.gateway.searchTexts(id, _q('vocab')));
        expect(vocab.code, GatewayErrorCode.notEntitled);
        expect(vocab.reason, 'not-found');
        expect(lab.obs(id).faults, isEmpty);
      });
    });

    group('rate-limit answers and the back-off', () {
      for (final v in _retryVectors) {
        test('${v.name}: reported ${v.reported}, entry point shut for '
            '${v.lock.inSeconds} s (at most $maxPluginRetryAfterSeconds), '
            'never a fault', () async {
          final id = await lab.install(
            _source(
              search: {
                'rate':
                    "fail('rate-limited', 'slow', { retryAfterSeconds: ${v.js} });",
              },
            ),
          );
          final e = _error(await lab.gateway.searchTexts(id, _q('rate')));
          expect(e.code, GatewayErrorCode.rateLimited);
          expect(e.retryAfterSeconds, v.reported);
          final calls = lab.obs(id).started.length;
          if (v.lock > Duration.zero) {
            lab.now = _noon.add(v.lock - const Duration(seconds: 1));
            final blocked = _error(await lab.gateway.searchTexts(id, _q('ok')));
            expect(blocked.code, GatewayErrorCode.rateLimited);
            expect(blocked.reason, 'back-off');
            expect(blocked.retryAfterSeconds, 1);
            expect(lab.obs(id).started.length, calls, reason: 'not called');
            // getTextDownload stays callable.
            _value(
              await lab.gateway.getTextDownload(id, 'plain', TextFormat.epub),
            );
          }
          lab.now = _noon.add(v.lock);
          final page = _value(await lab.gateway.searchTexts(id, _q('ok')));
          expect(page.items.single.id, 'ok');
          expect(lab.obs(id).faults, isEmpty);
          expect(lab.scheduler.suspensionOf(id), isNull);
          expect(await _trapRuns(lab, id), 0);
        });
      }

      for (final (name, js) in [
        ('retry-string', "'30'"),
        (
          'retry-value-of',
          '{ valueOf: function () { trapRuns++; return 1; } }',
        ),
        ('retry-bigint', '30n'),
      ]) {
        test('$name: host.PluginError refuses a non-number retryAfterSeconds, '
            'so the call is the plugin\'s own exception: plugin-fault, '
            'counted, no back-off, valueOf never run', () async {
          final id = await lab.install(
            _source(
              search: {
                'rate':
                    "fail('rate-limited', 'slow', { retryAfterSeconds: $js });",
              },
            ),
          );
          final e = _error(await lab.gateway.searchTexts(id, _q('rate')));
          expect(e.code, GatewayErrorCode.pluginFault);
          expect(e.reason, 'exception');
          expect(e.retryAfterSeconds, isNull);
          expect(
            lab.obs(id).faults.single.fault.reason,
            PluginFaultReason.exception,
          );
          final page = _value(await lab.gateway.searchTexts(id, _q('ok')));
          expect(page.items.single.id, 'ok', reason: 'no back-off started');
          expect(await _trapRuns(lab, id), 0);
        });
      }

      test('a plugin rate-limiting on every call never stays shut longer '
          'than the cap and is never suspended', () async {
        final id = await lab.install(
          _source(
            search: {
              'rate':
                  "fail('rate-limited', 'x', { retryAfterSeconds: 1e300 });",
            },
          ),
        );
        for (var round = 0; round < 8; round++) {
          final e = _error(await lab.gateway.searchTexts(id, _q('rate')));
          expect(e.code, GatewayErrorCode.rateLimited);
          expect(e.reason, isNot('back-off'));
          lab.now = lab.now.add(
            const Duration(seconds: maxPluginRetryAfterSeconds),
          );
        }
        expect(lab.obs(id).faults, isEmpty);
        expect(lab.scheduler.suspensionOf(id), isNull);
      });
    });

    group('page tokens', () {
      test('a token of ${ContractLimits.pageTokenMaxLength} characters is '
          'kept and accepted back; one more is dropped (paging ends) and the '
          'gateway refuses it as an argument', () async {
        final id = await lab.install(
          _source(
            search: {
              'max':
                  "return { items: [item('a')], nextPage: 'p'.repeat(512) };",
              'over':
                  "return { items: [item('a')], nextPage: 'p'.repeat(513) };",
              'control': r"return { items: [item('a')], nextPage: 'p\n' };",
              'number': "return { items: [item('a')], nextPage: 2 };",
              'echo':
                  "return { items: [item('L' + (pageToken || '').length)] };",
            },
          ),
        );
        final max = _value(await lab.gateway.searchTexts(id, _q('max')));
        expect(max.nextPage, 'p' * 512);
        final echoed = _value(
          await lab.gateway.searchTexts(id, _q('echo'), page: max.nextPage),
        );
        expect(echoed.items.single.id, 'L512');
        for (final (shape, reason) in [
          ('over', 'invalid-id'),
          ('control', 'invalid-id'),
          ('number', 'wrong-type'),
        ]) {
          final before = lab.sink.of(id).length;
          final page = _value(await lab.gateway.searchTexts(id, _q(shape)));
          expect(page.nextPage, isNull, reason: shape);
          expect(lab.sink.of(id).sublist(before).single.fields!['first'], [
            'field-dropped nextPage $reason',
          ]);
        }
        final calls = lab.obs(id).started.length;
        final refused = _error(
          await lab.gateway.searchTexts(id, _q('echo'), page: 'p' * 513),
        );
        expect(refused.code, GatewayErrorCode.invalidArgument);
        expect(refused.reason, 'page');
        expect(lab.obs(id).started.length, calls);
        expect(lab.obs(id).faults, isEmpty);
      });

      test('a token that grows on every page ends paging at the length '
          'limit', () async {
        final id = await lab.install(
          _source(
            search: {
              'grow':
                  "return { items: [item('a')], "
                  "nextPage: (pageToken || 'x'.repeat(500)) + 'x' };",
            },
          ),
        );
        String? token;
        var pages = 0;
        do {
          final page = _value(
            await lab.gateway.searchTexts(id, _q('grow'), page: token),
          );
          token = page.nextPage;
          pages++;
        } while (token != null && pages < 100);
        expect(token, isNull);
        expect(pages, 13);
      });

      test('observation: the same token forever is passed through every '
          'time; the gateway keeps no paging state (a loop guard is the '
          "caller's)", () async {
        final id = await lab.install(
          _source(
            search: {'same': "return { items: [item('a')], nextPage: 'p1' };"},
          ),
        );
        String? token;
        for (var i = 0; i < 20; i++) {
          final page = _value(
            await lab.gateway.searchTexts(id, _q('same'), page: token),
          );
          expect(page.nextPage, 'p1');
          token = page.nextPage;
        }
        expect(lab.obs(id).started, hasLength(20));
        expect(lab.obs(id).faults, isEmpty);
      });
    });

    test('a call cancelled while the plugin waits: cancelled, the late '
        'result is never delivered, the plugin keeps working', () async {
      final id = await lab.install(
        _source(
          search: {
            'hang': "await host.storage.get('k'); return page([item('late')]);",
          },
        ),
      );
      final cancellation = CallCancellation();
      final call = lab.gateway.searchTexts(
        id,
        _q('hang'),
        cancellation: cancellation,
      );
      await lab.dispatcher.waitFor(id);
      cancellation.cancel();
      final e = _error(await call);
      expect(e.code, GatewayErrorCode.cancelled);
      final request = lab.dispatcher.of(id).single;
      expect(request.cancellation.isCancelled, isTrue);
      lab.dispatcher.answer(request, 'v');
      await pumpEventQueue();
      final page = _value(await lab.gateway.searchTexts(id, _q('ok')));
      expect(page.items.single.id, 'ok');
      expect(lab.scheduler.suspensionOf(id), isNull);
      expect(lab.clock.now, Duration.zero);
    });

    test('host APIs without a grant do not exist for a texts-only plugin; '
        'calling one is the plugin\'s own exception, nothing is '
        'dispatched', () async {
      final id = await lab.install(
        _source(
          search: {
            'grants':
                "return page([{ id: 'g', title: JSON.stringify([typeof host.auth, "
                'typeof host.secureStorage, typeof host.fetch, '
                "typeof host.storage]), authors: ['a'], formats: [fmt('epub')] }]);",
            'sign-in': 'return host.auth.openSignIn("https://example.org/");',
            'secure': 'return host.secureStorage.get("k");',
          },
        ),
      );
      final page = _value(await lab.gateway.searchTexts(id, _q('grants')));
      expect(jsonDecode(page.items.single.title), [
        'undefined',
        'undefined',
        'function',
        'object',
      ]);
      for (final shape in ['sign-in', 'secure']) {
        final e = _error(await lab.gateway.searchTexts(id, _q(shape)));
        expect(e.reason, 'exception', reason: shape);
      }
      expect(lab.dispatcher.of(id), isEmpty);
    });

    test('reentrancy: host calls started and never awaited are aborted when '
        'the call ends; the result is still validated; answering them later '
        'changes nothing', () async {
      final id = await lab.install(
        _source(
          search: {
            'fire':
                "for (var i = 0; i < 10; i++) host.storage.get('k' + i); "
                "return page([item('r')]);",
            'nested': "return searchTexts({ text: 'ok' }, null);",
          },
        ),
      );
      final page = _value(await lab.gateway.searchTexts(id, _q('fire')));
      expect(page.items.single.id, 'r');
      final requests = lab.dispatcher.of(id);
      expect(requests, isNotEmpty);
      for (final r in requests) {
        expect(r.cancellation.isCancelled, isTrue);
        lab.dispatcher.answer(r, 'late');
      }
      await pumpEventQueue();
      final nested = _value(await lab.gateway.searchTexts(id, _q('nested')));
      expect(nested.items.single.id, 'ok');
      expect(lab.obs(id).faults, isEmpty);
      await _serves(lab, id);
    });

    test('repeated faults suspend the plugin (both entry points, plugin not '
        'called); another plugin is unaffected', () async {
      final id = await lab.install(
        _source(
          search: {'bad': "return { items: 'SECRET' };"},
          download: {'off': _url("'https://evil.example/SECRET'")},
        ),
      );
      final n = await lab.neighbour();
      for (var i = 0; i < pluginFaultSuspendThreshold - 1; i++) {
        final e = _error(await lab.gateway.searchTexts(id, _q('bad')));
        expect(e.reason, 'invalid-output');
        expect(lab.scheduler.suspensionOf(id), isNull);
      }
      final last = _error(
        await lab.gateway.getTextDownload(id, 'off', TextFormat.epub),
      );
      expect(last.reason, 'invalid-descriptor');
      expect(
        lab.scheduler.suspensionOf(id)?.reason,
        SuspensionReason.repeatedFaults,
      );
      final calls = lab.obs(id).started.length;
      for (final r in [
        await lab.gateway.searchTexts(id, _q('ok')),
        await lab.gateway.getTextDownload(id, 'plain', TextFormat.epub),
      ]) {
        final e = _error(r);
        expect(e.code, GatewayErrorCode.suspended);
        expect(e.reason, 'repeated-faults');
        expect(e.pluginSuspended, isTrue);
      }
      expect(lab.obs(id).started.length, calls, reason: 'not called');
      _noMarker(lab, id);
      _value(await lab.gateway.searchTexts(n, _q('ok')));
      _value(await lab.gateway.getTextDownload(n, 'plain', TextFormat.epub));
      expect(lab.obs(n).faults, isEmpty);
      expect(lab.scheduler.suspensionOf(n), isNull);
    });

    test('runtime faults and validator refusals add up to one suspension '
        '(CPU budget shortened to 500 ms through SandboxLimits)', () async {
      final id = await lab.install(
        _source(
          search: {
            'loop': 'while (true) {}',
            'big': 'return page(many(6000));',
          },
          download: {'key': 'return desc(format, { contentKey: {} });'},
        ),
      );
      _error(await lab.gateway.searchTexts(id, _q('loop')));
      _error(await lab.gateway.searchTexts(id, _q('big')));
      _error(await lab.gateway.getTextDownload(id, 'key', TextFormat.epub));
      _error(await lab.gateway.getTextDownload(id, 'key', TextFormat.epub));
      expect(lab.scheduler.suspensionOf(id), isNull);
      _error(await lab.gateway.searchTexts(id, _q('loop')));
      expect(lab.scheduler.suspensionOf(id), isNotNull);
      expect(lab.obs(id).faults.map((f) => f.fault.reason), [
        PluginFaultReason.cpuLimit,
        PluginFaultReason.outputLimit,
        PluginFaultReason.invalidDescriptor,
        PluginFaultReason.invalidDescriptor,
        PluginFaultReason.cpuLimit,
      ]);
    });
  });

  group('cross-entry-point confusion', () {
    late _Lab lab;
    setUp(() => lab = _Lab());
    tearDown(() => lab.dispose());

    test('observation: getTextDownload is not tied to search results: an id '
        'never listed, an audiobook-like id and a format the item did not '
        'list are the plugin\'s to answer', () async {
      final id = await lab.install(
        _source(
          search: {'one': "return page([item('listed')]);"},
          download: {
            'missing-format':
                "if (format !== 'epub') fail('not-entitled', 'x', "
                "{ reason: 'not-found' }); return desc(format);",
          },
        ),
      );
      final page = _value(await lab.gateway.searchTexts(id, _q('one')));
      expect(page.items.single.formats.single.format, TextFormat.epub);
      _value(
        await lab.gateway.getTextDownload(id, 'never-listed', TextFormat.epub),
      );
      _value(
        await lab.gateway.getTextDownload(
          id,
          'audiobook-b0001',
          TextFormat.epub,
        ),
      );
      final txt = _value(
        await lab.gateway.getTextDownload(id, 'listed', TextFormat.txt),
      );
      expect(txt.format, TextFormat.txt);
      final e = _error(
        await lab.gateway.getTextDownload(
          id,
          'missing-format',
          TextFormat.mobi,
        ),
      );
      expect(e.code, GatewayErrorCode.notEntitled);
      expect(e.reason, 'not-found');
      expect(lab.obs(id).faults, isEmpty);
    });

    for (final (name, js) in [
      ('expired', "'2026-12-10T11:00:00Z'"),
      ('within-margin', "'2026-12-10T12:00:59Z'"),
      ('exactly-margin', "'2026-12-10T12:01:00Z'"),
    ]) {
      test('refresh storm ($name): each freshTextDownload asks at most '
          '$maxTextDescriptorRefreshAttempts times, answers unavailable '
          'descriptor-expired, counts no fault, logs nothing', () async {
        final id = await lab.install(_source(download: {'stale': _expiry(js)}));
        final current = _value(
          await lab.gateway.getTextDownload(id, 'stale', TextFormat.epub),
        );
        expect(current.needsRefresh(_noon), isTrue);
        for (var storm = 0; storm < 10; storm++) {
          final e = _error(
            await lab.gateway.freshTextDownload(
              id,
              'stale',
              TextFormat.epub,
              current: current,
            ),
          );
          expect(e.code, GatewayErrorCode.unavailable);
          expect(e.reason, 'descriptor-expired');
          expect(e.pluginSuspended, isFalse);
        }
        expect(
          lab.obs(id).started,
          hasLength(1 + 10 * maxTextDescriptorRefreshAttempts),
        );
        expect(lab.obs(id).faults, isEmpty);
        expect(lab.scheduler.suspensionOf(id), isNull);
        expect(lab.sink.of(id), isEmpty);
      });
    }

    test('a refresh that returns an invalid descriptor ends the refresh with '
        'that fault', () async {
      final id = await lab.install(
        _source(
          download: {
            'flip':
                'calls++; if (calls > 1) return desc(format, { contentKey: {} }); '
                "return desc(format, { expiresAt: '2026-12-10T11:00:00Z' });",
          },
        ),
      );
      final current = _value(
        await lab.gateway.getTextDownload(id, 'flip', TextFormat.epub),
      );
      final e = _error(
        await lab.gateway.freshTextDownload(
          id,
          'flip',
          TextFormat.epub,
          current: current,
        ),
      );
      expect(e.reason, 'invalid-descriptor');
      expect(lab.obs(id).started, hasLength(2));
      expect(lab.obs(id).faults, hasLength(1));
    });

    test('a plugin without the texts capability exporting the texts entry '
        'points is never called for texts; a texts-only plugin is never '
        'called for audio', () async {
      final audio = await lab.install(
        _source(extra: _audioEntryPoints),
        capabilities: {PluginCapability.search, PluginCapability.source},
      );
      for (final r in [
        await lab.gateway.searchTexts(audio, _q('ok')),
        await lab.gateway.getTextDownload(audio, 'plain', TextFormat.epub),
      ]) {
        final e = _error(r);
        expect(e.code, GatewayErrorCode.unsupported);
        expect(e.reason, 'capability-missing');
      }
      expect(lab.observers[audio]?.started ?? const <String>[], isEmpty);

      final texts = await lab.install(_source(extra: _audioEntryPoints));
      for (final r in [
        await lab.gateway.search(texts, const PluginSearchQuery(text: 'x')),
        await lab.gateway.getDownload(texts, 'b1'),
      ]) {
        final e = _error(r);
        expect(e.code, GatewayErrorCode.unsupported);
        expect(e.reason, 'capability-missing');
      }
      expect(lab.observers[texts]?.started ?? const <String>[], isEmpty);
    });

    test('a directory that claims texts for a bundle without them: '
        'unsupported missing-entry-point, no fault', () async {
      final id = await lab.install(
        _source(extra: _audioEntryPoints),
        capabilities: {PluginCapability.search},
        declared: {PluginCapability.texts},
      );
      final e = _error(await lab.gateway.searchTexts(id, _q('ok')));
      expect(e.code, GatewayErrorCode.unsupported);
      expect(e.reason, 'missing-entry-point');
      expect(lab.observers[id]?.faults ?? const <PluginFaultEvent>[], isEmpty);
    });

    test('getDownload answering a text descriptor, and getTextDownload '
        'answering an audio one, are invalid-descriptor faults', () async {
      final id = await lab.install(
        _source(
          extra: _audioEntryPoints,
          download: {
            'audio':
                "return { files: [{ url: 'https://example.org/a.mp3', "
                "sizeBytes: 10, mimeType: 'audio/mpeg' }] };",
          },
        ),
        capabilities: {
          PluginCapability.search,
          PluginCapability.source,
          PluginCapability.texts,
        },
      );
      final a = _error(await lab.gateway.getDownload(id, 'text-shaped'));
      expect(a.code, GatewayErrorCode.pluginFault);
      expect(a.reason, 'invalid-descriptor');
      final t = _error(
        await lab.gateway.getTextDownload(id, 'audio', TextFormat.epub),
      );
      expect(t.code, GatewayErrorCode.pluginFault);
      expect(t.reason, 'invalid-descriptor');
      expect(
        _hostLog(lab, id).map((l) => l.message).last,
        'getTextDownload result refused: invalid-descriptor files '
        'unexpected-field',
      );
      // The audio entry point still works.
      _value(await lab.gateway.getDownload(id, 'b1'));
    });
  });

  group('secrets in text descriptors', () {
    late _Lab lab;
    setUp(() => lab = _Lab());
    tearDown(() => lab.dispose());

    const token = 'tok-SECRET-0123456789';
    const bearer = 'SECRET-bearer-abcdef';
    const query = 'SECRETQUERY42';

    test('accepted header values are registered before the caller sees '
        'them; host log entries, the result and observer events never show '
        'them; a later plugin log entry is redacted', () async {
      final id = await lab.install(
        _source(
          download: {
            'secret':
                "return desc(format, null, { url: 'https://example.org/f.epub?token=$query', "
                "headers: { 'X-Token': '$token', Authorization: 'Bearer $bearer' } });",
            'log-it':
                "host.log.info('got $token and Bearer $bearer from "
                "https://example.org/f?token=$query'); return desc(format);",
          },
        ),
      );
      final result = await lab.gateway.getTextDownload(
        id,
        'secret',
        TextFormat.epub,
      );
      final d = _value(result);
      expect(d.file.headers, {
        'x-token': token,
        'authorization': 'Bearer $bearer',
      });
      expect('$result $d ${d.file}', isNot(contains(_marker)));
      final redactor = SecretRedactor(lab.secrets);
      for (final secret in [token, 'Bearer $bearer']) {
        expect(
          redactor.redactText(id, 'value $secret end'),
          'value $redactionMarker end',
        );
      }
      _value(await lab.gateway.getTextDownload(id, 'log-it', TextFormat.epub));
      final logged = lab.sink.of(id).where((e) => !e.fromHost).single;
      final redacted = redactor.redact(logged);
      expect(redacted.message, isNot(contains(_marker)));
      expect(redacted.message, contains(redactionMarker));
      _noMarker(lab, id);
      // Another plugin's log is not redacted with this plugin's secrets.
      final other = redactor.redactText('another.plugin', 'value $token end');
      expect(other, contains(token));
    });

    test('a refused descriptor\'s header values reach no log entry, error '
        'or fault event', () async {
      final id = await lab.install(
        _source(
          download: {
            'refused':
                "return desc(format, null, { headers: { 'X-Token': '$token', "
                "Authorization: 'Bearer $bearer', host: 'SECRET-host' } });",
            'crlf':
                "return desc(format, null, { headers: { 'X-Token': '$token\\r\\nX: 1' } });",
          },
        ),
      );
      for (final shape in ['refused', 'crlf']) {
        final e = _error(
          await lab.gateway.getTextDownload(id, shape, TextFormat.epub),
        );
        expect(e.reason, 'invalid-descriptor');
        _noMarker(lab, id, e);
      }
    });
  });
}
