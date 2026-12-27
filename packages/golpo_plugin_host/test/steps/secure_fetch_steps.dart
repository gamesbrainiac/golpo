/// Steps of the fetch redirect and address safety scenarios implemented by
/// the secure HTTP client (task PLG-303; plugin-host-api spec, "Fetch
/// redirect and address safety"), run against the hermetic HTTPS harness
/// (`test/support/https_harness.dart`): a fake resolver and a loopback TLS
/// server, so no scenario touches the real network.
///
/// "The plugin" is the plugin's `host.fetch` service ([PluginFetchService],
/// task PLG-304) over the real [SecureHttpClient] built for the plugin's
/// allowlist; only the network is the harness's. Scenarios that are cases
/// of the fetch-safety vectors (`tools/plugin-fixtures/vectors/
/// fetch-safety.json`, task PLG-313) take their inputs from, or check them
/// against, those vectors.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_bdd/performance_budget.dart';
import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

import '../support/fetch_safety_vectors.dart';
import '../support/https_harness.dart';

/// The scenario's HTTPS world, started on first use.
Future<HttpsHarness> _world(ScenarioContext ctx) async {
  final existing = ctx['https'];
  if (existing is HttpsHarness) return existing;
  final h = await HttpsHarness.start();
  addTearDown(h.close);
  ctx['https'] = h;
  return h;
}

final class _Counter {
  var bytes = 0;
}

/// The plugin's `host.fetch`, on the harness client.
///
/// Configuration: `resultLimitBytes: null`, so the response is bounded by
/// the spec's 10 MB fetch cap alone. In the app a result also crosses the
/// 2 MiB bridge cap (`maxPluginValueBytes`), which refuses an oversized
/// body earlier with the same `network` reason `response-too-large`; the
/// "Oversized response is cut off" scenario is about the 10 MB fetch cap,
/// so it lifts the bridge cap here, and the bridge cap has its own tests in
/// `test/security/network_policy_test.dart`. Nothing else is changed.
PluginFetchService _service(ScenarioContext ctx) {
  final existing = ctx['fetch.service'];
  if (existing is PluginFetchService) return existing;
  final h = ctx['https']! as HttpsHarness;
  final service = PluginFetchService(
    pluginId: 'org.example.scenario',
    client: h.client(_allowed(ctx)),
    appVersion: '1.0.0',
    connectivity: _FixedConnectivity(online: ctx['fetch.online'] != false),
    resultLimitBytes: null,
  );
  ctx['fetch.service'] = service;
  return service;
}

final class _FixedConnectivity implements ConnectivityProbe {
  const _FixedConnectivity({required this.online});
  final bool online;

  @override
  Future<bool> isOnline() async => online;
}

List<String> _allowed(ScenarioContext ctx) =>
    (ctx['fetch.allow'] as List<String>?) ?? const [];

/// The language-neutral fetch-safety vectors.
FetchSafetyVectors _vectors() => _loadedVectors ??= FetchSafetyVectors.load();
FetchSafetyVectors? _loadedVectors;

/// One `host.fetch` of [url] with [options]; the outcome is kept as
/// `fetch.response` or `fetch.error` and added to `fetch.outcomes`.
Future<void> _fetch(
  ScenarioContext ctx,
  String url, [
  Map<String, Object?>? options,
]) async {
  final h = await _world(ctx);
  final uri = Uri.parse(url);
  // A server that answers an allowed URL nobody scripted with 200.
  if (!uri.host.contains(':') &&
      !h.routes.containsKey('${uri.host}${uri.path}')) {
    h.ok('https://${uri.host}${uri.path}', '{"ok":true}');
  }
  ctx.state.remove('fetch.response');
  ctx.state.remove('fetch.error');
  final watch = Stopwatch()..start();
  try {
    ctx['fetch.response'] = await _service(ctx)
        .fetch([url, ?options], HostCallCancellation());
  } on HostCallError catch (e) {
    ctx['fetch.error'] = e;
  }
  ctx['fetch.elapsed'] = watch.elapsed;
  _outcomes(ctx).add(ctx['fetch.error'] ?? ctx['fetch.response']);
}

/// Every outcome of the scenario's fetches: a response map or a
/// [HostCallError].
List<Object?> _outcomes(ScenarioContext ctx) =>
    (ctx['fetch.outcomes'] ??= <Object?>[]) as List<Object?>;

/// [text] with the scenario placeholders `<app version>` and `<plugin id>`
/// replaced by the plugin's values.
String _substitute(ScenarioContext ctx, String text) {
  final service = _service(ctx);
  return text
      .replaceAll('<app version>', service.appVersion)
      .replaceAll('<plugin id>', service.pluginId);
}

bool _hasControl(String text) =>
    text.codeUnits.any((c) => c < 0x20 || c == 0x7F);

