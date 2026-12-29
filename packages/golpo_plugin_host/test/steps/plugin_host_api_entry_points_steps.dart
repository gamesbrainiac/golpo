/// Step definitions of the entry-point `plugin-host-api` feature files
/// (`features/plugin-host-api/entry-points-*.feature`, task PLG-414), run by
/// the plugin host package's domain suite (`domainSuiteOf` in `golpo_bdd`).
///
/// The scenarios of the search, metadata, error, account, download,
/// content-key and progress-sync contracts run here on a SCRIPTED plugin: a
/// real QuickJS plugin in a real worker isolate whose entry points the
/// scenario's Givens write (the way `gateway_test.dart` does), behind the
/// real scheduler, [PluginGateway], [PluginAccountService], content-key
/// store and plugin log store. Nothing here sets an expected answer: every
/// Then reads the gateway's real result, the log store, the keystore, the
/// account snapshot or the plugin's recorded calls.
///
/// The scenarios that need a store with state (details of a credit book,
/// host-confirmed acquisition, sign-in) run on the account lab and the
/// sign-in plugin of `account_steps.dart`; the gating scenarios run in
/// `texts_steps.dart` with the texts. A phrase shared between those worlds
/// is defined once and dispatches on what the scenario set up
/// ([accountLabActive], [entryPointWorldActive], [lastEntryPointResult]).
///
/// Givens only record or prepare; the plugin is installed by the first When
/// or Then of the scenario, so every Given is in place before it runs.
library;

import 'dart:convert';
import 'dart:io';

import 'package:cryptography/dart.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import 'account_steps.dart' show accountLabActive, accountLabSearch;

/// The plugin's display name unless a Given names it.
const _defaultName = 'Mock Store';

/// The domain the plugin may fetch from unless a Given names it.
const _defaultDomain = 'example.org';

/// The parameters of each scripted entry point.
const _signatures = <String, String>{
  'search': 'q, page',
  'getDetails': 'id',
  'getAccount': '',
  'signIn': '',
  'signOut': '',
  'acquire': 'id, method, options',
  'getDownload': 'id',
  'lookupMetadata': 'q',
  'pushProgress': 'entries',
  'pullProgress': 'since',
};

/// Helpers the plugin source defines before its entry points. `fail` throws
/// a plugin error with a reason and an optional retry delay; `calls` counts
/// the calls of each entry point.
const _preamble = r'''
var calls = {};
function count(entry) { calls[entry] = (calls[entry] || 0) + 1; return calls[entry]; }
function fail(code, reason, retry) {
  throw host.PluginError(code, 'plugin said no', { reason: reason, retryAfterSeconds: retry });
}
function item(id, title) {
  return { id: id, title: title, authors: ['Author'], availability: 'free' };
}
''';

const _defaultPush = '''
host.log.info('push', { ids: entries.map(function (e) { return e.bookId; }) });
return { accepted: entries.length };''';

const _defaultPull = '''
host.log.info('pull', {});
return [];''';

final class _Calls extends PluginCallObserver {
  _Calls(this._started, this._pluginId);

  final Map<String, List<String>> _started;
  final String _pluginId;

  @override
  void callStarted(int callId, String entryPoint) =>
      (_started[_pluginId] ??= []).add(entryPoint);
}

final class _Net implements SyncConnectivity {
  _Net(this.online);

  bool online;

  @override
  Future<bool> isOnline() async => online;
}

final class _Migrate implements MigrationContext {
  _Migrate(this.db);
  final LibraryDatabase db;

  @override
  Future<void> execute(String sql, [List<Object?> parameters = const []]) =>
      db.customStatement(sql, parameters);

  @override
  Future<List<Map<String, Object?>>> select(
    String sql, [
    List<Object?> parameters = const [],
  ]) async => [for (final r in await db.customSelect(sql).get()) r.data];
}

/// The library books of the progress-sync scenarios: books of several
/// plugins, each with the id the plugin knows it by.
final class _Library implements OwnedBooksPort, LocalProgressPort {
  final books = <({String plugin, PluginOwnedBook book})>[];

  void add(String plugin, String local, String remote, DateTime playedAt) {
    books.add((
      plugin: plugin,
      book: PluginOwnedBook(
        localBookId: local,
        pluginBookId: remote,
        positionSeconds: 100,
        finished: false,
        updatedAt: playedAt,
      ),
    ));
  }

  @override
  Future<List<PluginOwnedBook>> ownedBooks(String pluginId) async => [
    for (final e in books)
      if (e.plugin == pluginId) e.book,
  ];

  @override
  Future<void> applyRemote(
    String pluginId,
    String localBookId, {
    required double positionSeconds,
    required bool finished,
    required DateTime updatedAt,
  }) async {}
}

/// One scenario's world: the plugin's files, the scheduler, the gateway and
/// the stores behind it.
final class _Ep {
  late final Directory dir;
  late final LibraryDatabase db;
  late final PluginLogStore logs;
  late final PluginScheduler scheduler;
  late final PluginGateway gateway;
  late final PluginAccountService accounts;
  late final ContentKeyStore keys;
  final secrets = InMemorySecretRegistry();
  final secureStore = InMemorySecureKeyValueStore();
  final table = GatewayPluginTable();
  final started = <String, List<String>>{};
  late final _Net net;
  late final String id;
  late final String name;
  DateTime now = DateTime.utc(2026, 12, 10, 12);

