/// Steps of the texts scenarios of the plugin-host-api features (task PLG-418;
/// `features/plugin-host-api/entry-points-texts-*.feature` and the texts
/// scenarios of `entry-points-gating.feature`), run against a real QuickJS
/// plugin in a real worker isolate, the real scheduler and the real
/// [PluginGateway] (`searchTexts`, `getTextDownload`, `freshTextDownload`).
/// The gateway's clock is the scenario's [_Lab.now] and its connectivity is
/// the "the device has no connectivity" switch of `secure_fetch_steps.dart`
/// (`fetch.online`).
///
/// Givens only record what the plugin does, in the `text.*` keys of the
/// context. The plugin is installed by the first When or Then of the
/// scenario, so every Given of a scenario is in place before it runs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'plugin_host_api_entry_points_steps.dart'
    show
        entryPointWorldActive,
        expectEntryPointDroppedLogged,
        lastEntryPointResult;

const _pluginId = 'org.example.texts';
const _domain = 'gutenberg.org';
const _textId = 'pg345';
const _query = 'dracula';

/// Bytes that must never reach a log when the plugin returns them as a key.
const _keyMarker = 'KEY-MARKER-7f3a9c';

/// Helpers the plugin source defines before its entry points. `fail` throws
/// a plugin error with a reason and an optional retry delay.
const _preamble = r'''
function fail(code, reason, retry) {
  throw host.PluginError(code, 'plugin said no', { reason: reason, retryAfterSeconds: retry });
}
function fmt(format, size) {
  return { format: format, sizeBytes: size === undefined ? 1000 : size };
}
function item(id, title, formats) {
  return { id: id, title: title, authors: ['Author'], formats: formats };
}
var searchCalls = 0;
var downloadCalls = 0;
''';

const _defaultSearch = 'return { items: [] };';

/// The plugin's source: the text entry points named by `text.exports`
/// (default: both), each with its body.
String _source(
  ScenarioContext ctx, {
  required String search,
  required String download,
}) {
  final exports =
      (ctx['text.exports'] as List<String>?) ??
      const ['searchTexts', 'getTextDownload'];
  final out = StringBuffer(_preamble);
  final capabilities =
      (ctx['text.caps'] as Set<PluginCapability>?) ??
      const {PluginCapability.texts};
  // The entry points of every other declared capability exist (the gate,
  // not a missing function, is what must stop a call).
  for (final name in requiredEntryPoints(capabilities)) {
    if (name == 'searchTexts' || name == 'getTextDownload') continue;
    out.write('async function $name() { return null; }\n');
  }
  if (exports.contains('acquire')) {
    out.write("async function acquire() { return { status: 'owned' }; }\n");
  }
  if (exports.contains('searchTexts')) {
    out.write(
      'async function searchTexts(q, page) {\n'
      '  searchCalls++;\n$search\n}\n',
    );
  }
  if (exports.contains('getTextDownload')) {
    out.write(
      'async function getTextDownload(id, format) {\n'
      '  downloadCalls++;\n$download\n}\n',
    );
  }
  return out.toString();
}

/// A descriptor body. [format] is a JavaScript expression.
String _okDownload({
  required String url,
  String format = 'format',
  Object size = 1000,
  String extra = '',
}) =>
    'return { file: { url: ${jsonEncode(url)}, sizeBytes: $size }, '
    'format: $format$extra };';

final String _defaultDownload = _okDownload(
  url: 'https://$_domain/$_textId/file',
);

final class _Net implements SyncConnectivity {
  _Net(this._online);

  final bool Function() _online;

  @override
  Future<bool> isOnline() async => _online();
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

final class _Calls extends PluginCallObserver {
  _Calls(this._started, this._pluginId);

  final Map<String, List<String>> _started;
  final String _pluginId;

