/// Steps of "Every request of a plugin is logged"
/// (`features/plugin-sandbox/request-log.feature`): plugin code in the real
/// sandbox, through the real gateway and `host.fetch`, against the hermetic
/// HTTPS world, into the real log store ([SecretLeakLab]).
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/downloads_io.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart' show addTearDown, pumpEventQueue;

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

/// `search({ text })`: the jobs of the scenario as JSON.
const _source = r'''
async function search(query) {
  const job = JSON.parse(query.text);
  if (job.say) host.log.info(job.say);
  if (job.sendKey) {
    const key = await host.settings.secret('torboxApiKey');
    await host.fetch(job.url + '?v=' + encodeURIComponent(key), {
      headers: { 'X-Part': key },
    });
    return { items: [] };
  }
  for (let i = 0; i < (job.times || 1); i++) {
    try {
      await host.fetch(job.url + (job.times ? i : ''));
    } catch (e) { /* the log says why */ }
  }
  return { items: [] };
}
function getDetails() { return null; }
function signOut() { return null; }
function getAccount() { return null; }
function acquire() { return null; }
async function signIn() {
  await host.fetch('https://api.example.org/token', {
    method: 'POST',
    body: 'code=one-time-code',
  });
  return null;
}
''';

/// How long the server of these scenarios may take for its answer.
const _patience = Duration(milliseconds: 400);

final class _World {
  _World(this.lab, this.clock);

  final SecretLeakLab lab;

  /// The time of the log and of its switch.
  final FakeClock clock;

  static Future<_World> create(ScenarioContext ctx, List<String> hosts) async {
    final clock = FakeClock();
    final lab = await SecretLeakLab.create(
      source: _source,
      network: hosts,
      capabilities: const {PluginCapability.search, PluginCapability.account},
      timeouts: const SecureHttpTimeouts(responseHead: _patience),
      logClock: clock,
    );
    addTearDown(lab.dispose);
    final world = _World(lab, clock);
    ctx['requestLog'] = world;
    return world;
  }

  Future<void> search(Map<String, Object?> job) async {
    final result = await lab.search(jsonEncode(job));
    _expect(result is GatewaySuccess, 'The search ended with $result');
  }

  /// The request entries, oldest first.
  Future<List<StoredPluginLog>> entries() async => (await lab.logs.query(
    leakPluginId,
    requests: true,
    limit: maxRequestLogEntriesPerPlugin + 1,
  )).reversed.toList();

  Future<StoredPluginLog> only() async {
    final all = await entries();
    _expect(all.length == 1, 'The log has ${all.length} request entries');
    return all.single;
  }

  Future<PluginRequestInfo> info() async => PluginRequestInfo.of(await only())!;
}

_World _world(ScenarioContext ctx) => ctx['requestLog']! as _World;