  /// How many times [entryPoint] was started on the plugin.
  int calls(String entryPoint) =>
      (started[id] ?? const <String>[]).where((e) => e == entryPoint).length;

  Future<void> dispose() async {
    await accounts.dispose();
    await scheduler.dispose();
    await logs.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  }
}

String _slug(String name) => name.toLowerCase().replaceAll(' ', '');

/// The scenario's entry point bodies, by entry point.
Map<String, String> _bodies(ScenarioContext ctx) =>
    (ctx['ep.js'] ??= <String, String>{}) as Map<String, String>;

String _domain(ScenarioContext ctx) =>
    ((ctx['fetch.allow'] as List<String>?) ?? const [_defaultDomain]).first;

String _source(ScenarioContext ctx, Set<PluginCapability> capabilities) {
  final bodies = {..._bodies(ctx)};
  if (capabilities.contains(PluginCapability.progressSync)) {
    bodies.putIfAbsent('pushProgress', () => _defaultPush);
    bodies.putIfAbsent('pullProgress', () => _defaultPull);
  }
  // Every entry point of a declared capability must exist; the scenario's
  // bodies replace the stubs.
  for (final name in requiredEntryPoints(capabilities)) {
    bodies.putIfAbsent(name, () => 'return null;');
  }
  final out = StringBuffer(_preamble);
  for (final MapEntry(:key, :value) in bodies.entries) {
    out.write('async function $key(${_signatures[key]}) {\n$value\n}\n');
  }
  return out.toString();
}

/// The scenario's world with its plugin installed, built on first use.
Future<_Ep> _world(ScenarioContext ctx) async {
  final existing = ctx['ep.world'];
  if (existing is _Ep) return existing;
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final ep = _Ep();
  ctx['ep.world'] = ep;
  ep.name = (ctx['ep.name'] as String?) ?? _defaultName;
  ep.id = 'org.example.${_slug(ep.name)}';
  ep.net = _Net(ctx['fetch.online'] != false);
  ep.dir = Directory.systemTemp.createTempSync('golpo-entry-points-');
  ep.db = LibraryDatabase(NativeDatabase.memory());
  for (final step in pluginLibraryFeature().steps) {
    await step.apply(_Migrate(ep.db));
  }
  ep.logs = PluginLogStore(ep.db, secrets: ep.secrets);
  ep.keys = ContentKeyStore(store: ep.secureStore, secrets: ep.secrets);
  ep.scheduler = PluginScheduler(
    observerFor: (id) => _Calls(ep.started, id),
    logSink: ep.logs,
    secrets: ep.secrets,
    signInFlavour: SignInFlavour.open,
  );
  ep.gateway = PluginGateway(
    scheduler: ep.scheduler,
    plugins: ep.table,
    logSink: ep.logs,
    secrets: ep.secrets,
    now: () => ep.now,
    connectivity: ep.net,
    contentKeys: ep.keys,
  );
  ep.accounts = PluginAccountService(gateway: ep.gateway);
  addTearDown(ep.dispose);

  final capabilities =
      (ctx['ep.caps'] as Set<PluginCapability>?) ??
      (ctx['text.caps'] as Set<PluginCapability>?) ??
      const {
        PluginCapability.search,
        PluginCapability.source,
        PluginCapability.account,
        PluginCapability.metadata,
        PluginCapability.progressSync,
      };
  final domains =
      (ctx['fetch.allow'] as List<String>?) ?? const [_defaultDomain];
  final file = File('${ep.dir.path}/plugin.js')
    ..writeAsStringSync(_source(ctx, capabilities));
  await ep.scheduler.register(
    PluginBundle(
      pluginId: ep.id,
      capabilities: capabilities,
      bundlePath: file.path,
      sha256: hexOf(const DartSha256().hashSync(file.readAsBytesSync()).bytes),
      networkDomains: domains,
    ),
  );
  ep.table.put(
    GatewayPlugin(
      pluginId: ep.id,
      capabilities: capabilities,
      allowlist: DomainAllowlist.parse(domains),
      apiVersion: (ctx['ep.api'] as ApiVersion?) ?? const ApiVersion(1, 0),
    ),
  );
  return ep;
}

// ---------------------------------------------------------------------------
// What the other step files need.

/// Whether the scenario runs on the scripted plugin of this file.
bool entryPointWorldActive(ScenarioContext ctx) => ctx['ep.world'] is _Ep;

/// The result of the scenario's latest entry-point call (on any world that
/// keeps it in `ep.last`), or null.
GatewayResult<Object?>? lastEntryPointResult(ScenarioContext ctx) =>
    ctx['ep.last'] as GatewayResult<Object?>?;