  @override
  void callStarted(int callId, String entryPoint) =>
      (_started[_pluginId] ??= []).add(entryPoint);
}

/// One scenario's world: a directory for the plugin files, the scheduler,
/// the gateway and its plugin table, all started on first use.
final class _Lab {
  _Lab(ScenarioContext ctx) {
    dir = Directory.systemTemp.createTempSync('golpo-texts-steps-');
    scheduler = PluginScheduler(
      observerFor: (id) => _Calls(started, id),
      logSink: sink,
      signInFlavour: SignInFlavour.open,
    );
    gateway = PluginGateway(
      scheduler: scheduler,
      plugins: table,
      logSink: sink,
      secrets: InMemorySecretRegistry(),
      now: () => now,
      connectivity: _Net(() => ctx['fetch.online'] != false),
    );
  }

  late final Directory dir;
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  final sink = _Sink();
  final table = GatewayPluginTable();
  final started = <String, List<String>>{};
  final installed = <String>{};
  DateTime now = DateTime.utc(2026, 12, 10, 12);

  /// How many times [entryPoint] was started on the plugin [id].
  int calls(String id, String entryPoint) => [
    for (final e in started[id] ?? const <String>[])
      if (e == entryPoint) e,
  ].length;

  Future<void> dispose() async {
    await scheduler.dispose();
    dir.deleteSync(recursive: true);
  }
}

_Lab _lab(ScenarioContext ctx) {
  final existing = ctx['text.lab'];
  if (existing is _Lab) return existing;
  final lab = _Lab(ctx);
  ctx['text.lab'] = lab;
  addTearDown(lab.dispose);
  return lab;
}

/// Installs the scenario's plugin (once per id) from the recorded Givens.
/// [search] overrides the search body (the hostile scenario installs three).
Future<String> _install(
  ScenarioContext ctx, {
  String id = _pluginId,
  String? search,
}) async {
  final lab = _lab(ctx);
  if (!lab.installed.add(id)) return id;
  final capabilities =
      (ctx['text.caps'] as Set<PluginCapability>?) ??
      const {PluginCapability.texts};
  final domains = (ctx['fetch.allow'] as List<String>?) ?? const [_domain];
  final source = _source(
    ctx,
    search: search ?? (ctx['text.search'] as String?) ?? _defaultSearch,
    download: (ctx['text.download'] as String?) ?? _defaultDownload,
  );
  final file = File('${lab.dir.path}/$id.js')..writeAsStringSync(source);
  await lab.scheduler.register(
    PluginBundle(
      pluginId: id,
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      networkDomains: domains,
    ),
  );
  lab.table.put(
    GatewayPlugin(
      pluginId: id,
      capabilities: capabilities,
      allowlist: DomainAllowlist.parse(domains),
      enabled: ctx['text.enabled'] != false,
    ),
  );
  return id;
}

/// The first-page search of the scenario, once per installed plugin (the
/// hostile scenario has three). The results are kept for the Thens.
Future<void> _searchFirstPage(ScenarioContext ctx, String text) async {
  final lab = _lab(ctx);
  final hostile = ctx['text.hostile'] as List<String>?;
  final ids = <String>[];
  if (hostile == null) {
    ids.add(await _install(ctx));
  } else {
    for (var i = 0; i < hostile.length; i++) {
      ids.add(await _install(ctx, id: '$_pluginId.h$i', search: hostile[i]));
    }
  }
  final results = <GatewayResult<TextSearchPage>>[];
  for (final id in ids) {
    results.add(await lab.gateway.searchTexts(id, PluginTextQuery(text: text)));
  }
  ctx['text.search.ids'] = ids;
  ctx['text.search.results'] = results;
}

List<GatewayResult<TextSearchPage>> _searchResults(ScenarioContext ctx) =>
    ctx['text.search.results'] as List<GatewayResult<TextSearchPage>>;

List<GatewayResult<TextDownloadDescriptor>> _downloadResults(
  ScenarioContext ctx,
) =>
    ctx['text.download.results'] as List<GatewayResult<TextDownloadDescriptor>>;

GatewayError _error<T>(GatewayResult<T> r) {
  expect(r, isA<GatewayFailure<T>>(), reason: '$r');
  return r.errorOrNull!;
}

T _value<T>(GatewayResult<T> r) {
  expect(r, isA<GatewaySuccess<T>>(), reason: '$r');
  return (r as GatewaySuccess<T>).value;
}

TextSearchPage _firstPage(ScenarioContext ctx) =>
    _value(_searchResults(ctx).single);

/// The host's log for the plugin has the summary of dropped or cut entries.
void _expectDroppedLogged(ScenarioContext ctx) {
  final lab = _lab(ctx);
  final id = (ctx['text.search.ids'] as List<String>).first;
  expect(
    lab.sink
        .of(id)
        .any(
          (e) =>
              e.fromHost &&
              e.level == PluginLogLevel.warn &&
              e.message.contains('dropped or cut'),
        ),
    isTrue,
    reason: '${lab.sink.of(id).map((e) => e.message).toList()}',
  );
}

PluginCapability _capability(String name) =>
    PluginCapability.fromWireName(name)!;

/// Calls the gateway entry point [entryPoint] on [id] and returns its error
/// (null when the call succeeded).
Future<GatewayError?> _invoke(_Lab lab, String id, String entryPoint) async {
  switch (entryPoint) {
    case 'searchTexts':
      final r = await lab.gateway.searchTexts(
        id,
        const PluginTextQuery(text: _query),
      );
      return r.errorOrNull;
    case 'getTextDownload':
      final r = await lab.gateway.getTextDownload(id, _textId, TextFormat.epub);
      return r.errorOrNull;
    case 'acquire':
      // A confirmation exactly as the app's controller would mint one: the
      // gate must refuse the call before the plugin or the token matters.
      final offer = SpendOffer.fromDetails(
        id,
        const PluginBookDetails(
          item: PluginBookItem(
            id: 'B001',
            title: 'Dracula',
            authors: ['Bram Stoker'],
            availability: CreditAvailability(1),
          ),
          acquireMethods: [AcquireMethod.credit],
        ),
        pluginGeneration: lab.gateway.scheduler.generationOf(id).number,
      )!;
      final r = await lab.gateway.acquire(
        id,
        'B001',
        'credit',
        SpendConfirmationIssuer().issueAfterUserConfirmed(offer),
      );
      return r.errorOrNull;
  }
  throw ArgumentError.value(entryPoint, 'entryPoint', 'not a gated entry');
}

/// Registers the texts steps: real implementations of the texts
/// scenarios' steps (task PLG-418).
void registerTextsSteps(StepRegistry registry) {
  registry
    // ----- searchTexts: valid page, format and item rules, stable ids.
    ..given(
      'a plugin whose text search returns {int} valid items and the next page {string}',
      (ctx, args) {
        final n = args[0]! as int;
        final next = args[1]! as String;
        // The title of the first item shows the page the host sent, so a
        // later step can check that the host passed the token on.
        ctx['text.search'] =
            'var tag = (page === null || page === undefined) ? "first" : page;\n'
            'var items = [];\n'
            'for (var i = 0; i < $n; i++) {\n'
            '  items.push(item("t" + i, i === 0 ? "Text 0 after " + tag : "Text " + i, [fmt("epub")]));\n'
            '}\n'
            'return { items: items, nextPage: ${jsonEncode(next)} };';
      },
    )
    ..when('the host searches texts for {string} on the first page', (
      ctx,
      args,
    ) async {
      await _searchFirstPage(ctx, args[0]! as String);
    })
    ..then('the host receives {int} text results, each with its formats', (
      ctx,
      args,
    ) {
      final page = _firstPage(ctx);
      expect(page.items, hasLength(args[0]! as int));
      for (final text in page.items) {
        expect(text.formats, isNotEmpty, reason: text.id);
      }
    })
    ..then('the host can request the next text page with {string}', (
      ctx,
      args,
    ) async {
      final token = args[0]! as String;
      final lab = _lab(ctx);
      final id = await _install(ctx);
      final page = _value(
        await lab.gateway.searchTexts(
          id,
          const PluginTextQuery(text: _query),
          page: token,
        ),
      );
      expect(page.items.first.title, 'Text 0 after $token');
    })
    ..given(
      'a plugin whose text search returns an item with the formats {string} and {string}',
      (ctx, args) {
        final a = jsonEncode(args[0]! as String);
        final b = jsonEncode(args[1]! as String);
        ctx['text.search'] =
            'return { items: [item("$_textId", "Dracula", [fmt($a), fmt($b)])] };';
      },
    )
    ..then('the host keeps the item with only the format {string}', (
      ctx,
      args,
    ) {
      final page = _firstPage(ctx);
      expect(page.items, hasLength(1));
      expect(
        [for (final f in page.items.single.formats) f.format.wireName],
        [args[0]! as String],
      );
    })
    ..then('the removed entry is logged to the plugin log', (ctx, args) {
      _expectDroppedLogged(ctx);
    })
    ..then('the dropped item is logged to the plugin log', (ctx, args) async {
      // Shared with the search contract scenarios (`entry points` steps).
      if (entryPointWorldActive(ctx)) {
        await expectEntryPointDroppedLogged(ctx);
        return;
      }
      _expectDroppedLogged(ctx);
    })
    ..then('the host drops the item', (ctx, args) {
      expect(_firstPage(ctx).items, isEmpty);
    })
    ..then('the host displays no price or cost', (ctx, args) {
      // A text item has no price or cost field (TextItem), so the only
      // thing a caller could show is an item: none reaches it.
      expect(_firstPage(ctx).items, isEmpty);
    })
    ..given(
      'a plugin whose text search returns an item with a credit cost of {int} or a price',
      (ctx, args) {
        final credits = args[0]! as int;
        ctx['text.search'] =
            'return { items: [{ id: "$_textId", title: "Dracula", authors: ["Author"], '
            'formats: [fmt("epub")], availability: { credits: $credits }, '
            'price: { amount: 1, currency: "USD" } }] };';
      },
    )
    ..given(
      'a plugin whose text search returns an item with a format entry of negative or non-integer size',
      (ctx, args) {
        ctx['text.search'] =
            'return { items: [item("$_textId", "Dracula", [fmt("epub", -1), fmt("txt", 1.5)])] };';
      },
    )
    ..then('the host treats the size as unknown', (ctx, args) {
      for (final offer in _firstPage(ctx).items.single.formats) {
        expect(offer.sizeBytes, isNull, reason: offer.format.wireName);
      }
    })
    ..then('the host keeps the format entry', (ctx, args) {
      expect(
        [
          for (final f in _firstPage(ctx).items.single.formats)
            f.format.wireName,
        ],
        ['epub', 'txt'],
      );
    })
    ..given(
      'a plugin whose text search returns the text {string} with the id {string}',
      (ctx, args) {
        final title = args[0]! as String;
        final id = args[1]! as String;
        ctx['text.title'] = title;
        ctx['text.search'] =
            'return { items: [item(${jsonEncode(id)}, ${jsonEncode(title)}, [fmt("epub")])] };';
      },
    )
    ..when('the host repeats the same text search', (ctx, args) async {
      final lab = _lab(ctx);
      final id = await _install(ctx);
      final results = <GatewayResult<TextSearchPage>>[];
      for (var i = 0; i < 2; i++) {
        results.add(
          await lab.gateway.searchTexts(
            id,
            const PluginTextQuery(text: _query),
          ),
        );
      }
      ctx['text.search.results'] = results;
    })
    ..then('the same text is returned with the id {string}', (ctx, args) {
      for (final r in _searchResults(ctx)) {
        final page = _value(r);
        expect(page.items.single.id, args[0]! as String);
        expect(page.items.single.title, ctx['text.title']);
      }
    })
    // ----- getTextDownload: the descriptor contract and the refresh.
    ..given('a plugin whose text {string} has no {string} format', (ctx, args) {
      final text = jsonEncode(args[0]! as String);
      final format = jsonEncode(args[1]! as String);
      ctx['text.download'] =
          "if (id === $text && format === $format) fail('not-entitled', 'not-found');\n"
          '$_defaultDownload';
    })
    ..given(
      'the plugin returns one HTTPS file on {string} with a size and the format {string}',
      (ctx, args) {
        ctx['text.download'] = _okDownload(
          url: 'https://${args[0]! as String}/$_textId.${args[1]! as String}',
          format: jsonEncode(args[1]! as String),
        );
      },
    )
    ..given('the text descriptor includes a content key', (ctx, args) {
      ctx['text.download'] = _okDownload(
        url: 'https://$_domain/$_textId.epub',
        extra: ', contentKey: { key: ${jsonEncode(_keyMarker)} }',
      );
    })
    ..given('the text descriptor\'s file is on the domain {string}', (
      ctx,
      args,
    ) {
      ctx['text.download'] = _okDownload(
        url: 'https://${args[0]! as String}/$_textId.epub',
      );
    })
    ..given(
      'the text descriptor\'s format is {string} or {string} although {string} was requested',
      (ctx, args) {
        // One request per listed format; the plugin answers the n-th request
        // with the n-th format.
        final formats = [args[0]! as String, args[1]! as String];
        ctx['text.formats'] = formats;
        ctx['text.download'] =
            'var formats = ${jsonEncode(formats)};\n'
            '${_okDownload(url: 'https://$_domain/$_textId.epub', format: 'formats[downloadCalls - 1]')}';
      },
    )
    ..given('the text descriptor declares a size above {int} MB', (ctx, args) {
      final mb = args[0]! as int;
      ctx['text.download'] = _okDownload(
        url: 'https://$_domain/$_textId.epub',
        size: mb * 1024 * 1024 + 1,
      );
    })
    ..given('the text descriptor lists two files', (ctx, args) {
      const file =
          '{ url: "https://gutenberg.org/pg345.epub", sizeBytes: 1000 }';
      ctx['text.download'] =
          'return { files: [$file, $file], format: format };';
    })
    ..given(
      'a plugin whose text descriptor expires within {int} seconds of the download starting',
      (ctx, args) {
        final lab = _lab(ctx);
        final soon = lab.now
            .add(Duration(seconds: args[0]! as int))
            .toIso8601String();
        final later = lab.now.add(const Duration(hours: 1)).toIso8601String();
        ctx['text.download'] =
            'var expires = downloadCalls === 1 ? ${jsonEncode(soon)} : ${jsonEncode(later)};\n'
            'return { file: { url: "https://$_domain/$_textId.epub", sizeBytes: 1000 }, '
            'format: format, expiresAt: expires };';
      },
    )
    ..when('the host requests the text download of {string} as {string}', (
      ctx,
      args,
    ) async {
      final lab = _lab(ctx);
      final id = await _install(ctx);
      final format = TextFormat.fromWireName(args[1]! as String)!;
      final n = (ctx['text.formats'] as List<String>?)?.length ?? 1;
      final results = <GatewayResult<TextDownloadDescriptor>>[];
      for (var i = 0; i < n; i++) {
        results.add(
          await lab.gateway.getTextDownload(id, args[0]! as String, format),
        );
      }
      ctx['text.download.results'] = results;
    })
    ..when('the host starts the text download of {string} as {string}', (
      ctx,
      args,
    ) async {
      final lab = _lab(ctx);
      final id = await _install(ctx);
      final format = TextFormat.fromWireName(args[1]! as String)!;
      final current = _value(
        await lab.gateway.getTextDownload(id, args[0]! as String, format),
      );
      ctx['text.fresh'] = await lab.gateway.freshTextDownload(
        id,
        args[0]! as String,
        format,
        current: current,
      );
    })
    ..then('the host requests a fresh text descriptor before transferring', (
      ctx,
      args,
    ) {
      final lab = _lab(ctx);
      // The first descriptor expired within the margin: a second call.
      expect(lab.calls(_pluginId, 'getTextDownload'), 2);
      final fresh = _value(
        ctx['text.fresh']! as GatewayResult<TextDownloadDescriptor>,
      );
      expect(
        fresh.expiresAt!.isAfter(lab.now.add(const Duration(seconds: 60))),
        isTrue,
      );
    })
    ..then(
      'the host accepts the text descriptor for hand-off to the download pipeline',
      (ctx, args) {
        final d = _value(_downloadResults(ctx).single);
        expect(d.format, TextFormat.epub);
        expect(d.file.url.host, _domain);
      },
    )
    ..then('the host rejects it with plugin-fault reason {string}', (
      ctx,
      args,
    ) {
      for (final r in _downloadResults(ctx)) {
        final e = _error(r);
        expect(e.code, GatewayErrorCode.pluginFault);
        expect(e.reason, args[0]! as String);
      }
    })
    ..then('the host downloads nothing', (ctx, args) {
      // Only a descriptor is handed to the download pipeline; none was.
      for (final r in _downloadResults(ctx)) {
        expect(r, isA<GatewayFailure<TextDownloadDescriptor>>());
      }
    })
    ..then('the host stores no key', (ctx, args) {
      final lab = _lab(ctx);
      for (final r in _downloadResults(ctx)) {
        expect(r, isA<GatewayFailure<TextDownloadDescriptor>>());
      }
      for (final e in lab.sink.entries) {
        expect('${e.message} ${e.fields}', isNot(contains(_keyMarker)));
      }
    })
    ..then('the plugin rejects with not-entitled reason {string}', (ctx, args) {
      // Shared with the details scenario of an unknown id, whose result the
      // entry-point steps keep.
      final last = lastEntryPointResult(ctx);
      final e = last != null
          ? _error(last)
          : _error(_downloadResults(ctx).single);
      expect(e.code, GatewayErrorCode.notEntitled);
      expect(e.reason, args[0]! as String);
    })
    // ----- rate limit, hostile output, offline.
    ..given('a plugin declaring the capability {string}', (ctx, args) {
      ctx['text.caps'] = {_capability(args[0]! as String)};
    })
    ..when(
      'searchTexts throws rate-limited with a retry delay of {int} seconds',
      (ctx, args) async {
        ctx['text.search'] =
            "fail('rate-limited', undefined, ${args[0]! as int});";
        final lab = _lab(ctx);
        final id = await _install(ctx);
        final first = await lab.gateway.searchTexts(
          id,
          const PluginTextQuery(text: _query),
        );
        expect(_error(first).code, GatewayErrorCode.rateLimited);
        ctx['text.search.results'] = [first];
      },
    )
    ..then(
      'the host does not call searchTexts on that plugin again for {int} seconds',
      (ctx, args) async {
        final seconds = args[0]! as int;
        final lab = _lab(ctx);
        final id = await _install(ctx);
        final before = lab.calls(id, 'searchTexts');
        // Just before the wait ends: still shut, the plugin is not called.
        lab.now = lab.now.add(Duration(seconds: seconds - 1));
        final shut = await lab.gateway.searchTexts(
          id,
          const PluginTextQuery(text: _query),
        );
        expect(_error(shut).code, GatewayErrorCode.rateLimited);
        expect(_error(shut).reason, 'back-off');
        expect(lab.calls(id, 'searchTexts'), before);
        // At the end of the wait the host calls the plugin again.
        lab.now = lab.now.add(const Duration(seconds: 1));
        final open = await lab.gateway.searchTexts(
          id,
          const PluginTextQuery(text: _query),
        );
        expect(_error(open).code, GatewayErrorCode.rateLimited);
        expect(lab.calls(id, 'searchTexts'), before + 1);
      },
    )
    ..then('getTextDownload remains callable', (ctx, args) async {
      final lab = _lab(ctx);
      final id = await _install(ctx);
      _value(await lab.gateway.getTextDownload(id, _textId, TextFormat.epub));
    })
    ..given(
      'a plugin whose searchTexts loops forever, returns a {int} MB result or returns {int} items',
      (ctx, args) {
        final mb = args[0]! as int;
        final items = args[1]! as int;
        ctx['text.hostile'] = [
          'while (true) {}',
          'var a = []; var n = Math.ceil($mb * 1024 * 1024 / 5000);\n'
              'for (var i = 0; i < n; i++) a.push(item("i" + i, "t".repeat(5000), [fmt("epub")]));\n'
              'return { items: a };',
          'var a = [];\n'
              'for (var i = 0; i < $items; i++) a.push(item("i" + i, "Text", [fmt("epub")]));\n'
              'return { items: a };',
        ];
      },
    )
    ..then(
      'the call is cut off or truncated under the sandbox and output limits',
      (ctx, args) {
        final results = _searchResults(ctx);
        expect(results, hasLength(3));
        for (final r in results) {
          expect(
            _error(r).reason,
            isIn(const [
              'cpu-limit',
              'output-limit',
              'memory-limit',
              'timeout',
            ]),
          );
        }
      },
    )
    ..then('the failure is reported as plugin-fault', (ctx, args) {
      for (final r in _searchResults(ctx)) {
        expect(_error(r).code, GatewayErrorCode.pluginFault);
      }
    })
    ..then('the plugin\'s other entry points stay unaffected', (
      ctx,
      args,
    ) async {
      final lab = _lab(ctx);
      for (final id in ctx['text.search.ids'] as List<String>) {
        _value(await lab.gateway.getTextDownload(id, _textId, TextFormat.epub));
      }
    })
    ..when('the user searches for texts', (ctx, args) async {
      await _searchFirstPage(ctx, _query);
    })
    ..then(
      'the host reports network reason {string} for that plugin without a plugin call',
      (ctx, args) {
        final lab = _lab(ctx);
        final id = (ctx['text.search.ids'] as List<String>).single;
        final e = _error(_searchResults(ctx).single);
        expect(e.code, GatewayErrorCode.network);
        expect(e.reason, args[0]! as String);
        expect(lab.calls(id, 'searchTexts'), 0);
      },
    )
    // ----- gating: capability, exports, disabled plugin.
    ..given('a plugin declaring only the capabilities {string} and {string}', (
      ctx,
      args,
    ) {
      ctx['text.caps'] = {
        _capability(args[0]! as String),
        _capability(args[1]! as String),
      };
    })
    ..given('the plugin also exports the entry points {string} and {string}', (
      ctx,
      args,
    ) {
      ctx['text.exports'] = [args[0]! as String, args[1]! as String];
    })
    ..then('the host never calls the entry point {string}', (ctx, args) async {
      await _expectNotCalled(ctx, args[0]! as String);
    })
    ..then('the host does not call the entry point {string}', (
      ctx,
      args,
    ) async {
      await _expectNotCalled(ctx, args[0]! as String);
    })
    ..then('the plugin is never offered as a source of companion texts', (
      ctx,
      args,
    ) {
      final caps =
          (ctx['text.caps'] as Set<PluginCapability>?) ??
          const {PluginCapability.texts};
      expect(caps.contains(PluginCapability.texts), isFalse);
    })
    ..given('a plugin declaring only the capability {string}', (ctx, args) {
      ctx['text.caps'] = {_capability(args[0]! as String)};
      // Nothing of the texts is exported unless a step says so.
      ctx['text.exports'] = <String>[];
    })
    ..given('the plugin also exports the entry point {string}', (ctx, args) {
      final exports = (ctx['text.exports'] ??= <String>[]) as List<String>;
      exports.add(args[0]! as String);
    })
    ..then('the plugin is never offered as an acquisition route', (
      ctx,
      args,
    ) async {
      // An acquisition route is a plugin whose `account` capability the gate
      // lets `acquire` through: this one is refused as unsupported.
      final caps = (ctx['text.caps'] as Set<PluginCapability>?) ?? const {};
      expect(caps.contains(PluginCapability.account), isFalse);
      final lab = _lab(ctx);
      final id = await _install(ctx);
      final error = await _invoke(lab, id, 'acquire');
      expect(error?.code, GatewayErrorCode.unsupported);
      expect(lab.started[id] ?? const <String>[], isNot(contains('acquire')));
    })
    ..given('the user has disabled the plugin', (ctx, args) {
      ctx['text.enabled'] = false;
    });
}

/// The entry point [entryPoint] is called on the gateway: it must fail and
/// the plugin must not be started for it.
Future<void> _expectNotCalled(ScenarioContext ctx, String entryPoint) async {
  final lab = _lab(ctx);
  final id = await _install(ctx);
  final error = await _invoke(lab, id, entryPoint);
  expect(error, isNotNull, reason: 'the call reached the plugin');
  expect(lab.started[id] ?? const <String>[], isNot(contains(entryPoint)));
}