/// Registers the request log steps.
void registerRequestLogSteps(StepRegistry registry) {
  registry
    ..define(
      'a requesting plugin that may contact {string}',
      (ctx, args) => _World.create(ctx, [args[0]! as String]),
    )
    ..define(
      'a requesting plugin that may contact {string} and {string}',
      (ctx, args) =>
          _World.create(ctx, [args[0]! as String, args[1]! as String]),
    )
    ..define('{string} answers with status {int} and {int} bytes', (ctx, args) {
      _world(ctx).lab.server.on(args[0]! as String, (r) {
        r.response
          ..statusCode = args[1]! as int
          ..write('x' * (args[2]! as int));
        return r.response.close();
      });
    })
    ..define('{string} redirects a request to {string}', (ctx, args) {
      _world(ctx).lab.server.redirect(args[0]! as String, args[1]! as String);
    })
    ..define('{string} accepts the connection and never answers', (ctx, args) {
      final never = Completer<void>();
      addTearDown(never.complete);
      _world(ctx).lab.server.on(args[0]! as String, (_) => never.future);
    })
    ..define(
      'its search fetches {string}',
      (ctx, args) => _world(ctx).search({'url': args[0]}),
    )
    ..define('Golpo loads the cover {string} that its search result names', (
      ctx,
      args,
    ) async {
      final lab = _world(ctx).lab;
      final url = Uri.parse(args[0]! as String);
      await EnrichmentCoverFetcher(
        allowlistOf: (_) async => DomainAllowlist.parse([url.host]),
        storageRoot: FixedStorageRoot(lab.dir.path),
        clientFor: (allowlist) => lab.server.client(allowlist.patterns),
        requests: lab.requests,
      ).download(leakPluginId, url);
    })
    ..define(
      'its search logs {string} and then makes {int} different requests',
      (ctx, args) => _world(ctx).search({
        'say': args[0],
        'times': args[1],
        // Refused before anything is sent, which is the fastest way to make
        // many: a plugin can do that without a server.
        'url': 'https://cdn.example.net/',
      }),
    )
    ..define('its log has one request entry from Golpo: {string} {string}', (
      ctx,
      args,
    ) async {
      final entry = await _world(ctx).only();
      final info = PluginRequestInfo.of(entry)!;
      _expect(entry.fromHost, 'The entry is not from Golpo');
      _expect(
        info.method == args[0] && info.url == args[1],
        'The entry is about ${info.method} ${info.url}',
      );
      _expect(
        entry.message.contains('${args[0]} ${args[1]}'),
        'The entry reads "${entry.message}"',
      );
    })
    ..define(
      'the request entry has status {int}, {int} bytes, a duration and the '
      'entry point {string}',
      (ctx, args) async {
        final entry = await _world(ctx).only();
        final info = PluginRequestInfo.of(entry)!;
        _expect(
          info.status == args[0] &&
              info.received == args[1] &&
              entry.fields!['ms'] is int &&
              entry.entryPoint == args[2] &&
              entry.callId != null,
          'The entry reads "${entry.message}" (${entry.fieldsJson}, call '
          '${entry.callId} of ${entry.entryPoint})',
        );
      },
    )
    ..define('request entry {int} of {int} is {string} with status {int}', (
      ctx,
      args,
    ) async {
      final all = await _world(ctx).entries();
      _expect(all.length == args[1], 'The log has ${all.length} entries');
      final info = PluginRequestInfo.of(all[(args[0]! as int) - 1])!;
      _expect(
        info.url == args[2] && info.status == args[3],
        'It is ${info.url} with status ${info.status}',
      );
    })
    ..define('the request entry has the purpose {string}', (ctx, args) async {
      final info = await _world(ctx).info();
      _expect(info.purpose.id == args[0], 'Its purpose is ${info.purpose.id}');
    })
    ..define('the request entry says that nothing was sent', (ctx, args) async {
      final world = _world(ctx);
      _expect(
        (await world.info()).stage!.nothingSent &&
            (await world.only()).message.contains('nothing was sent'),
        'The entry reads "${(await world.only()).message}"',
      );
      _expect(
        world.lab.server.requests.isEmpty &&
            world.lab.server.resolver.lookups.isEmpty,
        'Something was sent',
      );
    })
    ..define('the request entry says {string}', (ctx, args) async {
      final entry = await _world(ctx).only();
      _expect(
        entry.message.contains(args[0]! as String),
        'The entry reads "${entry.message}"',
      );
    })
    ..define(
      'the request entry says that the time ran out while waiting for the '
      'answer, with the seconds waited',
      (ctx, args) async {
        final entry = await _world(ctx).only();
        final info = PluginRequestInfo.of(entry)!;
        _expect(
          info.stage == RequestStage.waiting &&
              info.cause == 'timeout' &&
              RegExp(
                r'time ran out while waiting for the answer, after 0\.[4-9] s',
              ).hasMatch(entry.message),
          'The entry reads "${entry.message}"',
        );
      },
    )
    ..define('{string} is still in its log', (ctx, args) async {
      final messages = await _world(ctx).lab.logs
          .query(leakPluginId, requests: false);
      _expect(
        messages.any((m) => m.message == args[0] && !m.fromHost),
        'The log has only ${messages.map((m) => m.message).toList()}',
      );
    })
    ..define('its log holds {int} request entries', (ctx, args) async {
      final all = await _world(ctx).entries();
      _expect(all.length == args[0], 'It holds ${all.length}');
      // On a busy machine the last row may be the notice about dropped ones.
      final newest = all.lastWhere((e) => PluginRequestInfo.of(e) != null);
      _expect(
        newest.message.contains('/1999,'),
        'The newest is "${newest.message}"',
      );
    });
  _registerDetailSteps(registry);
  _registerFileSteps(registry);
}

