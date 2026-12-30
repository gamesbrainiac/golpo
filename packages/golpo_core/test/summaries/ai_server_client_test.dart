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

  Future<SummaryAnswer> ask({String text = 'the text', AiServerToken? token}) =>
      rig.connections.run(
        () =>
            AiServerClient(
                  AiServerAddress.parse(_nas),
                  token: token,
                  resolver: rig.resolver,
                )
                .model('gemma', consent: consentFor(_nas))
                .answer(instruction: 'Summarise.', text: text),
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
        'stream': false,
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
      expect(texts, hasLength(6));
      for (final secret in [_secret, bookText, answerText, 'nas.local']) {
        expect(texts.join('\n'), isNot(contains(secret)));
      }
    },
  );
}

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
