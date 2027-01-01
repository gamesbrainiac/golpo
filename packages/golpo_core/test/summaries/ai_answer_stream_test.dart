/// Answers that arrive as a stream (add-book-summaries design D24), for both
/// protocols, against a loopback server.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/src/net/tcp_keep_alive.dart';
import 'package:golpo_core/summaries_io.dart';
import 'package:test/test.dart';

import '../support/ai_server_rig.dart';

const _home = 'http://192.168.1.20:8080/v1';
const _key = 'sk-very-secret';
const _bookText = 'It was a dark and stormy night';
const _short = Duration(milliseconds: 100);

void main() {
  late AiServerRig rig;
  late ReasoningRefusals memory;
  final address = AiServerAddress.parse(_home);

  setUp(() async {
    rig = await AiServerRig.start();
    memory = ReasoningRefusals();
  });

  Future<SummaryAnswer> ask({
    AiCompanyProtocol? protocol,
    AiServerLimits limits = const AiServerLimits(),
    CancelToken? cancel,
  }) => rig.connections.run(
    () =>
        AiServerClient(
              address,
              token: AiServerToken.parse(_key, address),
              limits: limits,
              refusals: memory,
              protocol: protocol,
            )
            .model('a-model', consent: AiServerConsent.givenFor(address))
            .answer(instruction: 'Summarise.', text: _bookText, cancel: cancel),
  );

  /// Answers the question of Anthropic's protocol with [onMessage].
  Future<SummaryAnswer> askAnthropic(
    FutureOr<void> Function(HttpResponse) onMessage, {
    AiServerLimits limits = const AiServerLimits(),
  }) {
    rig.server.answer = (response) => rig.server.seen.last.method == 'POST'
        ? onMessage(response)
        : json({'id': 'a-model'})(response);
    return ask(protocol: AiCompanyProtocol.anthropicMessages, limits: limits);
  }

  Object? field(SeenRequest seen, String name) =>
      (jsonDecode(seen.body) as Map)[name];

  /// Sends [chunks], each one by itself.
  Future<void> Function(HttpResponse) inChunks(Iterable<List<int>> chunks) =>
      (response) async {
        startEventStream(response);
        try {
          for (final chunk in chunks) {
            response.add(chunk);
            await response.flush();
          }
          await response.close();
        } on Object {
          // Golpo has hung up.
        }
      };

  group('chat completions', () {
    test('the pieces become one answer, with what was read', () async {
      rig.server.answer = eventStream([
        {
          ...chatPiece('', more: {'role': 'assistant'}),
          'usage': null,
        },
        chatPiece('Größe '),
        chatPiece(null, more: {'reasoning': 'Hm.'}),
        chatPiece('“zählt”.', finish: ''),
        chatPiece(null, finish: 'stop'),
        {
          'choices': <Object?>[],
          'usage': {'prompt_tokens': 42, 'completion_tokens': 3},
        },
        '[DONE]',
      ]);
      final answer = await ask();
      expect((answer.text, answer.readTokens), ('Größe “zählt”.', 42));
      final seen = rig.server.seen.single;
      expect(field(seen, 'stream'), true);
      expect(field(seen, 'stream_options'), {'include_usage': true});
      expect(seen.headers['accept'], contains('text/event-stream'));
    });

    for (final (what, newline) in [
      ('LF', '\n'),
      ('CR LF', '\r\n'),
      ('CR', '\r'),
    ]) {
      test('lines that end with $what, cut anywhere', () async {
        final body = utf8.encode(
          [
            '\uFEFF: a comment',
            '',
            'event: message',
            'id: 7',
            'data:{"choices":[{"delta":{"content":"Größe 𝄞 “',
            '',
            // One event in two lines of data.
            'data: {"choices":[{"delta":',
            'data: {"content":"He left 🎧"}}]}',
            '',
            'data',
            '',
            'data: {"choices":[{"delta":{},"finish_reason":"stop"}]}',
            '',
            'data: [DONE]',
            '',
            '',
          ].join(newline).replaceFirst('“', '“"}}]}'),
        );
        for (final size in [1, 3, body.length]) {
          rig.server.answer = inChunks([
            for (var i = 0; i < body.length; i += size)
              body.sublist(i, (i + size).clamp(0, body.length)),
          ]);
          expect((await ask()).text, 'Größe 𝄞 “He left 🎧');
        }
      });
    }

    test('the reason decides as before, and a later one does not hide '
        'it', () async {
      for (final (reason, failure) in [
        ('length', AiServerFailure.answerCutOff),
        ('content_filter', AiServerFailure.refused),
      ]) {
        rig.server.answer = eventStream([
          chatPiece('He left and'),
          chatPiece(null, finish: reason),
          chatPiece(null, finish: 'stop'),
          '[DONE]',
        ]);
        await expectLater(ask(), throwsA(failsWith(failure)));
      }
    });

    test('an answer without its end is none', () async {
      for (final (events, failure) in [
        ([chatPiece('He left.')], AiServerFailure.cannotConnect),
        ([chatPiece('He left.'), '[DONE]'], AiServerFailure.invalidAnswer),
        (['[DONE]'], AiServerFailure.invalidAnswer),
        (<Object?>[], AiServerFailure.invalidAnswer),
        ([chatPiece(null, finish: 'stop')], AiServerFailure.invalidAnswer),
      ]) {
        rig.server
          ..seen.clear()
          ..answer = eventStream(events);
        await expectLater(ask(), throwsA(failsWith(failure)));
        expect(rig.server.seen, hasLength(1));
      }
      // The last event has no blank line after it.
      rig.server.answer = inChunks([
        utf8.encode(eventOf(chatPiece('He left.'))),
        utf8.encode('data: ${jsonEncode(chatPiece(null, finish: 'stop'))}\n'),
      ]);
      await expectLater(
        ask(),
        throwsA(failsWith(AiServerFailure.cannotConnect)),
      );
    });

    test('the end of the connection will do after the reason', () async {
      rig.server.answer = eventStream([chatPiece('He left.', finish: 'stop')]);
      expect((await ask()).text, 'He left.');
    });

    test('a server that does not hang up after the end', () async {
      rig.server.answer = (response) async {
        startEventStream(response);
        response
          ..write(eventOf(chatPiece('He left.', finish: 'stop')))
          ..write(eventOf('[DONE]'));
        await response.flush();
      };
      expect((await ask()).text, 'He left.');
    });

    test('a connection that breaks in the middle', () async {
      rig.server.answer = (response) async {
        final socket = await response.detachSocket(writeHeaders: false);
        socket.write(
          'HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\n'
          'content-length: 9999\r\n\r\n'
          '${eventOf(chatPiece('He left.', finish: 'stop'))}',
        );
        await socket.flush();
        socket.destroy();
      };
      await expectLater(
        ask(),
        throwsA(failsWith(AiServerFailure.cannotConnect)),
      );
    });

    test('an error in the middle, also after the reason', () async {
      for (final (error, failure, status) in <(Object, AiServerFailure, int)>[
        ({'message': _bookText}, AiServerFailure.refused, 500),
        ('oops', AiServerFailure.refused, 500),
        ({'code': 400, 'type': 'x'}, AiServerFailure.refused, 500),
        ({'code': 'insufficient_quota'}, AiServerFailure.limited, 429),
        ({'type': 'rate_limit_exceeded'}, AiServerFailure.limited, 429),
      ]) {
        rig.server
          ..seen.clear()
          ..answer = eventStream([
            chatPiece('He left.', finish: 'stop'),
            {'error': error},
            '[DONE]',
          ]);
        await expectLater(ask(), throwsA(failsWith(failure, status: status)));
        expect(rig.server.seen, hasLength(1));
      }
    });

    test('what is no stream of answers is not understood', () async {
      for (final body in [
        'data: {"choices": [\n\n',
        'data: [1]\n\n',
        'data: hello\n\n',
        '<html>login</html>\n\n',
        'data: ${'[' * 100000}\n\n',
      ]) {
        rig.server.answer = inChunks([utf8.encode(body)]);
        await expectLater(
          ask(),
          throwsA(failsWith(AiServerFailure.invalidAnswer)),
        );
      }
      rig.server.answer = inChunks([
        utf8.encode('data: '),
        [0xFF, 0xFE, 0x0A, 0x0A],
      ]);
      await expectLater(
        ask(),
        throwsA(failsWith(AiServerFailure.invalidAnswer)),
      );
    });
  });

  group('a server that does not stream', () {
    final whole = json({
      'choices': [
        {
          'message': {'content': 'He left.'},
          'finish_reason': 'stop',
        },
      ],
      'usage': {'prompt_tokens': 42},
    });

    test('may send one answer, whatever it calls it', () async {
      for (final type in ['application/json', 'text/event-stream']) {
        rig.server.answer = (response) async {
          response
            ..headers.set('content-type', type)
            ..write('\n {"choices":[{"message":{"content":"He left."}}]}');
          await response.close();
        };
        expect((await ask()).text, 'He left.');
      }
    });

    test('may refuse it, and is then not asked for it again', () async {
      rig.server.answer = (response) =>
          (field(rig.server.seen.last, 'stream') == true
          ? raw('{}', status: 400)
          : whole)(response);
      expect((await ask()).readTokens, 42);
      List<(Object?, Object?)> asked() => [
        for (final seen in rig.server.seen)
          (field(seen, 'stream'), field(seen, 'reasoning_effort')),
      ];
      expect(asked(), [(true, 'none'), (true, null), (false, null)]);
      expect(rig.server.seen.last.body, isNot(contains('stream_options')));
      // Only the stream was shown to be the reason.
      await ask();
      expect(asked().skip(3), [(false, 'none')]);
    });
  });

  group('Anthropic', () {
    const start = {
      'type': 'message_start',
      'message': {
        'content': <Object?>[],
        'stop_reason': null,
        'usage': {'input_tokens': 5, 'cache_read_input_tokens': 30},
      },
    };
    Map<String, Object?> block(String type, [String text = '']) => {
      'type': 'content_block_start',
      'index': 0,
      'content_block': {'type': type, 'text': text},
    };
    Map<String, Object?> delta(String text, [String type = 'text_delta']) => {
      'type': 'content_block_delta',
      'index': 0,
      'delta': {'type': type, 'text': text, 'thinking': text},
    };
    Map<String, Object?> ended(String? reason) => {
      'type': 'message_delta',
      'delta': {'stop_reason': reason},
      'usage': {'output_tokens': 3, 'input_tokens': 12},
    };
    const ping = {'type': 'ping'};
    const stop = {'type': 'message_stop'};

    test('the pieces become one answer, without thinking', () async {
      final answer = await askAnthropic(
        eventStream([
          start,
          ping,
          block('thinking'),
          delta('Who is he?', 'thinking_delta'),
          {'type': 'content_block_stop', 'index': 0},
          block('new_kind', 'odd'),
          delta('odd'),
          block('text', 'He '),
          delta('left'),
          ping,
          {'type': 'new_event', 'text': 'odd'},
          delta('.'),
          ended('end_turn'),
          stop,
        ]),
      );
      // The later count of what was read replaces the earlier one.
      expect((answer.text, answer.readTokens), ('He left.', 42));
      expect(field(rig.server.seen.last, 'stream'), true);
    });

    test('only an answer with its end and a good reason is one', () async {
      for (final (events, failure) in [
        ([ended('end_turn')], AiServerFailure.cannotConnect),
        ([stop], AiServerFailure.invalidAnswer),
        ([ended(null), stop], AiServerFailure.invalidAnswer),
        ([ended('max_tokens'), stop], AiServerFailure.answerCutOff),
        ([ended('refusal'), stop], AiServerFailure.refused),
        ([ended('pause_turn'), stop], AiServerFailure.invalidAnswer),
      ]) {
        rig.server.seen.clear();
        await expectLater(
          askAnthropic(
            eventStream([start, block('text'), delta('He left.'), ...events]),
          ),
          throwsA(failsWith(failure)),
        );
      }
    });

    test('an error in the middle', () async {
      for (final (type, failure, status) in [
        ('overloaded_error', AiServerFailure.refused, 500),
        ('rate_limit_error', AiServerFailure.limited, 429),
        ('billing_error', AiServerFailure.limited, 429),
      ]) {
        rig.server.seen.clear();
        await expectLater(
          askAnthropic(
            eventStream([
              start,
              block('text', 'He left.'),
              {
                'type': 'error',
                'error': {'type': type, 'message': _bookText},
              },
            ]),
          ),
          throwsA(failsWith(failure, status: status)),
        );
        expect(
          rig.server.seen.where((seen) => seen.method == 'POST').length,
          1,
        );
      }
    });

    const limits = AiServerLimits(companySilence: _short);

    test('may not be silent for long before it begins', () async {
      await expectLater(
        askAnthropic((_) {}, limits: limits),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
      await expectLater(
        askAnthropic((response) async {
          startEventStream(response);
          response.write(eventOf(start));
          await response.flush();
        }, limits: limits),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
    });

    test('has the time it needs while it sends pings', () async {
      final answer = await askAnthropic(
        (response) async {
          startEventStream(response);
          for (var i = 0; i < 12; i++) {
            response.write(eventOf(ping));
            await response.flush();
            await Future<void>.delayed(_short ~/ 4);
          }
          await endEventStream(response, [
            block('text', 'He left.'),
            ended('end_turn'),
            stop,
          ]);
        },
        limits: const AiServerLimits(
          companySilence: Duration(milliseconds: 250),
        ),
      );
      expect(answer.text, 'He left.');
    });
  });

  group('limits', () {
    /// Begins an answer and then sends [again] every 25 milliseconds.
    FutureOr<void> Function(HttpResponse) going(
      String again, {
      Object? first,
    }) => (response) async {
      startEventStream(response);
      response.write(eventOf(first ?? chatPiece('He left and')));
      await response.flush();
      final drip = Timer.periodic(const Duration(milliseconds: 25), (_) {
        response.write(again);
        response.flush().ignore();
      });
      addTearDown(drip.cancel);
      response.done.ignore();
    };

    test('silence after the first words', () async {
      for (final piece in [
        chatPiece('He left and'),
        chatPiece(null, more: {'reasoning_content': 'Hm.'}),
      ]) {
        rig.server.answer = going('', first: piece);
        await expectLater(
          ask(limits: const AiServerLimits(silence: _short)),
          throwsA(failsWith(AiServerFailure.timeout)),
        );
      }
    });

    test('a first piece without words does not begin the answer', () async {
      rig.server.answer = (response) async {
        startEventStream(response);
        response.write(eventOf(chatPiece('', more: {'role': 'assistant'})));
        await response.flush();
        await Future<void>.delayed(_short * 5);
        await endEventStream(response, [chatPiece('He left.', finish: 'stop')]);
      };
      final answer = await ask(limits: const AiServerLimits(silence: _short));
      expect(answer.text, 'He left.');
    });

    test('comments are life, and the time of the request still ends '
        'it', () async {
      rig.server.answer = going(': ping\n\n');
      final spent = Stopwatch()..start();
      await expectLater(
        ask(
          limits: const AiServerLimits(
            answer: Duration(seconds: 1),
            silence: Duration(milliseconds: 250),
          ),
        ),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
      expect(spent.elapsedMilliseconds, greaterThan(900));
    });

    test('the size holds for many events and for one endless line', () async {
      const limits = AiServerLimits(maxAnswerBytes: 20000);
      for (final chunk in [
        eventOf(chatPiece('word')),
        ': ${'x' * 200}\n',
        'x' * 200,
      ]) {
        rig.server.answer = inChunks(
          Iterable.generate(5000, (_) => utf8.encode(chunk)),
        );
        await expectLater(
          ask(limits: limits),
          throwsA(failsWith(AiServerFailure.tooLarge)),
        );
      }
    });

    test('the user stops an answer that has begun', () async {
      final cancel = CancelToken();
      rig.server.answer = going(eventOf(chatPiece('more')));
      Timer(_short, cancel.cancel);
      await expectLater(
        ask(cancel: cancel),
        throwsA(failsWith(AiServerFailure.cancelled)),
      );
    });

    test('the system watches over the connection meanwhile', () async {
      late List<int> values;
      rig.server.answer = (response) async {
        values = readTcpKeepAlive(rig.connections.sockets.single.getRawOption);
        await eventStream([chatPiece('He left.', finish: 'stop')])(response);
      };
      await ask();
      expect(values, hasLength(4));
      // macOS gives the bit of the option and not 1.
      expect(values.first, isNot(0));
      expect(values.skip(1), [60, 30, 4]);
    }, testOn: 'mac-os || linux');
  });

  test('nothing of a stream is in an error or in the log', () async {
    final printed = <String>[];
    final texts = <String>[];
    await runZonedGuarded(
      () async {
        for (final body in [
          eventOf(chatPiece(_bookText)),
          eventOf({
            'error': {'message': _bookText, 'type': _bookText},
          }),
          'data: $_bookText\n\n',
          eventOf(chatPiece(_bookText, finish: 'length')),
          _bookText,
        ]) {
          rig.server.answer = inChunks([utf8.encode(body)]);
          try {
            await ask();
            fail('no error');
          } on AiServerException catch (e) {
            texts.add('$e ${e.failure.message}');
          }
        }
      },
      (error, stack) => fail('an error got away: ${error.runtimeType}'),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.add(line),
      ),
    );
    expect(printed, isEmpty);
    expect(texts, hasLength(5));
    for (final secret in [_key, _bookText, '192.168']) {
      expect(texts.join('\n'), isNot(contains(secret)));
    }
  });
}