/// None of [texts], in any encoding, is in the log or its export.
Future<void> _expectNowhere(ScenarioContext ctx, List<String> texts) async {
  final lab = _world(ctx).lab;
  final export = await lab.logs.export(leakPluginId);
  final rows = await lab.db.customSelect('SELECT * FROM plugin_logs').get();
  _expect(export.isNotEmpty && rows.isNotEmpty, 'The log is empty');
  final all = [
    for (final e in export) '${e.message} ${e.fieldsJson}',
    for (final r in rows) jsonEncode(r.data),
  ].join('\n');
  final found = [
    ...SecretScan(texts).findInText(all),
    for (final t in texts)
      if (all.contains(t)) t,
  ];
  _expect(found.isEmpty, 'The log holds $found');
}

/// The page of these scenarios.
const _page = 'https://api.example.org/page';

void _registerDetailSteps(StepRegistry registry) {
  registry
    ..define(
      'the user typed a key in its settings',
      (ctx, args) => _world(ctx).lab.setKeys(),
    )
    ..define(
      'its detailed request log is on',
      (ctx, args) => _world(ctx).lab.logs.detail.turnOn(leakPluginId),
    )
    ..define('its search sends that key as a header and as a query value', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      world.lab.server.on('https://$leakHost/k', (r) {
        ctx['requestLog.query'] = r.uri.queryParameters['v'];
        return r.response.close();
      });
      await world.search({'sendKey': true, 'url': 'https://$leakHost/k'});
    })
    ..define('the request entry shows {string} in both places', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      final info = await world.info();
      final header = info.requestHeaders!.entries
          .singleWhere((h) => h.key.toLowerCase() == 'x-part')
          .value
          .single;
      _expect(
        header == args[0] && info.url == 'https://$leakHost/k?v=${args[0]}',
        'It shows ${info.url} and the header "$header"',
      );
      final sent = world.lab.server.requests.single;
      _expect(
        sent.header('x-part') == leakKeyA &&
            ctx['requestLog.query'] == leakKeyA,
        'The plugin did not send the key',
      );
    })
    ..define(
      'the key is nowhere in its log or the export of it',
      (ctx, args) => _expectNowhere(ctx, const [leakKeyA, leakKeyB]),
    )
    ..define('{string} answers with a page that begins {string}', (ctx, args) {
      _world(ctx).lab.server.on(args[0]! as String, (r) {
        r.response
          ..headers.set('content-type', 'text/plain; charset=utf-8')
          ..write('${args[1]}${' and so on' * 1000}');
        return r.response.close();
      });
    })
    ..define(
      'its search fetches the page with the detailed request log off and '
      'then on',
      (ctx, args) async {
        final world = _world(ctx);
        await world.search({'url': _page});
        await world.lab.logs.detail.turnOn(leakPluginId);
        await world.search({'url': _page});
      },
    )
    ..define(
      'only the second request entry holds headers and the text {string}',
      (ctx, args) async {
        final all = await _world(ctx).entries();
        _expect(all.length == 2, 'The log has ${all.length} request entries');
        final first = PluginRequestInfo.of(all.first)!;
        final second = PluginRequestInfo.of(all.last)!;
        _expect(
          !first.isDetailed &&
              first.responseBody == null &&
              !all.first.fieldsJson!.contains('${args[0]}'),
          'The first entry holds ${all.first.fieldsJson}',
        );
        _expect(
          second.requestHeaders!.isNotEmpty &&
              second.responseHeaders!.isNotEmpty &&
              second.responseBody!.startsWith('${args[0]}') &&
              second.responseBody!.length == maxRequestLogBodyChars,
          'The second entry holds ${all.last.fieldsJson}',
        );
      },
    )
    ..define('it exchanges a sign-in code at {string}', (ctx, args) async {
      final lab = _world(ctx).lab;
      lab.server.on(args[0]! as String, (r) {
        r.response
          ..headers.set('content-type', 'application/json')
          ..write('{"account": "one-time-answer"}');
        return r.response.close();
      });
      await lab.scheduler.call(leakPluginId, 'signIn');
      _expect(
        utf8.decode(lab.server.requests.single.body) == 'code=one-time-code',
        'The code was not sent',
      );
    })
    ..define('the request entry has no request body and no response body', (
      ctx,
      args,
    ) async {
      final entry = await _world(ctx).only();
      final info = PluginRequestInfo.of(entry)!;
      _expect(
        info.isDetailed &&
            info.requestBody == null &&
            info.responseBody == null &&
            info.requestBodyNote == RequestBodyNote.signIn &&
            info.responseBodyNote == RequestBodyNote.signIn &&
            !entry.fieldsJson!.contains('one-time'),
        'The entry holds ${entry.fieldsJson}',
      );
    })
    ..define('{int} hours have passed and its search fetches the page', (
      ctx,
      args,
    ) async {
      final world = _world(ctx);
      ctx['requestLog.shown'] = <bool>[];
      final watch = world.lab.logs.detail
          .watch(leakPluginId)
          .listen(
            (until) =>
                (ctx['requestLog.shown']! as List<bool>).add(until != null),
          );
      addTearDown(watch.cancel);
      await pumpEventQueue();
      world.clock.advance(Duration(hours: args[0]! as int));
      await world.search({'url': _page});
    })
    ..define('the request entry holds neither headers nor bodies', (
      ctx,
      args,
    ) async {
      final entry = await _world(ctx).only();
      _expect(
        !PluginRequestInfo.of(entry)!.isDetailed &&
            !entry.fieldsJson!.contains('Once upon') &&
            !entry.fieldsJson!.contains('Body'),
        'The entry holds ${entry.fieldsJson}',
      );
    })
    ..define('the switch of the detailed request log shows off', (ctx, args) {
      final shown = ctx['requestLog.shown']! as List<bool>;
      _expect(shown.first && !shown.last, 'The switch showed $shown');
      _expect(
        !_world(ctx).lab.logs.detail.isOn(leakPluginId),
        'The switch is still on',
      );
    });
}