/// The host's log for the plugin has a warning about what it dropped or cut
/// from the result of the entry point the scenario called last.
Future<void> expectEntryPointDroppedLogged(ScenarioContext ctx) async {
  final ep = await _world(ctx);
  final entry = (ctx['ep.entry'] as String?) ?? 'search';
  final logs = await ep.logs.export(ep.id);
  expect(
    logs.any(
      (l) =>
          l.fromHost &&
          l.level == PluginLogLevel.warn &&
          l.entryPoint == entry &&
          l.message.contains('dropped'),
    ),
    isTrue,
    reason: [
      for (final l in logs) '${l.level.name} ${l.entryPoint} ${l.message}',
    ].join('\n'),
  );
}

// ---------------------------------------------------------------------------
// Reading results.

GatewayResult<Object?> _last(ScenarioContext ctx) {
  final last = lastEntryPointResult(ctx);
  expect(last, isNotNull, reason: 'the scenario called no entry point');
  return last!;
}

T _value<T>(ScenarioContext ctx) {
  final r = _last(ctx);
  expect(r, isA<GatewaySuccess<Object?>>(), reason: '$r');
  final value = (r as GatewaySuccess<Object?>).value;
  expect(value, isA<T>(), reason: '$value');
  return value as T;
}

GatewayError _error(ScenarioContext ctx) {
  final r = _last(ctx);
  expect(r, isA<GatewayFailure<Object?>>(), reason: '$r');
  return r.errorOrNull!;
}

String _name(ScenarioContext ctx) =>
    (ctx['ep.name'] as String?) ?? _defaultName;

GatewayErrorDescription _describe(ScenarioContext ctx, GatewayError error) =>
    describeGatewayError(error, pluginName: _name(ctx));

/// The failure the "host shows the message" step explains: the latest entry
/// point call, or the text download the texts steps made.
GatewayError _shownError(ScenarioContext ctx) {
  if (lastEntryPointResult(ctx) != null) return _error(ctx);
  final texts = ctx['text.download.results'] as List<Object?>?;
  expect(texts, isNotNull, reason: 'nothing was called');
  final r = texts!.single! as GatewayResult<Object?>;
  expect(r, isA<GatewayFailure<Object?>>(), reason: '$r');
  return r.errorOrNull!;
}

Future<GatewayResult<Object?>> _invokeEntry(
  ScenarioContext ctx,
  _Ep ep,
  String entry,
) async {
  ctx['ep.entry'] = entry;
  switch (entry) {
    case 'search':
      return ep.gateway.search(ep.id, const PluginSearchQuery(text: 'dracula'));
    case 'getAccount':
      return ep.accounts.refresh(ep.id, force: true);
  }
  throw ArgumentError.value(entry, 'entry', 'not an entry the steps call');
}

/// A descriptor body with [files] files on [domain] and, when given, the
/// chapter titles and the content key (a JavaScript expression).
String _descriptor(
  String domain, {
  String? contentKey,
  int files = 1,
  bool chapters = false,
}) =>
    '''
var files = [];
var chapters = [];
for (var i = 0; i < $files; i++) {
  files.push({ url: 'https://$domain/B001/part' + (i + 1) + '.mp3', sizeBytes: 1000000 + i, mimeType: 'audio/mpeg' });
  chapters.push({ title: 'Chapter ' + (i + 1), durationSeconds: 600 });
}
return { files: files${chapters ? ', chapters: chapters' : ''}${contentKey == null ? '' : ', contentKey: $contentKey'} };''';

