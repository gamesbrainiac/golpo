/// The client for the user's AI server (add-book-summaries D1 to D4) against
/// a loopback server. HTTPS is in `golpo_plugin_host`'s
/// `test/services/ai_server_tls_test.dart`, where the test certificates are.
@Timeout(Duration(seconds: 30))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/net_io.dart';
import 'package:golpo_core/summaries_io.dart';
import 'package:test/test.dart';

import '../support/ai_server_rig.dart';
import '../support/secure_transfer_fakes.dart' show firstPublic;

const _nas = 'http://nas.local:11434/v1';
const _secret = 'sk-very-secret';
final _private = InternetAddress('192.168.1.20');

void main() {
  late AiServerRig rig;

  setUp(() async {
    rig = await AiServerRig.start();
    rig.resolver.answer('nas.local', [
      [_private],
    ]);
  });

  AiServerToken tokenFor(String address) =>
      AiServerToken.parse(_secret, AiServerAddress.parse(address));

  AiServerConsent consentFor(String address) =>
      AiServerConsent.givenFor(AiServerAddress.parse(address));

  late ReasoningRefusals refusals;
  setUp(() => refusals = ReasoningRefusals());

  Future<SummaryAnswer> ask({
    String text = 'the text',
    AiServerToken? token,
    String address = _nas,
    String model = 'gemma',
    AiServerLimits limits = const AiServerLimits(),
    CancelToken? cancel,
  }) => rig.connections.run(
    () =>
        AiServerClient(
              AiServerAddress.parse(address),
              token: token,
              limits: limits,
              resolver: rig.resolver,
              refusals: refusals,
            )
            .model(model, consent: consentFor(address))
            .answer(instruction: 'Summarise.', text: text, cancel: cancel),
  );

  Future<void> refused(String address, AiServerFailure failure) async {
    await expectLater(rig.models(address), throwsA(failsWith(failure)));
    expect(rig.server.seen, isEmpty);
  }

  group('requests', () {
    test('the models of the server are listed', () async {
      expect(await rig.models(_nas), ['gemma', 'qwen']);
      final seen = rig.server.seen.single;
      expect((seen.method, seen.path), ('GET', '/v1/models'));
      expect(seen.headers['host'], '[nas.local:11434]');
      expect(seen.headers, isNot(contains('authorization')));
      expect(seen.headers, isNot(contains('user-agent')));
      expect(rig.connections.made, ['192.168.1.20:11434']);
    });

    test('a server without a model gives an empty list', () async {
      for (final data in [null, <Object?>[]]) {
        rig.server.answer = json({'object': 'list', 'data': data});
        expect(await rig.models(_nas), isEmpty);
      }
    });

    test('a summary is asked for with the text and nothing else', () async {
      rig.server.answer = json({
        'choices': [
          {
            'message': {'role': 'assistant', 'content': 'Short.'},
          },
        ],
        'usage': {'prompt_tokens': 42},
      });
      final answer = await ask(text: 'Größe\n“quoted”');
      expect((answer.text, answer.readTokens), ('Short.', 42));
      final seen = rig.server.seen.single;
      expect((seen.method, seen.path), ('POST', '/v1/chat/completions'));
      expect(jsonDecode(seen.body), {
        'model': 'gemma',
        'messages': [
          {'role': 'system', 'content': 'Summarise.'},
          {'role': 'user', 'content': 'Größe\n“quoted”'},
        ],
        'stream': true,
        'stream_options': {'include_usage': true},
        'reasoning_effort': 'none',
      });
    });

    test('the context size is 4,096 tokens until the user raises it', () {
      final client = AiServerClient(AiServerAddress.parse(_nas));
      final consent = consentFor(_nas);
      expect(client.model('a', consent: consent).contextTokens, 4096);
      expect(
        client.model('a', consent: consent, contextTokens: 9000).contextTokens,
        9000,
      );
    });

    // Without any consent the call does not compile: it is required.
    test('no text goes out with the consent for another address', () async {
      final client = AiServerClient(AiServerAddress.parse(_nas));
      for (final other in [
        'https://nas.local:11434/v1',
        'http://other.local:11434/v1',
        'http://nas.local:1234/v1',
      ]) {
        expect(
          () => client.model('gemma', consent: consentFor(other)),
          throwsA(failsWith(AiServerFailure.noConsent)),
        );
      }
      expect(rig.connections.made, isEmpty);
    });

    test('a bad model name is left out and the rest is kept', () async {
      rig.server.answer = json({
        'data': [
          for (final id in [
            'gemma:4b',
            '',
            '  ',
            'a\nb',
            'a\u0000b',
            'a\u202Egnp', // right-to-left override
            'a\u2066b',
            'a\u200Bb', // zero width
            'a\u2028b',
            'x' * 201,
            'x' * 200,
            'Modell größer/v2',
          ])
            {'id': id},
        ],
      });
      expect(await rig.models(_nas), [
        'gemma:4b',
        'x' * 200,
        'Modell größer/v2',
      ]);
    });

    test('a very long list of models is cut', () async {
      rig.server.answer = json({
        'data': [
          for (var i = 0; i < 1500; i++) {'id': 'm$i'},
        ],
      });
      expect(await rig.models(_nas), hasLength(1000));
    });

    test('a literal address is used without a lookup', () async {
      await rig.models('http://10.0.0.7:8080');
      await rig.models('http://[fd00::7]:8080');
      expect(rig.connections.made, ['10.0.0.7:8080', 'fd00::7:8080']);
      expect(rig.server.seen.last.headers['host'], '[[fd00::7]:8080]');
      expect(rig.resolver.lookups, isEmpty);
    });

    test('a zone is used to connect and is not sent', () async {
      await rig.models('http://[fe80::7%25en0]:8080');
      expect(rig.connections.made.single, startsWith('fe80::7'));
      expect(rig.server.seen.single.headers['host'], '[[fe80::7]:8080]');
    });

    test('loopback itself works without any stand-in', () async {
      final client = AiServerClient(
        AiServerAddress.parse('http://127.0.0.1:${rig.server.port}/v1'),
      );
      expect(await client.models(), ['gemma', 'qwen']);
    });
  });

  group('thinking', () {
    Object? effortOf(SeenRequest seen) =>
        (jsonDecode(seen.body) as Map)['reasoning_effort'];

    /// Refuses the field with [status] and answers without it.
    void refuseTheField({int status = 400}) =>
        rig.server.answer = (response) => effortOf(rig.server.seen.last) == null
        ? json(_answerOf('Short.'))(response)
        : raw('{"error":"unknown field"}', status: status)(response);

    test('a server that refuses the field is asked once more without it, and '
        'never again with it', () async {
      refuseTheField();
      expect((await ask(token: tokenFor(_nas))).text, 'Short.');
      final [first, second] = rig.server.seen;
      expect(jsonDecode(first.body), {
        ...jsonDecode(second.body) as Map,
        'reasoning_effort': 'none',
      });
      expect(effortOf(second), isNull);
      // The same address, checked again, and the same token.
      expect(rig.connections.made, List.filled(2, '192.168.1.20:11434'));
      expect(rig.resolver.lookups, hasLength(2));
      expect(second.headers['authorization'], '[Bearer $_secret]');

      await ask();
      expect(rig.server.seen, hasLength(3));
      expect(effortOf(rig.server.seen.last), isNull);
    });

    test('another address, and another model, is asked with it', () async {
      refuseTheField();
      await ask();
      rig.resolver.answer('other.local', [
        [_private],
      ]);
      await ask(address: 'http://other.local:11434/v1');
      expect(rig.server.seen.map(effortOf), ['none', null, 'none', null]);
      await ask(model: 'qwen');
      await ask();
      expect(rig.server.seen.skip(4).map(effortOf), ['none', null, null]);
    });

    test(
      'a name that leads elsewhere by the second request gets none',
      () async {
        rig.resolver.answer('nas.local', [
          [_private],
          [firstPublic],
        ]);
        refuseTheField();
        await expectLater(
          ask(),
          throwsA(failsWith(AiServerFailure.needsHttps)),
        );
        expect(rig.server.seen, hasLength(1));
        expect(rig.connections.made, hasLength(1));
      },
    );

    test('a 400 for another reason ends after the last way to ask, and is not '
        'remembered', () async {
      rig.server.answer = raw('{}', status: 400);
      await expectLater(
        ask(),
        throwsA(failsWith(AiServerFailure.refused, status: 400)),
      );
      expect(rig.server.seen.map(effortOf), ['none', null, null]);
      rig.server.answer = json(_answerOf('Short.'));
      await ask();
      expect(effortOf(rig.server.seen.last), 'none');
      expect(
        jsonDecode(rig.server.seen.last.body),
        containsPair('stream', true),
      );
    });

    for (final status in [301, 401, 402, 403, 404, 413, 429, 500, 503, 529]) {
      test('status $status is not asked again', () async {
        refuseTheField(status: status);
        await expectLater(ask(), throwsA(isA<AiServerException>()));
        expect(rig.server.seen, hasLength(1));
      });
    }

    test('an answer that is no use, and a broken connection, are not asked '
        'again', () async {
      for (final answer in <FutureOr<void> Function(HttpResponse)>[
        raw('no json'),
        json(_answerOf('')),
        (response) async => (await response.detachSocket()).destroy(),
      ]) {
        rig.server
          ..seen.clear()
          ..answer = answer;
        await expectLater(ask(), throwsA(isA<AiServerException>()));
        expect(rig.server.seen, hasLength(1));
      }
    });

    test('stopped between the two, the second is not sent', () async {
      final cancel = CancelToken();
      rig.server.answer = (response) async {
        cancel.cancel();
        await raw('{}', status: 400)(response).catchError((Object _) {});
      };
      await expectLater(
        ask(cancel: cancel),
        throwsA(failsWith(AiServerFailure.cancelled)),
      );
      expect(rig.server.seen, hasLength(1));
    });

    test('both together have the time of one', () async {
      rig.server.answer = (response) async {
        if (effortOf(rig.server.seen.last) == null) return;
        await Future<void>.delayed(const Duration(milliseconds: 300));
        await raw('{}', status: 400)(response);
      };
      final spent = Stopwatch()..start();
      await expectLater(
        ask(limits: const AiServerLimits(answer: Duration(seconds: 1))),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
      expect(rig.server.seen, hasLength(2));
      expect(spent.elapsedMilliseconds, lessThan(1250));
    });

    for (final (content, text) in [
      ('<think>Who is he?</think>\n\nHe left.', 'He left.'),
      ('<THINKING>\na\nb</THINKING> He left.', 'He left.'),
      ('Who is he?</think>He left.', 'He left.'),
      ('<think></think><think>x</think>He left. ', 'He left.'),
      ('He thinks. 1 < 2 > 0', 'He thinks. 1 < 2 > 0'),
      ('<think>Who is he?</think>\n', null),
      ('<think>Who is he? He left', null),
      ('<think>a</think>He <think>left', null),
    ]) {
      test('"${content.replaceAll('\n', ' ')}"', () async {
        rig.server.answer = json(_answerOf(content));
        if (text == null) {
          await expectLater(
            ask(),
            throwsA(failsWith(AiServerFailure.invalidAnswer)),
          );
        } else {
          expect((await ask()).text, text);
        }
      });
    }

    test('an answer that was not finished', () async {
      for (final (reason, failure) in [
        ('length', AiServerFailure.answerCutOff),
        ('content_filter', AiServerFailure.refused),
      ]) {
        for (final content in ['He left and', '']) {
          rig.server.answer = json(_answerOf(content, finish: reason));
          await expectLater(ask(), throwsA(failsWith(failure)));
        }
      }
      rig.server.answer = json(_answerOf('He left.', finish: 'stop'));
      expect((await ask()).text, 'He left.');
    });

    test('the app shares one memory between its clients', () async {
      refuseTheField();
      final address = 'http://127.0.0.1:${rig.server.port}/v1';
      for (var i = 0; i < 2; i++) {
        await AiServerClient(AiServerAddress.parse(address))
            .model('gemma', consent: consentFor(address))
            .answer(instruction: 'Summarise.', text: 'the text');
      }
      expect(rig.server.seen.map(effortOf), ['none', null, null]);
    });
  });

  group('plain HTTP', () {
    test('a name with a private and a public address is refused', () async {
      for (final answer in [
        [_private, firstPublic],
        [firstPublic, _private],
      ]) {
        rig.resolver.answer('nas.local', [answer]);
        await refused(_nas, AiServerFailure.needsHttps);
      }
      expect(rig.connections.made, isEmpty);
    });

    for (final address in [
      '93.184.215.14',
      '0.0.0.0',
      '100.64.0.1',
      '::ffff:192.168.1.20',
      '::ffff:8.8.8.8',
      '::',
    ]) {
      test('a name that leads to $address is refused', () async {
        rig.resolver.answer('nas.local', [
          [InternetAddress(address)],
        ]);
        await refused(_nas, AiServerFailure.needsHttps);
        expect(rig.connections.made, isEmpty);
      });
    }

    for (final address in ['127.0.0.1', '::1', 'fe80::1%lo0', '169.254.7.7']) {
      test('a name that leads to $address is allowed', () async {
        rig.resolver.answer('nas.local', [
          [InternetAddress(address)],
        ]);
        expect(await rig.models(_nas), hasLength(2));
      });
    }

    test('a name that changes its answer cannot redirect the connection, and '
        'is checked again for the next one', () async {
      rig.resolver.answer('nas.local', [
        [_private],
        [firstPublic],
      ]);
      await rig.models(_nas);
      expect(rig.resolver.lookups, hasLength(1));
      expect(rig.connections.made, ['192.168.1.20:11434']);
      await expectLater(
        rig.models(_nas),
        throwsA(failsWith(AiServerFailure.needsHttps)),
      );
      expect(rig.server.seen, hasLength(1));
      expect(rig.connections.made, hasLength(1));
    });

    test('a socket connected to another address is closed unused', () async {
      rig.connections.pretendedRemote = firstPublic;
      await refused(_nas, AiServerFailure.needsHttps);
      expect(rig.connections.pretending.single.destroyed, isTrue);
    });

    test('a proxy is not used', () async {
      final asked = <String>[];
      await HttpOverrides.runWithHttpOverrides(
        () => rig.models(_nas),
        _ProxyFromEnvironment(asked),
      );
      expect(asked, isEmpty);
      expect(rig.connections.made, ['192.168.1.20:11434']);
      expect(rig.server.seen.single.path, '/v1/models');
    });
  });

  group('the token', () {
    test('goes to its own address', () async {
      await rig.models(_nas, token: tokenFor(_nas));
      expect(
        rig.server.seen.single.headers['authorization'],
        '[Bearer $_secret]',
      );
    });

    test('goes to no other scheme, host or port', () async {
      for (final other in [
        'https://nas.local:11434/v1',
        'http://other.local:11434/v1',
        'http://nas.local:1234/v1',
      ]) {
        await rig.models(_nas, token: tokenFor(other));
        expect(rig.server.seen.last.headers, isNot(contains('authorization')));
      }
    });
  });

  group('answers', () {
    test('a redirect is an error and is not followed', () async {
      for (final status in [301, 302, 303, 307, 308]) {
        rig.server
          ..seen.clear()
          ..answer = (response) async {
            response
              ..statusCode = status
              ..headers.set('location', '/v1/elsewhere');
            await response.close();
          };
        await expectLater(
          rig.models(_nas, token: tokenFor(_nas)),
          throwsA(failsWith(AiServerFailure.redirected, status: status)),
        );
        expect(rig.server.seen, hasLength(1));
      }
    });

    for (final (status, failure) in [
      (401, AiServerFailure.tokenRefused),
      (403, AiServerFailure.tokenRefused),
      (402, AiServerFailure.limited),
      (429, AiServerFailure.limited),
      (413, AiServerFailure.refused),
      (529, AiServerFailure.refused),
      (404, AiServerFailure.refused),
      (500, AiServerFailure.refused),
    ]) {
      test('status $status', () async {
        rig.server.answer = raw('{"error":"$_secret"}', status: status);
        await expectLater(
          rig.models(_nas),
          throwsA(failsWith(failure, status: status)),
        );
      });
    }

    for (final (what, body) in [
      ('empty', ''),
      ('not JSON', '<html>router login</html>'),
      ('cut off', '{"data":['),
      ('a list', '[]'),
      ('another object', '{"models":[]}'),
      ('a list of other things', '{"data":["gemma"]}'),
      ('nested very deeply', '[' * 100000),
    ]) {
      test('an answer that is $what', () async {
        rig.server.answer = raw(body);
        await expectLater(
          rig.models(_nas),
          throwsA(failsWith(AiServerFailure.invalidAnswer)),
        );
      });
    }

    test('an answer that is not UTF-8, or compressed', () async {
      rig.server.answer = (response) async {
        response.add([0x7B, 0xFF, 0x7D]);
        await response.close();
      };
      await expectLater(
        rig.models(_nas),
        throwsA(failsWith(AiServerFailure.invalidAnswer)),
      );
      rig.server.answer = (response) async {
        response
          ..headers.set('content-encoding', 'gzip')
          ..add(gzip.encode(utf8.encode(jsonEncode(modelsAnswer))));
        await response.close();
      };
      await expectLater(
        rig.models(_nas),
        throwsA(failsWith(AiServerFailure.invalidAnswer)),
      );
    });

    test('a summary without words', () async {
      for (final choices in [
        <Object?>[],
        [
          {
            'message': {'content': ' \n'},
          },
        ],
        [
          {
            'message': {'content': null},
          },
        ],
      ]) {
        rig.server.answer = json({'choices': choices});
        await expectLater(
          ask(),
          throwsA(failsWith(AiServerFailure.invalidAnswer)),
        );
      }
    });

    test('an answer that is too large, declared or not', () async {
      const limits = AiServerLimits(maxAnswerBytes: 1000);
      for (final declared in [true, false]) {
        rig.server.answer = (response) async {
          if (declared) response.contentLength = 5000;
          response.write('x' * 5000);
          await response.close().catchError((Object _) {});
        };
        await expectLater(
          rig.models(_nas, limits: limits),
          throwsA(failsWith(AiServerFailure.tooLarge)),
        );
      }
    });

    test('a connection that breaks', () async {
      rig.server.answer = (response) async {
        response.contentLength = 5000;
        final socket = await response.detachSocket();
        socket.destroy();
      };
      await expectLater(
        rig.models(_nas),
        throwsA(failsWith(AiServerFailure.cannotConnect)),
      );
    });
  });

  group('time', () {
    test('a longer text has more of it, up to an end', () {
      const limits = AiServerLimits();
      expect(limits.answerFor(0), const Duration(minutes: 15));
      expect(limits.answerFor(6000), const Duration(minutes: 16));
      expect(limits.answerFor(900000), const Duration(minutes: 165));
      expect(limits.answerFor(1000000), const Duration(hours: 3));
      expect(limits.answerFor(50000000), const Duration(hours: 3));
    });

    test('the text that is sent decides', () async {
      const limits = AiServerLimits(
        answer: Duration(milliseconds: 100),
        forEachToken: Duration(milliseconds: 1),
      );
      rig.server.answer = (response) async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await json({
          'choices': [
            {
              'message': {'content': 'He left.'},
            },
          ],
        })(response);
      };
      await expectLater(
        ask(limits: limits),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
      final answer = await ask(limits: limits, text: 'word ' * 5000);
      expect(answer.text, 'He left.');
    });

    test('a text of a million tokens arrives whole', () async {
      rig.server.answer = json({
        'choices': [
          {
            'message': {'content': 'He left.'},
          },
        ],
      });
      final text = 'He said "no" and left.\n' * 110000;
      await ask(text: text);
      final body = jsonDecode(rig.server.seen.single.body) as Map;
      expect((body['messages'] as List).last, {
        'role': 'user',
        'content': text,
      });
    });

    const limits = AiServerLimits(
      connect: Duration(milliseconds: 200),
      models: Duration(milliseconds: 400),
    );

    test('a server that never answers', () async {
      rig.server.answer = (_) {};
      await expectLater(
        rig.models(_nas, limits: limits),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
    });

    test('a server that sends a byte now and then', () async {
      rig.server.answer = (response) async {
        final drip = Timer.periodic(const Duration(milliseconds: 50), (_) {
          response.write(' ');
          response.flush().ignore();
        });
        addTearDown(drip.cancel);
        response.done.ignore();
      };
      await expectLater(
        rig.models(_nas, limits: limits),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
    });

    test('a lookup that never ends', () async {
      final client = AiServerClient(
        AiServerAddress.parse(_nas),
        limits: limits,
        resolver: const _SilentResolver(),
      );
      await expectLater(
        client.models(),
        throwsA(failsWith(AiServerFailure.timeout)),
      );
    });

    test('a connection that starts only after the end is cancelled', () async {
      final starting = Completer<ConnectionTask<Socket>>();
      final cancelled = Completer<void>();
      await IOOverrides.runZoned(
        () => expectLater(
          AiServerClient(
            AiServerAddress.parse('http://192.168.1.20/v1'),
            limits: limits,
          ).models(),
          throwsA(failsWith(AiServerFailure.timeout)),
        ),
        socketStartConnect: (_, _, {sourceAddress, sourcePort = 0}) =>
            starting.future,
      );
      starting.complete(
        ConnectionTask.fromSocket(
          Completer<Socket>().future,
          cancelled.complete,
        ),
      );
      await cancelled.future;
    });

    test('the user stops a request', () async {
      final arrived = Completer<void>();
      rig.server.answer = (_) => arrived.complete();
      final cancel = CancelToken();
      final result = expectLater(
        rig.models(_nas, cancel: cancel),
        throwsA(failsWith(AiServerFailure.cancelled)),
      );
      await arrived.future;
      cancel.cancel();
      await result;
    });

    test('a request stopped before it starts asks nobody', () async {
      await expectLater(
        rig.models(_nas, cancel: CancelToken()..cancel()),
        throwsA(failsWith(AiServerFailure.cancelled)),
      );
      expect(rig.resolver.lookups, isEmpty);
    });
  });

  test('a name nobody knows', () async {
    rig.resolver.failure = const SocketException('Failed lookup: nas.local');
    await refused(_nas, AiServerFailure.notFound);
    rig.resolver
      ..failure = null
      ..answer('nas.local', [[]]);
    await refused(_nas, AiServerFailure.notFound);
  });

  test('a port where nobody listens', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();
    await expectLater(
      AiServerClient(AiServerAddress.parse('http://127.0.0.1:$port')).models(),
      throwsA(failsWith(AiServerFailure.cannotConnect)),
    );
  });

  test(
    'no token, book text, answer or address in an error or in the log',
    () async {
      const bookText = 'It was a dark and stormy night';
      const answerText = 'The answer of the model';
      final printed = <String>[];
      final texts = <String>[];
      await runZonedGuarded(
        () async {
          final broken = <FutureOr<void> Function(HttpResponse)>[
            raw('{"$answerText": '),
            raw('{"error": "$answerText"}', status: 401),
            raw('{"error": "$answerText"}', status: 500),
            raw('{"error": "$answerText"}', status: 400),
            json(_answerOf(answerText, finish: 'length')),
            json(_answerOf('<think>$answerText')),
            json({'choices': answerText}),
            (response) async => (await response.detachSocket()).destroy(),
          ];
          for (final answer in broken) {
            rig.server.answer = answer;
            try {
              await ask(text: bookText, token: tokenFor(_nas));
              fail('no error');
            } on AiServerException catch (e) {
              texts.add('$e ${e.failure.message}');
            }
          }
          rig.server.answer = json({
            'choices': [
              {
                'message': {'content': answerText},
              },
            ],
          });
          final answer = await ask(text: bookText, token: tokenFor(_nas));
          expect(answer.text, answerText);
          texts.add('$answer');
        },
        (error, stack) => fail('an error got away: ${error.runtimeType}'),
        zoneSpecification: ZoneSpecification(
          print: (_, _, _, line) => printed.add(line),
        ),
      );
      expect(printed, isEmpty);
      expect(texts, hasLength(9));
      for (final secret in [_secret, bookText, answerText, 'nas.local']) {
        expect(texts.join('\n'), isNot(contains(secret)));
      }
    },
  );
}

Map<String, Object?> _answerOf(String content, {String? finish}) => {
  'choices': [
    {
      'message': {'role': 'assistant', 'content': content},
      'finish_reason': ?finish,
    },
  ],
};

/// The environment names a proxy for everything.
final class _ProxyFromEnvironment extends HttpOverrides {
  _ProxyFromEnvironment(this.asked);

  final List<String> asked;

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) {
    asked.add('$url');
    return 'PROXY 127.0.0.1:1';
  }
}

final class _SilentResolver implements HostResolver {
  const _SilentResolver();

  @override
  Future<List<InternetAddress>> lookup(String host) =>
      Completer<Never>().future;
}