/// What stands for a secret in a file's link that the host does not know.
const _sentinel = 'SENTINEL-7f3a';

void _registerFileSteps(StepRegistry registry) {
  registry
    ..define(
      'a book of it is downloaded from {string} with the query {string} and a '
      'sentinel',
      (ctx, args) async {
        final lab = _world(ctx).lab;
        final url = Uri.parse(args[0]! as String);
        lab.server.ok('$url', 'x' * 1000);
        trustTestCaInThisProcess();
        // The app's Dart engine with its own connection rules, wrapped as the
        // downloads composition wraps every engine.
        final dart = HttpRangeEngine(
          policy: SecureTransferPolicy(
            resolver: lab.server.resolver,
            connector: lab.server.connector,
          ),
        );
        final engine = LoggedTransferEngine(dart, lab.requests);
        final end = engine.events.firstWhere((e) => e is! TransferProgress);
        await engine.start(
          TransferRequest(
            entryId: 'e1',
            ordinal: 0,
            url: Uri.parse('$url?${args[1]}$_sentinel'),
            partFile: '${lab.dir.path}/one.part',
            expectedBytes: 1000,
            allowlist: DomainAllowlist.parse([url.host]),
            pluginId: leakPluginId,
          ),
        );
        final event = await end;
        await dart.close();
        await engine.close();
        _expect(event is TransferCompleted, 'The download ended with $event');
      },
    )
    ..define(
      'the request entry names the host {string} and the parameter {string}',
      (ctx, args) async {
        final info = await _world(ctx).info();
        _expect(
          info.purpose == RequestPurpose.download &&
              info.url == 'https://${args[0]}/….mp3' &&
              info.params == args[1],
          'It names ${info.url} and ${info.params}',
        );
      },
    )
    ..define(
      'the sentinel is nowhere in its log or the export of it',
      (ctx, args) => _expectNowhere(ctx, const [_sentinel, '/dl/']),
    );
}
