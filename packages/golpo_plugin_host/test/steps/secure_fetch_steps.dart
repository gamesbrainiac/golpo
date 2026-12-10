/// Steps of the fetch redirect and address safety scenarios implemented by
/// the secure HTTP client (task PLG-303; plugin-host-api spec, "Fetch
/// redirect and address safety"), run against the hermetic HTTPS harness
/// (`test/support/https_harness.dart`): a fake resolver and a loopback TLS
/// server, so no scenario touches the real network.
///
/// "The plugin" is the client built for the plugin's allowlist: `host.fetch`
/// (task PLG-304) sits on this client and maps its errors one to one, and
/// may later route these generic steps through a loaded plugin.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_bdd/golpo_bdd.dart';
import 'package:golpo_plugin_host/golpo_plugin_host.dart';
import 'package:test/test.dart';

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

/// The plugin's `host.fetch`, on the harness client: the spec's 10 MB cap
/// alone (the bridge's smaller limit has its own tests).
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
    ..given('the host name {string} resolves to {string}', (ctx, args) async {
      (await _world(ctx)).resolver
          .answer(args[0]! as String, [InternetAddress(args[1]! as String)]);
    })
    ..when('the plugin fetches {string}', (ctx, args) async {
      final h = await _world(ctx);
      final url = Uri.parse(args[0]! as String);
      // A server that answers an allowed URL nobody scripted with 200.
      if (!h.routes.containsKey('${url.host}${url.path}')) {
        h.ok('https://${url.host}${url.path}', '{"ok":true}');
      }
      final watch = Stopwatch()..start();
      try {
        ctx['fetch.response'] = await _service(ctx)
            .fetch([args[0]! as String], HostCallCancellation());
      } on HostCallError catch (e) {
        ctx['fetch.error'] = e;
      }
      ctx['fetch.elapsed'] = watch.elapsed;
    })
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
        lessThan(const Duration(seconds: 1)),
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
      final error = ctx['fetch.error'];
      expect(error, isA<HostCallError>(), reason: 'the fetch did not fail');
      error as HostCallError;
      expect(error.code, 'network');
      expect(error.reason, args[0]);
    })
    ..then('{string} is not contacted', (ctx, args) async {
      final h = await _world(ctx);
      final host = args[0]! as String;
      expect(h.resolver.lookups, isNot(contains(host)));
      expect(h.requestsTo(host), isEmpty);
    });
}