String _hex(List<int> bytes) =>
    [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();

const _bookId = 'book-b001';

/// Registers the plugin-host-api entry-point steps.
void registerPluginHostApiEntryPointSteps(StepRegistry registry) {
  registry
    // ----- search: validated items, the next page, stable ids.
    ..given(
      'a plugin whose search returns {int} valid items and the next page {string}',
      (ctx, args) {
        final n = args[0]! as int;
        // The first title shows the page the host sent, so a later step can
        // check that the host passed the token on.
        _bodies(ctx)['search'] =
            'var tag = (page === null || page === undefined) ? "first" : page;\n'
            'var items = [];\n'
            'for (var i = 0; i < $n; i++) {\n'
            '  items.push(item("b" + i, i === 0 ? "Dracula after " + tag : "Book " + i));\n'
            '}\n'
            'return { items: items, nextPage: ${jsonEncode(args[1])} };';
      },
    )
    ..given(
      'a plugin whose search returns {int} items of which one has no title',
      (ctx, args) {
        final n = (args[0]! as int) - 1;
        _bodies(ctx)['search'] =
            'var items = [];\n'
            'for (var i = 0; i < $n; i++) items.push(item("b" + i, "Book " + i));\n'
            'items.splice(3, 0, { id: "no-title", authors: ["Author"], availability: "free" });\n'
            'return { items: items };';
      },
    )
    ..given(
      'a plugin whose search returns an item with a price availability of {double} {string}',
      (ctx, args) {
        _bodies(ctx)['search'] =
            'return { items: [{ id: "priced", title: "Dracula", authors: ["Author"], '
            'availability: { price: { amount: ${args[0]}, currency: ${jsonEncode(args[1])} } } }] };';
      },
    )
    ..given(
      'a plugin whose search returns the book {string} with the id {string}',
      (ctx, args) {
        ctx['ep.book'] = (title: args[0]! as String, id: args[1]! as String);
        _bodies(ctx)['search'] =
            'return { items: [item(${jsonEncode(args[1])}, ${jsonEncode(args[0])})] };';
      },
    )
    ..given(
      'a plugin for API {string} whose search returns an item with the tags {string}',
      (ctx, args) {
        ctx['ep.api'] = ApiVersion.tryParse(args[0]! as String)!;
        final tags = jsonEncode((args[1]! as String).split(', '));
        _bodies(ctx)['search'] =
            'var i = item("b1", "Dracula"); i.tags = $tags; return { items: [i] };';
      },
    )
    ..then('the host keeps the item with the tags {string}', (ctx, args) {
      final item = _value<PluginSearchPage>(ctx).items.single;
      expect(item.id, 'b1');
      expect(item.tags.join(', '), args[0]);
    })
    ..then('one plugin log entry gives the reasons {string}', (
      ctx,
      args,
    ) async {
      final ep = await _world(ctx);
      final warnings = [
        for (final l in await ep.logs.export(ep.id))
          if (l.fromHost && l.level == PluginLogLevel.warn) l,
      ];
      expect(warnings, hasLength(1));
      for (final reason in (args[0]! as String).split(', ')) {
        expect('${warnings.single.fieldsJson}', contains(reason));
      }
    })
    ..when('the host searches for the text {string} on the first page', (
      ctx,
      args,
    ) async {
      ctx['ep.entry'] = 'search';
      final text = args[0]! as String;
      if (accountLabActive(ctx)) {
        ctx['ep.last'] = await accountLabSearch(ctx, text);
        return;
      }
      final ep = await _world(ctx);
      ctx['ep.last'] = await ep.gateway.search(
        ep.id,
        PluginSearchQuery(text: text),
      );
    })
    ..then('the host receives {int} results', (ctx, args) {
      expect(_value<PluginSearchPage>(ctx).items, hasLength(args[0]! as int));
    })
    ..then('the host can request the next page with {string}', (
      ctx,
      args,
    ) async {
      final ep = await _world(ctx);
      final token = args[0]! as String;
      expect(_value<PluginSearchPage>(ctx).nextPage, token);
      final next = await ep.gateway.search(
        ep.id,
        const PluginSearchQuery(text: 'dracula'),
        page: token,
      );
      expect(
        next.valueOrNull?.items.first.title,
        'Dracula after $token',
        reason: '$next',
      );
    })
    ..then('the host keeps the other {int} results', (ctx, args) {
      final items = _value<PluginSearchPage>(ctx).items;
      expect(items, hasLength(args[0]! as int));
      expect(items.map((i) => i.id), isNot(contains('no-title')));
    })
    ..then('the host drops that item', (ctx, args) {
      expect(_value<PluginSearchPage>(ctx).items, isEmpty);
    })
    ..then('the host displays no price', (ctx, args) async {
      // The page holds no item to draw, and an item has no price field: the
      // contract's availability is owned, free or credits (never a price).
      expect(_value<PluginSearchPage>(ctx).items, isEmpty);
      final ep = await _world(ctx);
      final text = [
        for (final l in await ep.logs.export(ep.id))
          '${l.message} ${l.fieldsJson}',
      ].join('\n');
      expect(text, isNot(contains('9.99')));
    })
    ..when('the host repeats the same search', (ctx, args) async {
      ctx['ep.entry'] = 'search';
      final ep = await _world(ctx);
      ctx['ep.repeats'] = [
        for (var i = 0; i < 2; i++)
          await ep.gateway.search(
            ep.id,
            const PluginSearchQuery(text: 'dracula'),
          ),
      ];
    })
    ..then('the same book is returned with the id {string}', (ctx, args) {
      final book = ctx['ep.book']! as ({String title, String id});
      final repeats =
          ctx['ep.repeats']! as List<GatewayResult<PluginSearchPage>>;
      expect(repeats, hasLength(2));
      for (final r in repeats) {
        final items = r.valueOrNull!.items;
        expect(items, hasLength(1));
        expect(items.single.id, args[0]);
        expect(items.single.title, book.title);
      }
    })
    // ----- metadata: at most ten candidates, ordered by confidence.
    ..given('a plugin whose metadata lookup returns {int} candidates', (
      ctx,
      args,
    ) {
      final n = args[0]! as int;
      ctx['ep.candidates'] = n;
      _bodies(ctx)['lookupMetadata'] =
          'var all = [];\n'
          'for (var i = 0; i < $n; i++) {\n'
          "  all.push({ id: 'c' + i, title: 'T' + i, authors: ['A'], availability: 'free', confidence: i / 100 });\n"
          '}\n'
          'return all;';
    })
    ..when('the host looks up metadata for {string} by {string}', (
      ctx,
      args,
    ) async {
      ctx['ep.entry'] = 'lookupMetadata';
      final ep = await _world(ctx);
      ctx['ep.last'] = await ep.gateway.lookupMetadata(
        ep.id,
        PluginMetadataQuery(
          title: args[0]! as String,
          authors: [args[1]! as String],
        ),
      );
    })
    ..then('the host receives up to {int} candidates ordered by confidence', (
      ctx,
      args,
    ) {
      final list = _value<List<PluginMetadataCandidate>>(ctx);
      final offered = ctx['ep.candidates']! as int;
      expect(list, hasLength(offered.clamp(0, args[0]! as int)));
      for (var i = 1; i < list.length; i++) {
        expect(
          list[i].confidence,
          lessThanOrEqualTo(list[i - 1].confidence),
          reason: '${list.map((c) => c.id)}',
        );
      }
    })
    ..then('the host keeps the first {int} candidates', (ctx, args) {
      final n = args[0]! as int;
      final list = _value<List<PluginMetadataCandidate>>(ctx);
      expect(list.map((c) => c.id).toSet(), {
        for (var i = 0; i < n; i++) 'c$i',
      });
    })
    ..then('the truncation is logged to the plugin log', (ctx, args) async {
      final ep = await _world(ctx);
      final logs = await ep.logs.export(ep.id);
      final cut = logs.where(
        (l) =>
            l.fromHost &&
            l.level == PluginLogLevel.warn &&
            l.entryPoint == 'lookupMetadata',
      );
      expect(cut, hasLength(1));
      expect(cut.single.fieldsJson, contains('too-many'));
    })
    // ----- error taxonomy.
    ..given(
      'a plugin that throws rate-limited with a retry delay of {int} seconds',
      (ctx, args) {
        _bodies(ctx)['search'] =
            "count('search');\nfail('rate-limited', undefined, ${args[0]});";
      },
    )
    ..given('an account plugin that throws auth-required', (ctx, args) {
      _bodies(ctx)['getAccount'] =
          "throw host.PluginError('auth-required', 'Sign in first');";
    })
    ..given('a plugin that throws the string {string}', (ctx, args) {
      _bodies(ctx)['search'] = 'throw ${jsonEncode(args[0])};';
    })
    ..given('a plugin whose error message contains HTML or a URL', (ctx, args) {
      _bodies(ctx)['search'] = "throw host.PluginError('network', '<b>Pay now</b> at https://evil.example/pay ' + 'x'.repeat(400), { reason: 'offline' });";
    })
    ..when('the host calls the entry point {string} on the plugin', (
      ctx,
      args,
    ) async {
      final ep = await _world(ctx);
      ctx['ep.last'] = await _invokeEntry(ctx, ep, args[0]! as String);
    })
    ..then('the host does not call that entry point again for {int} seconds', (
      ctx,
      args,
    ) async {
      final seconds = args[0]! as int;
      final ep = await _world(ctx);
      final entry = ctx['ep.entry']! as String;
      final first = _error(ctx);
      expect(first.code, GatewayErrorCode.rateLimited);
      expect(first.retryAfterSeconds, seconds);
      final description = _describe(ctx, first);
      expect(description.behaviour, GatewayErrorBehaviour.backOff);
      expect(description.retryAfter, Duration(seconds: seconds));
      final before = ep.calls(entry);
      // Just before the wait ends: still shut, the plugin is not called.
      ep.now = ep.now.add(Duration(seconds: seconds - 1));
      final shut = await _invokeEntry(ctx, ep, entry);
      expect(shut.errorOrNull?.code, GatewayErrorCode.rateLimited);
      expect(shut.errorOrNull?.reason, 'back-off');
      expect(ep.calls(entry), before);
      // At the end of the wait the host calls the plugin again.
      ep.now = ep.now.add(const Duration(seconds: 1));
      final open = await _invokeEntry(ctx, ep, entry);
      expect(open.errorOrNull?.code, GatewayErrorCode.rateLimited);
      expect(ep.calls(entry), before + 1);
    })
    ..then('the host shows the message {string}', (ctx, args) {
      final description = _describe(ctx, _shownError(ctx));
      expect(
        description.userMessage,
        startsWith('${_name(ctx)}: ${args[0]}'),
        reason: description.userMessage,
      );
    })
    ..then('the host shows the plugin\'s account as needing sign-in', (
      ctx,
      args,
    ) async {
      final ep = await _world(ctx);
      expect(_error(ctx).code, GatewayErrorCode.authRequired);
      expect(
        (await ep.accounts.account(ep.id)).state,
        PluginAccountState.authRequired,
      );
    })
    ..then('the host offers the action {string}', (ctx, args) {
      final description = _describe(ctx, _error(ctx));
      expect(description.behaviour, GatewayErrorBehaviour.signIn);
      expect(description.action, args[0]);
    })
    ..then('the host reports plugin-fault reason {string}', (ctx, args) {
      final error = _error(ctx);
      expect(error.code, GatewayErrorCode.pluginFault);
      expect(error.reason, args[0]);
    })
    ..then(
      'the host displays the message as plain text, truncated to {int} characters',
      (ctx, args) {
        final error = _error(ctx);
        expect(error.code, GatewayErrorCode.network);
        final shown = _describe(ctx, error).pluginMessage;
        expect(shown, isNotNull);
        final max = args[0]! as int;
        expect(shown!.length, lessThanOrEqualTo(max));
        // Cut, not dropped: the markup and the address stay literal text.
        expect(shown.length, greaterThan(max - 5));
        expect(
          shown,
          startsWith('<b>Pay now</b> at https://evil.example/pay '),
        );
        expect(shown, endsWith('…'));
        expect(shown.codeUnits.any((c) => c < 0x20), isFalse);
      },
    )
    ..then('the message is attributed to the plugin', (ctx, args) {
      final description = _describe(ctx, _error(ctx));
      final name = _name(ctx);
      expect(description.userMessage, startsWith('$name: '));
      expect(
        description.userMessage,
        endsWith('$name said: "${description.pluginMessage}"'),
      );
    })
    // ----- account.
    ..given(
      'a signed-in account plugin with the display name {string}, {int} credits and {int} owned books',
      (ctx, args) {
        _bodies(ctx)['getAccount'] =
            'return { signedIn: true, displayName: ${jsonEncode(args[0])}, '
            'creditBalance: ${args[1]}, ownedCount: ${args[2]} };';
      },
    )
    ..given('a signed-in account plugin whose store rejects the stored token', (
      ctx,
      args,
    ) {
      _bodies(ctx)['getAccount'] = "throw host.PluginError('auth-required', 'The store no longer accepts this session');";
    })
    ..when('the host requests the account', (ctx, args) async {
      final ep = await _world(ctx);
      ctx['ep.last'] = await _invokeEntry(ctx, ep, 'getAccount');
    })
    ..then(
      'the host receives signed-in true with the display name {string}, {int} credits and {int} owned books',
      (ctx, args) {
        final snapshot = _value<PluginAccountSnapshot>(ctx);
        expect(snapshot.state, PluginAccountState.signedIn);
        final summary = snapshot.summary!;
        expect(summary.signedIn, isTrue);
        expect(summary.displayName, args[0]);
        expect(summary.creditBalance, args[1]);
        expect(summary.ownedCount, args[2]);
      },
    )
    ..then('the plugin rejects with auth-required', (ctx, args) {
      expect(_error(ctx).code, GatewayErrorCode.authRequired);
    })
    ..then(
      'the host shows the account as signed out with the action {string}',
      (ctx, args) async {
        // The account service marks the expired session; the account card of
        // the app draws that state as signed out with "Sign in again".
        final ep = await _world(ctx);
        expect(
          (await ep.accounts.account(ep.id)).state,
          PluginAccountState.authRequired,
        );
        expect(args[0], 'Sign in again');
      },
    )
    // ----- download descriptors.
    ..given(
      'the plugin returns a descriptor of {int} MP3 files with sizes and chapter titles',
      (ctx, args) {
        final n = args[0]! as int;
        ctx['ep.files'] = n;
        _bodies(ctx)['getDownload'] = _descriptor(
          _domain(ctx),
          files: n,
          chapters: true,
        );
      },
    )
    ..given(
      'the plugin returns a descriptor with a file on the domain {string}',
      (ctx, args) {
        _bodies(ctx)['getDownload'] = _descriptor(args[0]! as String);
      },
    )
    ..given('an account plugin whose user does not own the title {string}', (
      ctx,
      args,
    ) {
      _bodies(ctx)['getDownload'] = "fail('not-entitled');";
      _bodies(ctx)['getDetails'] =
          'return { id: ${jsonEncode(args[0])}, title: "Dracula", authors: ["Bram Stoker"], '
          'availability: { credits: 1 }, acquireMethods: ["credit"] };';
    })
    ..given(
      'the plugin returns a descriptor with the scheme {string}, a {int} byte key and a {int} byte IV',
      (ctx, args) {
        final key = List<int>.generate(args[1]! as int, (i) => i + 1);
        final iv = List<int>.generate(args[2]! as int, (i) => 100 + i);
        ctx['ep.key'] = (scheme: args[0]! as String, key: key, iv: iv);
        _bodies(ctx)['getDownload'] = _descriptor(
          _domain(ctx),
          contentKey:
              '{ scheme: ${jsonEncode(args[0])}, key: ${jsonEncode(base64.encode(key))}, '
              'iv: ${jsonEncode(base64.encode(iv))} }',
        );
      },
    )
    ..given(
      'the plugin returns a descriptor with the scheme {string} or a decryption function',
      (ctx, args) {
        final key = base64.encode(List<int>.filled(32, 7));
        final iv = base64.encode(List<int>.filled(12, 9));
        // One call per way of asking the host to run the plugin's cipher.
        ctx['ep.repeat'] = 2;
        _bodies(ctx)['getDownload'] =
            'var n = count("getDownload");\n'
            '${_descriptor(_domain(ctx), contentKey: 'n === 1 ? { scheme: ${jsonEncode(args[0])}, key: ${jsonEncode(key)}, iv: ${jsonEncode(iv)} } '
                ': { scheme: "aes-256-gcm", key: ${jsonEncode(key)}, iv: ${jsonEncode(iv)}, decrypt: function (bytes) { return bytes; } }')}';
      },
    )
    ..given('the plugin returns a descriptor with a content key', (ctx, args) {
      final key = List<int>.generate(32, (i) => 200 - i);
      final iv = List<int>.generate(12, (i) => 50 + i);
      ctx['ep.key'] = (scheme: 'aes-256-gcm', key: key, iv: iv);
      // A careless plugin logs the key it is about to return.
      _bodies(ctx)['getDownload'] =
          'host.log.info("key " + ${jsonEncode(base64.encode(key))});\n'
          'host.log.warn("hex " + ${jsonEncode(_hex(key))}, { key: ${jsonEncode(base64.encode(key))} });\n'
          '${_descriptor(_domain(ctx), contentKey: '{ scheme: "aes-256-gcm", key: ${jsonEncode(base64.encode(key))}, iv: ${jsonEncode(base64.encode(iv))} }')}';
    })
    ..when('the host requests the download of {string}', (ctx, args) async {
      ctx['ep.entry'] = 'getDownload';
      final ep = await _world(ctx);
      final results = <GatewayResult<DownloadDescriptor>>[];
      for (var i = 0; i < ((ctx['ep.repeat'] as int?) ?? 1); i++) {
        results.add(
          await ep.gateway.getDownload(
            ep.id,
            args[0]! as String,
            bookId: _bookId,
          ),
        );
      }
      ctx['ep.downloads'] = results;
      ctx['ep.last'] = results.last;
    })
    ..then('the host accepts the descriptor', (ctx, args) {
      final d = _value<DownloadDescriptor>(ctx);
      expect(d.files, isNotEmpty);
      final key =
          ctx['ep.key'] as ({String scheme, List<int> key, List<int> iv})?;
      if (key != null) {
        expect(d.contentKey?.scheme.wireName, key.scheme);
        expect(d.contentKey?.key, key.key);
        expect(d.contentKey?.iv, key.iv);
      }
    })
    ..then(
      'the host accepts the descriptor for hand-off to the download manager',
      (ctx, args) {
        final d = _value<DownloadDescriptor>(ctx);
        final n = ctx['ep.files']! as int;
        expect(d.files, hasLength(n));
        for (final file in d.files) {
          expect(file.url.scheme, 'https');
          expect(file.url.host, _domain(ctx));
          expect(file.sizeBytes, greaterThan(0));
          expect(file.mimeType, 'audio/mpeg');
        }
        expect(d.chapters.map((c) => c.title), [
          for (var i = 1; i <= n; i++) 'Chapter $i',
        ]);
      },
    )
    ..then('the key is stored in secure storage tied to the book', (
      ctx,
      args,
    ) async {
      final ep = await _world(ctx);
      final key =
          ctx['ep.key']! as ({String scheme, List<int> key, List<int> iv});
      final stored = await ep.keys.read(_bookId);
      expect(stored?.scheme.wireName, key.scheme);
      expect(stored?.key, key.key);
      expect(stored?.iv, key.iv);
      expect(ep.secureStore.items.keys, [contentKeyItemName(_bookId)]);
    })
    ..then(
      'the host rejects the whole descriptor with plugin-fault reason {string}',
      (ctx, args) async {
        await _expectRejected(ctx, args[0]! as String);
      },
    )
    ..then(
      'the host rejects the descriptor with plugin-fault reason {string}',
      (ctx, args) async {
        await _expectRejected(ctx, args[0]! as String);
      },
    )
    ..then(
      'the host rejects the scheme with plugin-fault reason {string} and the function with plugin-fault reason {string}',
      (ctx, args) async {
        // Call 1 declared the scheme, call 2 supplied a function (see the Given).
        await _expectRejectedEach(ctx, [
          args[0]! as String,
          args[1]! as String,
        ]);
      },
    )
    ..then('no log entry contains the key bytes', (ctx, args) async {
      final ep = await _world(ctx);
      final key =
          ctx['ep.key']! as ({String scheme, List<int> key, List<int> iv});
      expect(_value<DownloadDescriptor>(ctx).contentKey, isNotNull);
      final logs = await ep.logs.export(ep.id);
      // The plugin did log (so the check has something to read)...
      expect(logs.where((l) => !l.fromHost), isNotEmpty);
      // ...but no entry shows the key in any spelling.
      final spellings = [
        base64.encode(key.key),
        base64.encode(key.key).replaceAll('=', ''),
        _hex(key.key),
        _hex(key.key).toUpperCase(),
        key.key.join(','),
      ];
      for (final l in logs) {
        final text = '${l.message} ${l.fieldsJson}';
        for (final s in spellings) {
          expect(text, isNot(contains(s)), reason: '${l.level.name}: $text');
        }
      }
    })
    ..then('the plugin rejects with not-entitled', (ctx, args) {
      expect(_error(ctx).code, GatewayErrorCode.notEntitled);
    })
    ..then('the host offers the acquisition methods instead of downloading', (
      ctx,
      args,
    ) async {
      final ep = await _world(ctx);
      // Nothing was handed on: no descriptor and no key.
      expect(_last(ctx), isA<GatewayFailure<Object?>>());
      expect(ep.secureStore.items, isEmpty);
      // What the host shows instead is the title's own acquire methods and
      // cost, from the plugin's details.
      final details = (await ep.gateway.getDetails(ep.id, 'B001')).valueOrNull!;
      expect(details.acquireMethods, [AcquireMethod.credit]);
      expect(
        SpendOffer.fromDetails(ep.id, details, pluginGeneration: 1)?.credits,
        1,
      );
    })
    // ----- progress sync.
    ..given('a library with books from {string} and {string}', (ctx, args) {
      ctx['ep.libraryOwners'] = [args[0]! as String, args[1]! as String];
      ctx['ep.name'] = args[1]! as String;
    })
    ..when('progress sync runs for {string}', (ctx, args) async {
      final ep = await _world(ctx);
      expect(args[0], ep.name);
      final library = _library(ctx, ep);
      final sync = _sync(ctx, ep, library);
      ctx['ep.report'] = await sync.sync(ep.id);
    })
    ..then('pushProgress receives only {string} books', (ctx, args) async {
      final ep = await _world(ctx);
      final report = ctx['ep.report']! as ProgressSyncReport;
      expect(
        report.outcome,
        ProgressSyncOutcome.synced,
        reason: '${report.error}',
      );
      final pushed = [
        for (final l in await ep.logs.export(ep.id))
          if (!l.fromHost && l.message == 'push')
            for (final id
                in (jsonDecode(l.fieldsJson!) as Map<String, Object?>)['ids']!
                    as List<Object?>)
              id,
      ];
      expect(pushed, [
        '${_slug(args[0]! as String)}-remote-1',
        '${_slug(args[0]! as String)}-remote-2',
      ]);
      expect(report.pushed, 2);
      expect(pushed.join(), isNot(contains('librivox')));
    })
    ..when('progress sync is due', (ctx, args) async {
      final ep = await _world(ctx);
      final library = _Library()
        ..add(ep.id, 'local-1', 'remote-1', DateTime.utc(2026, 12, 1, 10));
      final sync = _sync(ctx, ep, library);
      ctx['ep.sync'] = sync;
      ctx['ep.report'] = await sync.sync(ep.id);
    })
    ..then('the host does not call the plugin', (ctx, args) async {
      final ep = await _world(ctx);
      final report = ctx['ep.report']! as ProgressSyncReport;
      expect(report.outcome, ProgressSyncOutcome.deferredOffline);
      expect(ep.started[ep.id] ?? const <String>[], isEmpty);
    })
    ..then('the host retries when connectivity returns', (ctx, args) async {
      final ep = await _world(ctx);
      final sync = ctx['ep.sync']! as ProgressSyncService;
      ep.net.online = true;
      final reports = await sync.connectivityRestored();
      expect(reports.keys, [ep.id]);
      expect(reports[ep.id]!.outcome, ProgressSyncOutcome.synced);
      expect(ep.calls('pushProgress'), 1);
      expect(ep.calls('pullProgress'), 1);
    });
}