/// Registers the secure fetch steps.
void registerSecureFetchSteps(StepRegistry registry) {
  registry
    ..given('a plugin allowed to fetch from {string}', (ctx, args) async {
      await _world(ctx);
      ctx['fetch.allow'] = [args[0]! as String];
    })
    ..given('the server at {string} redirects to {string}', (ctx, args) async {
      (await _world(ctx)).redirect(args[0]! as String, args[1]! as String);
    })
    ..given('a plugin allowed to fetch from {string} and {string}', (
      ctx,
      args,
    ) async {
      await _world(ctx);
      ctx['fetch.allow'] = [args[0]! as String, args[1]! as String];
    })
    ..given('the host name {string} resolves to {string}', (ctx, args) async {
      (await _world(ctx)).resolver
          .answer(args[0]! as String, [InternetAddress(args[1]! as String)]);
    })
    ..given('the host name {string} resolves only to {string} or {string}', (
      ctx,
      args,
    ) async {
      await _world(ctx);
      final answers = [args[1]! as String, args[2]! as String];
      // Each answer is a case of the address vectors, refused there too.
      for (final a in answers) {
        final cases = [
          for (final v in _vectors().addresses)
            if (v.input.length == 1 && v.input.single == a) v,
        ];
        expect(cases, isNotEmpty, reason: '$a is not an address vector');
        for (final v in cases) {
          expect(v.expected, 'network/address-not-allowed', reason: v.name);
        }
      }
      // "Or": the scenario runs once with each answer.
      ctx['fetch.alternatives'] = (host: args[0]! as String, answers: answers);
    })
    ..when('the plugin fetches {string}', (ctx, args) async {
      final url = args[0]! as String;
      final alternatives =
          ctx['fetch.alternatives'] as ({String host, List<String> answers})?;
      if (alternatives == null) return _fetch(ctx, url);
      final h = await _world(ctx);
      for (final a in alternatives.answers) {
        h.resolver.answer(alternatives.host, [InternetAddress(a)]);
        await _fetch(ctx, url);
      }
    })
    ..when('the plugin fetches each of these addresses:', (ctx, args) async {
      for (final row in (ctx.table ?? const <List<String>>[]).skip(1)) {
        await _fetch(ctx, row.single);
      }
    })
    ..when("the app downloads the plugin's sample {string}", (ctx, args) async {
      final h = await _world(ctx);
      ctx['fetch.sample'] = await SampleFetcher(
        allowlistOf: (_) async =>
            DomainAllowlist.parse(_allowed(ctx), allowAnyHost: true),
        clientFor: (_) => h.client(_allowed(ctx)),
      ).download('org.example.scenario', Uri.parse(args[0]! as String));
      ctx['fetch.sample.done'] = true;
    })
    ..then('the sample is unavailable', (ctx, args) {
      expect(ctx['fetch.sample.done'], isTrue);
      expect(ctx['fetch.sample'], isNull);
    })
    ..when(
      'the plugin fetches {string} with the header {string} set to {string}',
      (ctx, args) async {
        await _fetch(ctx, args[0]! as String, {
          'headers': {args[1]! as String: args[2]! as String},
        });
      },
    )
    ..when('the plugin fetches {string} with the headers:', (ctx, args) async {
      await _fetch(ctx, args[0]! as String, {
        'headers': {
          for (final row in (ctx.table ?? const <List<String>>[]).skip(1))
            row[0]: row[1],
        },
      });
    })
    ..given(
      'the server at {string} answers {int} with a redirect to {string}',
      (ctx, args) async {
        (await _world(ctx)).redirect(
          args[0]! as String,
          args[2]! as String,
          status: args[1]! as int,
        );
      },
    )
    ..when('the plugin posts {string} to {string}', (ctx, args) async {
      await _fetch(ctx, args[1]! as String, {
        'method': 'POST',
        'body': args[0],
      });
      // The body reached the first host, so its absence elsewhere is the rule.
      final h = await _world(ctx);
      expect(String.fromCharCodes(h.requests.first.body), args[0]);
    })
    ..then('the plugin gets the answer with status {int}', (ctx, args) {
      expect(ctx['fetch.error'], isNull, reason: 'the fetch failed');
      final r = ctx['fetch.response']! as Map<String, Object?>;
      expect(r['status'], args[0]);
    })
    ..then(
      'the redirected request carries the header {string} set to {string}',
      (ctx, args) async {
        final h = await _world(ctx);
        final others = [
          for (final r in h.requests)
            if (r.host != h.requests.first.host) r,
        ];
        expect(others, isNotEmpty, reason: 'no request to another host');
        for (final r in others) {
          expect(r.header((args[0]! as String).toLowerCase()), args[1]);
        }
      },
    )
    ..when(
      'the plugin fetches {string} with no User-Agent or one with control characters',
      (ctx, args) async {
        // The User-Agent vectors with the default outcome that set none or
        // one with a control character.
        final cases = [
          for (final v in _vectors().userAgents)
            if (v.expected == 'default' &&
                (v.input == null || _hasControl(v.input!)))
              v,
        ];
        expect(cases.where((v) => v.input == null), isNotEmpty);
        expect(cases.where((v) => v.input != null), isNotEmpty);
        for (final v in cases) {
          final input = v.input;
          await _fetch(ctx, args[0]! as String, {
            'headers': {'User-Agent': ?input},
          });
          expect(ctx['fetch.error'], isNull, reason: v.name);
        }
        ctx['fetch.count'] = cases.length;
      },
    )
    ..given('the device has no connectivity', (ctx, args) async {
      await _world(ctx);
      ctx['fetch.online'] = false;
    })
    ..given('an allowed server streams a {int} MB body', (ctx, args) async {
      final h = await _world(ctx);
      final total = (args[0]! as int) * 1024 * 1024;
      final sent = ctx['fetch.sent'] = _Counter();
      h.on('https://example.org/big', (r) async {
        final chunk = Uint8List(256 * 1024);
        for (var left = total; left > 0; left -= chunk.length) {
          r.response.add(chunk);
          sent.bytes += chunk.length;
          await r.response.flush();
        }
        await r.response.close();
      });
    })
    ..then('the promise resolves with the response status, headers and body', (
      ctx,
      args,
    ) {
      expect(ctx['fetch.error'], isNull, reason: 'the fetch failed');
      final r = ctx['fetch.response'];
      expect(r, isA<Map<String, Object?>>());
      r as Map<String, Object?>;
      expect(r['status'], 200);
      expect(r['headers'], isA<Map<String, Object?>>());
      expect(r['body'], '{"ok":true}');
    })
    ..then('the promise rejects promptly with network reason {string}', (
      ctx,
      args,
    ) {
      final error = ctx['fetch.error'];
      expect(error, isA<HostCallError>(), reason: 'the fetch did not fail');
      error as HostCallError;
      expect(error.code, 'network');
      expect(error.reason, args[0]);
      expect(
        ctx['fetch.elapsed']! as Duration,
        lessThan(budget(const Duration(seconds: 1))),
      );
    })
    ..then('no DNS lookup or connection is made', (ctx, args) async {
      final h = await _world(ctx);
      expect(h.resolver.lookups, isEmpty);
      expect(h.connector.connected, isEmpty);
    })
    ..then('the host stops reading at {int} MB', (ctx, args) {
      final mb = args[0]! as int;
      final sent = (ctx['fetch.sent']! as _Counter).bytes;
      // The server is held back by flow control, so it can be a few socket
      // buffers ahead of what the host read, never near the whole body.
      expect(sent, greaterThanOrEqualTo(mb * 1024 * 1024));
      expect(sent, lessThan((mb + 16) * 1024 * 1024));
    })
    ..then('the promise rejects with network reason {string}', (ctx, args) {
      final outcomes = _outcomes(ctx);
      expect(outcomes, isNotEmpty, reason: 'nothing was fetched');
      for (final error in outcomes) {
        expect(error, isA<HostCallError>(), reason: 'the fetch did not fail');
        error as HostCallError;
        expect(error.code, 'network');
        expect(error.reason, args[0]);
      }
    })
    ..then('no connection is made', (ctx, args) async {
      final h = await _world(ctx);
      expect(h.connector.connected, isEmpty);
      expect(h.relay.accepted, 0);
      expect(h.requests, isEmpty);
    })
    ..then('the server receives the User-Agent {string}', (ctx, args) async {
      final h = await _world(ctx);
      final expected = _substitute(ctx, args[0]! as String);
      if (expected == args[0]) {
        // A value the plugin set: a User-Agent vector that is sent as is.
        expect(
          _vectors().userAgents.where(
            (v) => v.input == expected && v.expected == 'sent',
          ),
          isNotEmpty,
          reason: 'not a User-Agent vector',
        );
      }
      expect(h.requests, hasLength((ctx['fetch.count'] as int?) ?? 1));
      for (final r in h.requests) {
        expect(r.headers['user-agent'], [expected]);
      }
    })
    ..then('the redirected request carries no {string} header', (
      ctx,
      args,
    ) async {
      final h = await _world(ctx);
      final name = (args[0]! as String).toLowerCase();
      expect(ctx['fetch.error'], isNull, reason: 'the fetch failed');
      expect(h.requests, hasLength(greaterThanOrEqualTo(2)));
      final first = h.requests.first;
      // The header was sent to the first host, so its absence later is
      // the redirect rule and not a missing header.
      expect(first.header(name), isNotNull);
      final others = [
        for (final r in h.requests.skip(1))
          if (r.host != first.host) r,
      ];
      expect(others, isNotEmpty, reason: 'no request to another host');
      for (final r in others) {
        expect(r.header(name), isNull, reason: r.host);
      }
    })
    ..then('{string} receives no request', (ctx, args) async {
      final h = await _world(ctx);
      expect(h.requestsTo(args[0]! as String), isEmpty);
      expect(h.connector.connected, hasLength(1));
    })
    ..then('{string} is not contacted', (ctx, args) async {
      final h = await _world(ctx);
      final host = args[0]! as String;
      expect(h.resolver.lookups, isNot(contains(host)));
      expect(h.requestsTo(host), isEmpty);
    });
}
