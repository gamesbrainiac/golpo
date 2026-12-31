/// Steps of `features/book-summaries/your-own-ai-server.feature` that run
/// without a screen.
library;

import 'dart:io' show InternetAddress;

import 'package:golpo_core/golpo_core.dart';
import 'package:test/test.dart';

import '../support/ai_server_rig.dart';
import '../support/secure_transfer_fakes.dart' show firstPublic;
import 'registry.dart';

const _token = 'sk-only-for-the-first-host';
const _companyKey = 'sk-company-key-4711';

/// A server at home and the stored settings, with the network led to loopback.
final class _World {
  _World(this.rig);

  final AiServerRig rig;
  final store = FakeAiServerStore();
  late final settings = AiServerSettings(store);
  final failures = <AiServerException>[];
  AiServerToken? companyToken;

  static Future<_World> of(ScenarioContext ctx) async =>
      (ctx.state['aiServer.world'] ??= _World(await AiServerRig.start()))
          as _World;

  /// Enters [address] and tests the connection, as the settings screen does.
  Future<void> enter(String address) async {
    try {
      await settings.setAddress(address);
      await rig.models(address, token: await settings.token());
    } on AiServerException catch (e) {
      failures.add(e);
    }
  }
}

/// Registers the steps of the user's own AI server.
void registerAiServerSteps(StepRegistry registry) {
  registry
    ..define('the user enters an http address that leads outside the home '
        'network', (ctx, args) async {
      final world = await _World.of(ctx);
      world.rig.resolver.answer('ai.example', [
        [firstPublic],
      ]);
      await world.enter('http://93.184.215.14/v1');
      await world.enter('http://ai.example/v1');
    })
    ..define('nothing is sent and the user is told that this address needs '
        'HTTPS', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.rig.connections.made, isEmpty);
      expect(world.rig.server.seen, isEmpty);
      expect(world.failures, hasLength(2));
      for (final e in world.failures) {
        expect(e.failure, AiServerFailure.needsHttps);
        expect(e.failure.message, contains('needs HTTPS'));
      }
    })
    ..define('an AI server with a token', (ctx, args) async {
      final world = await _World.of(ctx);
      for (final host in ['nas.local', 'other.local']) {
        world.rig.resolver.answer(host, [
          [InternetAddress('192.168.1.20')],
        ]);
      }
      await world.settings.setAddress('http://nas.local:11434/v1');
      await world.settings.setToken(_token);
      await world.enter('http://nas.local:11434/v1');
      expect(
        world.rig.server.seen.single.headers['authorization'],
        '[Bearer $_token]',
      );
    })
    ..define('the user changes the host of the server', (ctx, args) async {
      final world = await _World.of(ctx);
      await world.enter('http://other.local:11434/v1');
    })
    ..define('an AI company with a key', (ctx, args) async {
      final world = await _World.of(ctx);
      final company = AiCompany.openAi;
      await world.settings.setAddress(company.baseAddress);
      await world.settings.setToken(_companyKey);
      await world.settings.giveConsent(company.address);
      final token = world.companyToken = await world.settings.token();
      expect(token, isNotNull);
      expect(token!.headerFor(company.address), 'Bearer $_companyKey');
      expect(await world.settings.consent(), isNotNull);
    })
    ..define('the user switches to another provider', (ctx, args) async {
      final world = await _World.of(ctx);
      await world.settings.setAddress(AiCompany.groq.baseAddress);
    })
    ..define('the key and the consent are removed and the new provider '
        'receives none', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.store.token, isNull);
      expect(world.store.consent, isNull);
      expect(await world.settings.token(), isNull);
      expect(await world.settings.consent(), isNull);
      expect(await world.settings.address(), AiCompany.groq.address);
      // Even the token that was held before is never sent to the new address.
      final before = world.companyToken!;
      expect(before.headerFor(AiCompany.groq.address), isNull);
      expect(before.headerFor(AiCompany.gemini.address), isNull);
      expect(before.headerFor(AiCompany.openAi.address), isNotNull);
    })
    ..define('the company answers that there were too many requests or no '
        'credit is left', (ctx, args) async {
      final world = await _World.of(ctx);
      // As companies do, it repeats the key in its answer.
      world.rig.server.answer = raw(
        '{"error":{"message":"quota for $_companyKey used up"}}',
        status: 429,
      );
      await world.settings.setAddress('http://192.168.1.20:11434/v1');
      await world.settings.setToken(_companyKey);
      await world.enter('http://192.168.1.20:11434/v1');
    })
    ..define('the user is told so in plain words and the message contains '
        'neither the key nor the answer', (ctx, args) async {
      final world = await _World.of(ctx);
      final failure = world.failures.single;
      expect(failure.failure, AiServerFailure.limited);
      expect(failure.statusCode, 429);
      for (final text in [failure.failure.message, '$failure']) {
        expect(text, contains(RegExp('too many requests|429')));
        expect(text, isNot(contains(_companyKey)));
        expect(text, isNot(contains('quota')));
      }
    })
    ..define('the token is removed and the new host receives none', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      expect(world.failures, isEmpty);
      expect(world.store.token, isNull);
      expect(world.rig.server.seen, hasLength(2));
      final seen = world.rig.server.seen.last;
      expect(seen.headers['host'], '[other.local:11434]');
      expect('$seen', isNot(contains(_token)));
    });
}