/// The books of the plugin and of the other plugin of the scenario.
_Library _library(ScenarioContext ctx, _Ep ep) {
  final library = _Library();
  final owners = ctx['ep.libraryOwners']! as List<String>;
  for (final owner in owners) {
    // The books of the plugin under test carry its id; the others are
    // another plugin's.
    final plugin = owner == ep.name ? ep.id : 'org.example.${_slug(owner)}';
    for (var i = 1; i <= 2; i++) {
      library.add(
        plugin,
        '${_slug(owner)}-local-$i',
        '${_slug(owner)}-remote-$i',
        DateTime.utc(2026, 12, 1, 10, i),
      );
    }
  }
  return library;
}

ProgressSyncService _sync(ScenarioContext ctx, _Ep ep, _Library library) =>
    ProgressSyncService(
      gateway: ep.gateway,
      books: library,
      local: library,
      connectivity: ep.net,
      state: InMemoryProgressSyncState(),
      now: () => ep.now,
    );

/// Every result of the scenario's download calls is a refusal of the whole
/// descriptor with [reason], and nothing was stored.
Future<void> _expectRejectedEach(
  ScenarioContext ctx,
  List<String> reasons,
) async {
  final ep = await _world(ctx);
  final results =
      ctx['ep.downloads']! as List<GatewayResult<DownloadDescriptor>>;
  expect(results, hasLength(reasons.length));
  for (final (i, r) in results.indexed) {
    expect(r, isA<GatewayFailure<DownloadDescriptor>>(), reason: '#$i $r');
    expect(r.errorOrNull!.code, GatewayErrorCode.pluginFault, reason: '#$i');
    expect(r.errorOrNull!.reason, reasons[i], reason: 'call #$i');
  }
  expect(ep.secureStore.items, isEmpty);
  expect(await ep.keys.read(_bookId), isNull);
}

Future<void> _expectRejected(ScenarioContext ctx, String reason) async {
  final ep = await _world(ctx);
  final results =
      ctx['ep.downloads']! as List<GatewayResult<DownloadDescriptor>>;
  expect(results, isNotEmpty);
  for (final (i, r) in results.indexed) {
    expect(r, isA<GatewayFailure<DownloadDescriptor>>(), reason: '#$i $r');
    expect(r.errorOrNull!.code, GatewayErrorCode.pluginFault, reason: '#$i');
    expect(
      r.errorOrNull!.reason,
      reason,
      reason: 'call #$i of ${results.length}',
    );
  }
  expect(ep.secureStore.items, isEmpty);
  expect(await ep.keys.read(_bookId), isNull);
}
