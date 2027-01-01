/// Anthropic through its Messages API (add-book-summaries task 5.2), against a
/// loopback server. That the address of the company picks this protocol is
/// shown over TLS in `golpo_plugin_host`'s
/// `test/services/ai_server_tls_test.dart`.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/summaries_io.dart';
import 'package:test/test.dart';

import '../support/ai_server_rig.dart';

const _home = 'http://192.168.1.20:8080/v1';
const _key = 'sk-ant-very-secret';
const _bookText = 'It was a dark and stormy night';

void main() {
  late AiServerRig rig;
  late ReasoningRefusals memory;
  final address = AiServerAddress.parse(_home);

  /// What the server answers to the question; the model is looked up first.
  late FutureOr<void> Function(HttpResponse) onMessage;
  late Object? model;

  setUp(() async {
    rig = await AiServerRig.start();
    memory = ReasoningRefusals();
    model = _model();
    onMessage = json(_message());
    rig.server.answer = (response) => rig.server.seen.last.method == 'POST'
        ? onMessage(response)
        : json(model)(response);
  });

  AiServerClient client({AiServerLimits limits = const AiServerLimits()}) =>
      AiServerClient(
        address,
        token: AiServerToken.parse(_key, address),
        limits: limits,
        refusals: memory,
        protocol: AiCompanyProtocol.anthropicMessages,
      );

  Future<SummaryAnswer> ask({
    String name = 'claude-a',
    AiServerLimits limits = const AiServerLimits(),
    CancelToken? cancel,
  }) => rig.connections.run(
    () =>
        client(limits: limits)
            .model(name, consent: AiServerConsent.givenFor(address))
            .answer(instruction: 'Summarise.', text: _bookText, cancel: cancel),
  );

  Future<List<String>> list({AiServerLimits limits = const AiServerLimits()}) =>
      rig.connections.run(() => client(limits: limits).models());

  Map<String, Object?> sent() =>
      jsonDecode(rig.server.seen.last.body) as Map<String, Object?>;

  group('a question', () {
    test('has the version, the key once and only what is needed', () async {
      final answer = await ask();
      expect((answer.text, answer.readTokens), ('He left.', 42));
      final [lookup, question] = rig.server.seen;
      expect((lookup.method, lookup.path), ('GET', '/v1/models/claude-a'));
      expect(lookup.body, isEmpty);
      expect((question.method, question.path), ('POST', '/v1/messages'));
      for (final seen in [lookup, question]) {
        expect(seen.headers['anthropic-version'], '[2026-10-21]');
        expect(seen.headers['authorization'], '[Bearer $_key]');
        expect(seen.headers, isNot(contains('x-api-key')));
        expect(seen.headers, isNot(contains('user-agent')));
      }
      expect(sent(), {
        'model': 'claude-a',
        'max_tokens': 16000,
        'stream': true,
        'system': 'Summarise.',
        'messages': [
          {'role': 'user', 'content': _bookText},
        ],
        'thinking': {'type': 'disabled'},
      });
    });

    test('the model is looked up once for all clients that share a memory, '
        'and each model by itself', () async {
      await ask();
      await ask();
      await ask(name: 'claude-b');
      expect(rig.server.seen.map((seen) => seen.path), [
        '/v1/models/claude-a',
        '/v1/messages',
        '/v1/messages',
        '/v1/models/claude-b',
        '/v1/messages',
      ]);
    });

    for (final (what, answer, thinking, config) in [
      ('is turned off', _model(), 'disabled', null),
      ('has another off', _model(off: 'between_tools'), 'between_tools', null),
      ('always happens', _model(off: null), null, {'effort': 'low'}),
      ('is not known', {'id': 'a', 'capabilities': null}, null, null),
      (
        'is told oddly',
        {
          'id': 'a',
          'capabilities': <Object?>[1],
        },
        null,
        null,
      ),
    ]) {
      test('thinking that $what', () async {
        model = answer;
        await ask();
        expect(
          sent()['thinking'],
          thinking == null ? null : {'type': thinking},
        );
        expect(sent()['output_config'], config);
      });
    }

    test('asks for no more than the model can write', () async {
      for (final (most, expected) in [
        (4096, 4096),
        (128000, 16000),
        (0, 16000),
        (null, 16000),
      ]) {
        memory = ReasoningRefusals();
        model = _model(most: most);
        await ask();
        expect(sent()['max_tokens'], expected);
      }
    });

    test('a typed name stays one part of the path', () async {
      await ask(name: 'a/../b?c#d é');
      expect(
        rig.server.seen.first.path,
        '/v1/models/a%2F..%2Fb%3Fc%23d%20%C3%A9',
      );
      expect(sent()['model'], 'a/../b?c#d é');
    });

    test('no text goes out when the model cannot be looked up', () async {
      for (final (answer, matcher) in [
        (
          raw('{}', status: 404),
          failsWith(AiServerFailure.refused, status: 404),
        ),
        (
          raw('{}', status: 401),
          failsWith(AiServerFailure.tokenRefused, status: 401),
        ),
        (json({'data': <Object?>[]}), failsWith(AiServerFailure.invalidAnswer)),
        (raw('<html>login</html>'), failsWith(AiServerFailure.invalidAnswer)),
      ]) {
        rig.server
          ..seen.clear()
          ..answer = answer;
        await expectLater(ask(), throwsA(matcher));
        expect(rig.server.seen.single.method, 'GET');
        expect('${rig.server.seen}', isNot(contains(_bookText)));
      }
    });

    test('stopped after the lookup, the text is not sent', () async {
      final cancel = CancelToken();
      rig.server.answer = (response) async {
        cancel.cancel();
        await json(_model())(response).catchError((Object _) {});
      };
      await expectLater(
        ask(cancel: cancel),
        throwsA(failsWith(AiServerFailure.cancelled)),
      );
      expect(rig.server.seen, hasLength(1));
    });

    test('lookup and question together have the time of one', () async {
      rig.server.answer = (response) async {
        if (rig.server.seen.last.method == 'POST') return;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await json(_model())(response);
      };
      final spent = Stopwatch()..start();
      await expectLater(
        ask(limits: const AiServerLimits(answer: Duration(seconds: 1))),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
      expect(rig.server.seen, hasLength(2));
      expect(spent.elapsedMilliseconds, lessThan(1250));
    });

    test('goes nowhere with the consent for another address', () {
      for (final other in [
        'http://192.168.1.21:8080/v1',
        'https://a.example',
      ]) {
        expect(
          () => client().model(
            'claude-a',
            consent: AiServerConsent.givenFor(AiServerAddress.parse(other)),
          ),
          throwsA(failsWith(AiServerFailure.noConsent)),
        );
      }
    });
  });

  group('an answer', () {
    for (final (reason, failure) in [
      ('max_tokens', AiServerFailure.answerCutOff),
      ('model_context_window_exceeded', AiServerFailure.answerCutOff),
      ('refusal', AiServerFailure.refused),
      ('tool_use', AiServerFailure.invalidAnswer),
      ('pause_turn', AiServerFailure.invalidAnswer),
      ('something_new', AiServerFailure.invalidAnswer),
      (null, AiServerFailure.invalidAnswer),
    ]) {
      test('that ended with $reason is no summary', () async {
        for (final content in [
          <Object?>[],
          [_text('He left and')],
        ]) {
          onMessage = json(_message(reason: reason, content: content));
          await expectLater(ask(), throwsA(failsWith(failure)));
        }
      });
    }

    test('is the text of its blocks, without thinking', () async {
      onMessage = json(
        _message(
          content: [
            {'type': 'thinking', 'thinking': 'Who is he?', 'signature': 'x'},
            _text('<thinking>Hm.</thinking>He '),
            {'type': 'new_kind', 'text': 'odd'},
            _text('left. '),
          ],
        ),
      );
      expect((await ask()).text, 'He left.');
    });

    test('without words, or in another form, is not understood', () async {
      for (final content in [
        <Object?>[],
        [_text(' \n')],
        [
          {'type': 'thinking', 'thinking': 'Who is he?'},
        ],
        'He left.',
        null,
      ]) {
        onMessage = json(_message(content: content));
        await expectLater(
          ask(),
          throwsA(failsWith(AiServerFailure.invalidAnswer)),
        );
      }
    });

    test('tells all that was read, also from a cache', () async {
      for (final (usage, read) in [
        (
          {
            'input_tokens': 5,
            'cache_creation_input_tokens': 10,
            'cache_read_input_tokens': 100,
          },
          115,
        ),
        (
          {
            'input_tokens': 5,
            'cache_creation_input_tokens': null,
            'cache_read_input_tokens': null,
          },
          5,
        ),
        (<String, Object?>{}, null),
        (null, null),
      ]) {
        onMessage = json({..._message(), 'usage': usage});
        expect((await ask()).readTokens, read);
      }
    });
  });

  for (final (status, failure) in [
    (301, AiServerFailure.redirected),
    (400, AiServerFailure.refused),
    (401, AiServerFailure.tokenRefused),
    (402, AiServerFailure.limited),
    (403, AiServerFailure.tokenRefused),
    (404, AiServerFailure.refused),
    (413, AiServerFailure.refused),
    (429, AiServerFailure.limited),
    (500, AiServerFailure.refused),
    (529, AiServerFailure.refused),
  ]) {
    test('status $status sends the text once and quotes nothing', () async {
      onMessage = raw('{"error":"$_key $_bookText"}', status: status);
      final printed = <String>[];
      late AiServerException error;
      await runZoned(
        () async {
          try {
            await ask();
            fail('no error');
          } on AiServerException catch (e) {
            error = e;
          }
        },
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect(error, failsWith(failure, status: status));
      expect(rig.server.seen.where((seen) => seen.method == 'POST').length, 1);
      expect(printed, isEmpty);
      for (final secret in [_key, _bookText, '192.168']) {
        expect('$error ${error.failure.message}', isNot(contains(secret)));
      }
    });
  }

  group('the list of models', () {
    Map<String, Object?> page(List<String> ids, {bool more = false}) => {
      'data': [
        for (final id in ids) {'type': 'model', 'id': id},
      ],
      'has_more': more,
      'first_id': ids.firstOrNull,
      'last_id': ids.lastOrNull,
    };

    test('is read page by page', () async {
      final pages = [
        page(['c', 'b&x=1'], more: true),
        page(['a']),
      ];
      rig.server.answer = (response) => json(pages.removeAt(0))(response);
      expect(await list(), ['c', 'b&x=1', 'a']);
      expect(rig.server.seen.map((seen) => seen.path), [
        '/v1/models?limit=1000',
        '/v1/models?limit=1000&after_id=b%26x%3D1',
      ]);
      for (final seen in rig.server.seen) {
        expect(seen.headers['anthropic-version'], '[2026-10-21]');
        expect(seen.headers['authorization'], '[Bearer $_key]');
      }
    });

    test('ends when the server does not come to an end', () async {
      rig.server.answer = json(page(['a'], more: true));
      await expectLater(
        list(),
        throwsA(failsWith(AiServerFailure.invalidAnswer)),
      );
      expect(rig.server.seen, hasLength(2));

      var next = 0;
      rig.server
        ..seen.clear()
        ..answer = (response) =>
            json(page(['m${next++}'], more: true))(response);
      expect(await list(), hasLength(10));
      expect(rig.server.seen, hasLength(10));

      rig.server
        ..seen.clear()
        ..answer = json(
          page([for (var i = 0; i < 1500; i++) 'm$i'], more: true),
        );
      expect(await list(), hasLength(1000));
      expect(rig.server.seen, hasLength(1));
    });

    test('that promises more without saying where is not understood', () async {
      for (final last in [null, 7, '', 'a\nb']) {
        rig.server.answer = json({
          ...page(['a'], more: true),
          'last_id': last,
        });
        await expectLater(
          list(),
          throwsA(failsWith(AiServerFailure.invalidAnswer)),
        );
      }
    });

    test('has the time of one request for all pages', () async {
      var next = 0;
      rig.server.answer = (response) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await json(page(['m${next++}'], more: true))(response);
      };
      await expectLater(
        list(limits: const AiServerLimits(models: Duration(milliseconds: 400))),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
      expect(rig.server.seen.length, lessThan(4));
    });
  });
}

Map<String, Object?> _text(String text) => {'type': 'text', 'text': text};

Map<String, Object?> _message({
  String? reason = 'end_turn',
  Object? content = const [
    {'type': 'text', 'text': 'He left.'},
  ],
}) => {
  'type': 'message',
  'role': 'assistant',
  'content': content,
  'stop_reason': reason,
  'usage': {'input_tokens': 42, 'output_tokens': 3},
};

/// A model as the Models API describes it; [off] is the way to turn its
/// thinking off.
Map<String, Object?> _model({String? off = 'disabled', int? most = 64000}) => {
  'type': 'model',
  'id': 'claude-a',
  'max_tokens': most,
  'capabilities': {
    'effort': {
      'supported': true,
      'low': {'supported': true},
    },
    'thinking': {
      'supported': true,
      'types': {
        'adaptive': {'supported': true},
        for (final type in ['disabled', 'between_tools'])
          type: {'supported': type == off},
      },
    },
  },
};
