/// Steps of `features/book-summaries/your-own-ai-server.feature` that run
/// without a screen.
library;

import 'dart:async' show FutureOr, unawaited;
import 'dart:convert' show jsonDecode;
import 'dart:io' show HttpResponse, InternetAddress;

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/summaries_io.dart';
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

  static Future<_World> of(ScenarioContext ctx) async =>
      (ctx.state['aiServer.world'] ??= _World(await AiServerRig.start()))
          as _World;

  final answers = <SummaryAnswer>[];

  /// Asks for a summary in Anthropic's protocol, at an address led to loopback.
  Future<void> askAnthropic() async {
    final address = AiServerAddress.parse('http://192.168.1.20:11434/v1');
    final client = AiServerClient(
      address,
      token: AiServerToken.parse(_companyKey, address),
      refusals: ReasoningRefusals(),
      protocol: AiCompanyProtocol.anthropicMessages,
    );
    try {
      answers.add(
        await rig.connections.run(
          () => client
              .model('claude-a', consent: AiServerConsent.givenFor(address))
              .answer(instruction: 'Summarise.', text: 'The text heard.'),
        ),
      );
    } on AiServerException catch (e) {
      failures.add(e);
    }
  }

  /// What the server saw of a question that is streamed or not.
  final streamed = <Object?>[];

  /// Asks a server at home for a summary, with [limits] short enough to wait
  /// for, and returns how long that took.
  Future<Duration> askAtHome({
    AiServerLimits limits = const AiServerLimits(),
  }) async {
    final address = AiServerAddress.parse('http://192.168.1.20:11434/v1');
    final client = AiServerClient(
      address,
      limits: limits,
      refusals: ReasoningRefusals(),
    );
    final spent = Stopwatch()..start();
    try {
      answers.add(
        await rig.connections.run(
          () => client
              .model('gemma', consent: AiServerConsent.givenFor(address))
              .answer(instruction: 'Summarise.', text: 'The text heard.'),
        ),
      );
    } on AiServerException catch (e) {
      failures.add(e);
    }
    return spent.elapsed;
  }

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

/// Anthropic's API: the model it is asked about, and an answer that ended for
/// [reason].
FutureOr<void> Function(HttpResponse) _anthropic(
  _World world, {
  required String reason,
}) =>
    (response) => json(
      world.rig.server.seen.last.method == 'GET'
          ? {'type': 'model', 'id': 'claude-a'}
          : {
              'content': [
                {'type': 'text', 'text': 'He left.'},
              ],
              'stop_reason': reason,
              'usage': {'input_tokens': 42},
            },
    )(response);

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
    ..define('Anthropic is set up with a key and a model', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(AiCompany.anthropic.protocol, AiCompanyProtocol.anthropicMessages);
      world.rig.server.answer = _anthropic(world, reason: 'end_turn');
    })
    ..define('a summary is asked for', (ctx, args) async {
      await (await _World.of(ctx)).askAnthropic();
    })
    ..define('the instruction and the text go to its Messages API with the '
        'key, and the text of the answer is the summary', (ctx, args) async {
      final world = await _World.of(ctx);
      final question = world.rig.server.seen.last;
      expect((question.method, question.path), ('POST', '/v1/messages'));
      expect(question.headers['authorization'], '[Bearer $_companyKey]');
      expect(jsonDecode(question.body), {
        'model': 'claude-a',
        'max_tokens': greaterThan(0),
        'stream': true,
        'system': 'Summarise.',
        'messages': [
          {'role': 'user', 'content': 'The text heard.'},
        ],
      });
      expect(world.answers.single.text, 'He left.');
      expect(world.answers.single.readTokens, 42);
    })
    ..define('Anthropic declines to answer or stops at the limit', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      for (final reason in ['refusal', 'max_tokens']) {
        world.rig.server.answer = _anthropic(world, reason: reason);
        await world.askAnthropic();
      }
    })
    ..define('there is no summary and the user is told which of the two it '
        'was', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.answers, isEmpty);
      expect(world.failures.map((e) => e.failure), [
        AiServerFailure.refused,
        AiServerFailure.answerCutOff,
      ]);
    })
    ..define('a part of the answer has come and then nothing more arrives', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      world.rig.server.answer = (response) {
        startEventStream(response);
        response.write(eventOf(chatPiece('He left and')));
        unawaited(response.flush());
      };
      ctx.state['aiServer.spent'] = await world.askAtHome(
        limits: const AiServerLimits(silence: Duration(milliseconds: 200)),
      );
    })
    ..define('the request ends long before its time limit, there is no summary '
        'and the user is told', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(
        ctx.state['aiServer.spent']! as Duration,
        lessThan(const Duration(seconds: 20)),
      );
      expect(const AiServerLimits().silence, const Duration(minutes: 5));
      expect(world.answers, isEmpty);
      expect(world.failures.single.failure, AiServerFailure.timeout);
    })
    ..define("a server of the user's own sends nothing for a long time before "
        'its first word', (ctx, args) async {
      final world = await _World.of(ctx);
      const short = Duration(milliseconds: 50);
      world.rig.server.answer = (response) async {
        await Future<void>.delayed(short * 12);
        await eventStream([chatPiece('He left.', finish: 'stop')])(response);
      };
      for (final answer in const [
        Duration(minutes: 15),
        Duration(milliseconds: 300),
      ]) {
        await world.askAtHome(
          limits: AiServerLimits(
            answer: answer,
            silence: short,
            companySilence: short,
          ),
        );
      }
    })
    ..define('Golpo waits for it, up to the time limit of the request', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      expect(world.answers.single.text, 'He left.');
      expect(world.failures.single.failure, AiServerFailure.timeout);
    })
    ..define('the server reports an error in the middle of its answer, or the '
        'connection ends there', (ctx, args) async {
      final world = await _World.of(ctx);
      for (final end in [
        [
          {
            'error': {'message': 'out of memory'},
          },
          '[DONE]',
        ],
        <Object?>[],
      ]) {
        world.rig.server.answer = eventStream([
          chatPiece('He left and'),
          ...end,
        ]);
        await world.askAtHome();
      }
    })
    ..define('there is no summary, not even of the part that came, and the '
        'user is told', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.answers, isEmpty);
      expect(world.failures.map((e) => e.failure), [
        AiServerFailure.refused,
        AiServerFailure.cannotConnect,
      ]);
    })
    ..define('the server answers in one piece, or refuses to stream', (
      ctx,
      args,
    ) async {
      final world = await _World.of(ctx);
      final whole = json({
        'choices': [
          {
            'message': {'content': 'He left.'},
            'finish_reason': 'stop',
          },
        ],
      });
      world.rig.server.answer = whole;
      await world.askAtHome();
      world.rig.server.answer = (response) {
        final body = jsonDecode(world.rig.server.seen.last.body) as Map;
        world.streamed.add(body['stream']);
        return (body['stream'] == true ? raw('{}', status: 400) : whole)(
          response,
        );
      };
      await world.askAtHome();
    })
    ..define('the summary is made all the same', (ctx, args) async {
      final world = await _World.of(ctx);
      expect(world.failures, isEmpty);
      expect(world.answers.map((a) => a.text), ['He left.', 'He left.']);
      expect(world.streamed, [true, true, false]);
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
