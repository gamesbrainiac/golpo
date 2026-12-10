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
      try {
        final response = await h
            .client(_allowed(ctx))
            .send(SecureHttpRequest(args[0]! as String));
        await response.readBytes();
        ctx['fetch.response'] = response;
      } on SecureHttpException catch (e) {
        ctx['fetch.error'] = e.toHostCallError();
      }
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
