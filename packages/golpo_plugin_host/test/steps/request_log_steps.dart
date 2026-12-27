/// Steps of "Every request of a plugin is logged"
/// (`features/plugin-sandbox/request-log.feature`): plugin code in the real
/// sandbox, through the real gateway and `host.fetch`, against the hermetic
/// HTTPS world, into the real log store ([SecretLeakLab]).
library;

import 'dart:async';
import 'dart:convert';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:golpo_plugin_host/testing.dart';
import 'package:test/test.dart' show addTearDown;

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

/// `search({ text })`: the jobs of the scenario as JSON.
const _source = r'''
async function search(query) {
  const job = JSON.parse(query.text);
  if (job.say) host.log.info(job.say);
  for (let i = 0; i < (job.times || 1); i++) {
    try {
      await host.fetch(job.url + (job.times ? i : ''));
    } catch (e) { /* the log says why */ }
  }
  return { items: [] };
}
function getDetails() { return null; }
''';

/// How long the server of these scenarios may take for its answer.
const _patience = Duration(milliseconds: 400);

final class _World {
  _World(this.lab);

  final SecretLeakLab lab;

  static Future<_World> create(ScenarioContext ctx, List<String> hosts) async {
    final lab = await SecretLeakLab.create(
      source: _source,
      network: hosts,
      timeouts: const SecureHttpTimeouts(responseHead: _patience),
    );
    addTearDown(lab.dispose);
    final world = _World(lab);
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
  for (final step in _later) {
    registry.define(step, (ctx, args) => throw UnimplementedError(step));
  }
}

/// Steps of the scenarios of NRL-102 and NRL-103.
const _later = [
  'the user typed a key in its settings',
  'its detailed request log is on',
  'its search sends that key as a header and as a query value',
  'the request entry shows {string} in both places',
  'the key is nowhere in its log or the export of it',
  'a book of it is downloaded from {string} with the query {string} and a '
      'sentinel',
  'the request entry names the host {string} and the parameter {string}',
  'the sentinel is nowhere in its log or the export of it',
  '{string} answers with a page that begins {string}',
  'its search fetches the page with the detailed request log off and then on',
  'only the second request entry holds headers and the text {string}',
  'it exchanges a sign-in code at {string}',
  'the request entry has no request body and no response body',
  '{int} hours have passed and its search fetches the page',
  'the request entry holds neither headers nor bodies',
  'the switch of the detailed request log shows off',
];
