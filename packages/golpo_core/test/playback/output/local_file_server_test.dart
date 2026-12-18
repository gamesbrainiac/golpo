@Tags(['audio-output'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/playback/testing.dart';
import 'package:golpo_core/playback_output_io.dart';
import 'package:test/test.dart';

/// A raw HTTP/1.1 answer.
final class _Answer {
  _Answer(this.status, this.headers, this.body);

  final int status;
  final Map<String, String> headers;
  final Uint8List body;
}

/// Sends [head] (request line and headers, without the final blank line) over
/// a fresh loopback connection to [port] and reads the whole answer. A raw
/// socket, so hostile requests reach the server exactly as written.
Future<_Answer> _raw(int port, String head) async {
  final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
  socket.add(latin1.encode('$head\r\nConnection: close\r\n\r\n'));
  await socket.flush();
  final bytes = BytesBuilder(copy: false);
  await socket.forEach(bytes.add);
  socket.destroy();
  final all = bytes.takeBytes();
  final split = _indexOf(all, latin1.encode('\r\n\r\n'));
  if (split < 0) return _Answer(0, const {}, Uint8List(0));
  final lines = latin1.decode(all.sublist(0, split)).split('\r\n');
  final status = int.parse(lines.first.split(' ')[1]);
  final headers = <String, String>{
    for (final line in lines.skip(1))
      line.substring(0, line.indexOf(':')).toLowerCase(): line
          .substring(line.indexOf(':') + 1)
          .trim(),
  };
  return _Answer(status, headers, Uint8List.sublistView(all, split + 4));
}

int _indexOf(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return i;
  }
  return -1;
}

/// A GET (or [method]) of [path] with extra header lines [extra].
Future<_Answer> _get(
  int port,
  String path, {
  String method = 'GET',
  List<String> extra = const [],
}) => _raw(
  port,
  ['$method $path HTTP/1.1', 'Host: 127.0.0.1:$port', ...extra].join('\r\n'),
);

void main() {
  late Directory dir;
  late FakeLocalNetworkMonitor network;
  late FakeClock clock;
  late LocalFileServer server;
  // 1000 bytes: 0, 1, ..., 255, 0, 1, ...
  final content = List<int>.generate(1000, (i) => i % 256);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('golpo_cast_serve_');
    network = FakeLocalNetworkMonitor();
    clock = FakeClock();
    server = LocalFileServer(network: network, clock: clock);
  });

  tearDown(() async {
    await server.stop();
    await network.dispose();
    await dir.delete(recursive: true);
  });

  Future<String> file(String name, [List<int>? bytes]) async {
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes ?? content);
    return f.path;
  }

  Future<CastFileSession> castFiles(
    List<CastMedia> files, {
    String receiver = '127.0.0.1',
  }) => server.start(receiverAddress: receiver, files: files);

  Future<CastFileSession> castOne([String name = 'book.mp3']) async =>
      castFiles([CastFileMedia(await file(name))]);

  group('URLs', () {
    test('are http on the Wi-Fi address with a 128-bit token', () async {
      final session = await castOne();
      final url = session.urlFor(0);
      expect(url.scheme, 'http');
      expect(url.host, '127.0.0.1');
      expect(url.port, session.port);
      expect(url.pathSegments, hasLength(3));
      expect(url.pathSegments[0], 's');
      expect(url.pathSegments[1], matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(url.pathSegments[2], '0');
      expect(() => session.urlFor(1), throwsRangeError);
    });

    test('carry a new token every session', () async {
      final a = (await castOne()).urlFor(0).pathSegments[1];
      final b = (await castOne()).urlFor(0).pathSegments[1];
      expect(a, isNot(b));
    });

    test('the token never appears in toString', () async {
      final session = await castOne();
      final token = session.urlFor(0).pathSegments[1];
      expect(session.toString(), isNot(contains(token)));
      expect(server.toString(), isNot(contains(token)));
    });
  });

  group('serving', () {
    test('GET sends the whole file with type, length and ranges', () async {
      final session = await castOne();
      final answer = await _get(session.port, session.urlFor(0).path);
      expect(answer.status, 200);
      expect(answer.body, content);
      expect(answer.headers['content-type'], 'audio/mpeg');
      expect(answer.headers['content-length'], '1000');
      expect(answer.headers['accept-ranges'], 'bytes');
      expect(answer.headers['cache-control'], 'no-store');
      expect(answer.headers.containsKey('server'), isFalse);
    });

    test('HEAD sends the headers and no body', () async {
      final session = await castOne();
      final answer = await _get(
        session.port,
        session.urlFor(0).path,
        method: 'HEAD',
      );
      expect(answer.status, 200);
      expect(answer.headers['content-length'], '1000');
      expect(answer.headers['accept-ranges'], 'bytes');
      expect(answer.body, isEmpty);
    });

    test('each file of the session is served at its index', () async {
      final session = await castFiles([
        CastFileMedia(await file('01.mp3', [1, 2, 3])),
        CastFileMedia(await file('02.m4b', [4, 5])),
      ]);
      final first = await _get(session.port, session.urlFor(0).path);
      final second = await _get(session.port, session.urlFor(1).path);
      expect(first.body, [1, 2, 3]);
      expect(second.body, [4, 5]);
      expect(second.headers['content-type'], 'audio/mp4');
    });

    test('content types follow the format', () async {
      const types = {
        'a.aac': 'audio/aac',
        'a.m4a': 'audio/mp4',
        'a.flac': 'audio/flac',
        'a.wav': 'audio/wav',
        'a.ogg': 'audio/ogg',
        'a.opus': 'audio/ogg',
      };
      final session = await castFiles([
        for (final name in types.keys) CastFileMedia(await file(name, [0])),
      ]);
      var i = 0;
      for (final type in types.values) {
        final answer = await _get(session.port, session.urlFor(i++).path);
        expect(answer.headers['content-type'], type);
      }
    });

    test('a file removed after the start gives 404', () async {
      final path = await file('book.mp3');
      final session = await castFiles([CastFileMedia(path)]);
      await File(path).delete();
      final answer = await _get(session.port, session.urlFor(0).path);
      expect(answer.status, 404);
    });
  });

  group('range', () {
    late CastFileSession session;
    late String path;
    setUp(() async {
      session = await castOne();
      path = session.urlFor(0).path;
    });

    Future<_Answer> range(String value, {String method = 'GET'}) =>
        _get(session.port, path, method: method, extra: ['Range: $value']);

    test('a closed range gives 206 with Content-Range', () async {
      final answer = await range('bytes=10-19');
      expect(answer.status, 206);
      expect(answer.headers['content-range'], 'bytes 10-19/1000');
      expect(answer.headers['content-length'], '10');
      expect(answer.headers['accept-ranges'], 'bytes');
      expect(answer.body, content.sublist(10, 20));
    });

    test('an open range runs to the end', () async {
      final answer = await range('bytes=990-');
      expect(answer.status, 206);
      expect(answer.headers['content-range'], 'bytes 990-999/1000');
      expect(answer.body, content.sublist(990));
    });

    test('a suffix range sends the last bytes', () async {
      final answer = await range('bytes=-5');
      expect(answer.status, 206);
      expect(answer.headers['content-range'], 'bytes 995-999/1000');
      expect(answer.body, content.sublist(995));
    });

    test('a suffix longer than the file sends all of it', () async {
      final answer = await range('bytes=-5000');
      expect(answer.status, 206);
      expect(answer.headers['content-range'], 'bytes 0-999/1000');
      expect(answer.body, content);
    });

    test('an end past the file is clamped', () async {
      final answer = await range('bytes=900-99999');
      expect(answer.status, 206);
      expect(answer.headers['content-range'], 'bytes 900-999/1000');
      expect(answer.body, content.sublist(900));
    });

    test('HEAD with a range gives the 206 headers and no body', () async {
      final answer = await range('bytes=0-99', method: 'HEAD');
      expect(answer.status, 206);
      expect(answer.headers['content-range'], 'bytes 0-99/1000');
      expect(answer.headers['content-length'], '100');
      expect(answer.body, isEmpty);
    });

    test('a start at or past the end gives 416 with the size', () async {
      for (final value in ['bytes=1000-', 'bytes=5000-6000']) {
        final answer = await range(value);
        expect(answer.status, 416, reason: value);
        expect(answer.headers['content-range'], 'bytes */1000');
        expect(answer.body, isEmpty);
      }
    });

    test('malformed and reversed ranges give 416', () async {
      for (final value in [
        'bytes=20-10',
        'bytes=-0',
        'bytes=-',
        'bytes=abc',
        'bytes=1-2-3',
        'bytes=${'9' * 30}-',
        'bytes',
        'bytes=0-${'1' * 80}',
      ]) {
        final answer = await range(value);
        expect(answer.status, 416, reason: value);
        expect(answer.body, isEmpty, reason: value);
      }
    });

    test('several ranges give 416, never a multipart body', () async {
      final answer = await range('bytes=0-1,5-6');
      expect(answer.status, 416);
      expect(answer.body, isEmpty);
      final twice = await _get(
        session.port,
        path,
        extra: ['Range: bytes=0-1', 'Range: bytes=5-6'],
      );
      expect(twice.status, 416);
    });

    test('another unit is ignored and the whole file is sent', () async {
      final answer = await range('items=0-1');
      expect(answer.status, 200);
      expect(answer.body, content);
    });

    test('If-Range never matches, so the whole file is sent', () async {
      final answer = await _get(
        session.port,
        path,
        extra: ['Range: bytes=0-1', 'If-Range: "x"'],
      );
      expect(answer.status, 200);
      expect(answer.body, content);
    });

    test('an empty file has no satisfiable range', () async {
      final empty = await castFiles([CastFileMedia(await file('e.mp3', []))]);
      final whole = await _get(empty.port, empty.urlFor(0).path);
      expect(whole.status, 200);
      expect(whole.body, isEmpty);
      final part = await _get(
        empty.port,
        empty.urlFor(0).path,
        extra: ['Range: bytes=-1'],
      );
      expect(part.status, 416);
      expect(part.headers['content-range'], 'bytes */0');
    });
  });

  group('decrypted downloads', () {
    test('are served by range through the DecryptingSource', () async {
      final source = FakeDecryptingSource(content);
      final session = await castFiles([
        CastDecryptedMedia(source: source, fileName: 'book.m4b'),
      ]);
      final answer = await _get(
        session.port,
        session.urlFor(0).path,
        extra: ['Range: bytes=100-299'],
      );
      expect(answer.status, 206);
      expect(answer.headers['content-type'], 'audio/mp4');
      expect(answer.headers['content-range'], 'bytes 100-299/1000');
      expect(answer.body, content.sublist(100, 300));
      expect(source.reads, [(100, 300)]);
      final whole = await _get(session.port, session.urlFor(0).path);
      expect(whole.body, content);
    });

    test('are closed once when the session ends', () async {
      final source = FakeDecryptingSource(content);
      final session = await castFiles([
        CastDecryptedMedia(source: source, fileName: 'book.mp3'),
      ]);
      expect(source.closed, isFalse);
      await session.stop();
      await session.stop();
      expect(source.closeCount, 1);
    });

    test('HEAD reads nothing', () async {
      final source = FakeDecryptingSource(content);
      final session = await castFiles([
        CastDecryptedMedia(source: source, fileName: 'book.mp3'),
      ]);
      final answer = await _get(
        session.port,
        session.urlFor(0).path,
        method: 'HEAD',
      );
      expect(answer.headers['content-length'], '1000');
      expect(source.reads, isEmpty);
    });
  });

  group('bad token', () {
    late CastFileSession session;
    late String token;
    setUp(() async {
      session = await castOne();
      token = session.urlFor(0).pathSegments[1];
    });

    Future<void> expectNotFound(String path) async {
      final answer = await _get(session.port, path);
      expect(answer.status, 404, reason: path);
      expect(answer.body, isEmpty, reason: path);
      expect(answer.headers['connection'], 'close', reason: path);
    }

    test('a path without the token gives 404', () async {
      await expectNotFound('/0');
      await expectNotFound('/s/0');
      await expectNotFound('/s//0');
      await expectNotFound('/');
    });

    test('a wrong token gives 404, even one digit off', () async {
      final last = token.substring(token.length - 1) == '0' ? '1' : '0';
      await expectNotFound('/s/${token.substring(0, 31)}$last/0');
      await expectNotFound('/s/${'0' * 32}/0');
      await expectNotFound('/s/${token.substring(0, 31)}/0');
      await expectNotFound('/s/${token}0/0');
      await expectNotFound('/s/${token.toUpperCase()}/0');
    });

    test('a token from an earlier session gives 404', () async {
      final next = await castOne();
      final answer = await _get(next.port, '/s/$token/0');
      expect(answer.status, 404);
    });

    test('path tricks give 404', () async {
      await expectNotFound('/s/$token/1');
      await expectNotFound('/s/$token/00');
      await expectNotFound('/s/$token/-1');
      await expectNotFound('/s/$token/0/');
      await expectNotFound('/s/$token/0?x=1');
      await expectNotFound('/s/$token/../$token/0/..');
      await expectNotFound('/s/$token/..%2F..%2Fetc%2Fpasswd');
      await expectNotFound('/s/$token/${dir.path}/book.mp3');
      await expectNotFound('/S/$token/0');
      await expectNotFound('//s/$token/0');
    });

    test(
      'a method other than GET or HEAD without the token gives 404',
      () async {
        final answer = await _get(session.port, '/0', method: 'DELETE');
        expect(answer.status, 404);
      },
    );
  });

  group('hostile requests with the token', () {
    late CastFileSession session;
    setUp(() async => session = await castOne());

    test('a method other than GET or HEAD gives 405', () async {
      for (final method in ['POST', 'PUT', 'DELETE', 'OPTIONS', 'TRACE']) {
        final answer = await _get(
          session.port,
          session.urlFor(0).path,
          method: method,
        );
        expect(answer.status, 405, reason: method);
        expect(answer.headers['allow'], 'GET, HEAD');
        expect(answer.body, isEmpty);
      }
    });

    test('oversized headers are refused without a body', () async {
      final answer = await _get(
        session.port,
        session.urlFor(0).path,
        extra: ['X-Pad: ${'a' * (CastServingLimits.maxHeaderBytes + 1)}'],
      );
      expect(answer.status, 431);
      expect(answer.body, isEmpty);
    });

    test('many headers over the total are refused too', () async {
      final answer = await _get(
        session.port,
        session.urlFor(0).path,
        extra: [for (var i = 0; i < 20; i++) 'X-Pad-$i: ${'b' * 500}'],
      );
      expect(answer.status, 431);
      expect(answer.body, isEmpty);
    });
  });

  group('wrong client', () {
    test('a request from another address gives 404', () async {
      // The receiver is another host; this test connects from loopback.
      final session = await castFiles([
        CastFileMedia(await file('book.mp3')),
      ], receiver: '127.0.0.2');
      final answer = await _get(session.port, session.urlFor(0).path);
      expect(answer.status, 404);
      expect(answer.body, isEmpty);
      final head = await _get(
        session.port,
        session.urlFor(0).path,
        method: 'HEAD',
      );
      expect(head.status, 404);
      expect(head.headers.containsKey('content-length'), isTrue);
      expect(head.headers['content-length'], '0');
    });

    test('a receiver address that is not one host is refused', () async {
      final path = await file('book.mp3');
      for (final receiver in ['0.0.0.0', '224.0.0.251', '::1', 'kitchen']) {
        await expectLater(
          castFiles([CastFileMedia(path)], receiver: receiver),
          throwsArgumentError,
          reason: receiver,
        );
      }
    });
  });

  group('binding', () {
    test('listens on the Wi-Fi address only', () async {
      final session = await castOne();
      expect(session.urlFor(0).host, '127.0.0.1');
      // Nothing answers on the IPv6 loopback at that port.
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv6, session.port),
        throwsA(isA<SocketException>()),
      );
    });

    test('without Wi-Fi nothing starts', () async {
      network.wifiAddress = null;
      await expectLater(castOne(), throwsA(isA<CastServingUnavailable>()));
      expect(server.current, isNull);
    });

    test('a wildcard, multicast or public address is never bound', () async {
      final path = await file('book.mp3');
      for (final address in ['0.0.0.0', '::', '224.0.0.1', '8.8.8.8', 'x']) {
        network.wifiAddress = address;
        await expectLater(
          castFiles([CastFileMedia(path)]),
          throwsA(isA<CastServingUnavailable>()),
          reason: address,
        );
      }
      expect(server.current, isNull);
    });

    test('an empty file list is refused', () async {
      await expectLater(castFiles(const []), throwsArgumentError);
    });
  });

  group('format check', () {
    test('a format the receiver cannot play starts nothing', () async {
      final ok = await file('01.mp3');
      final bad = await file('02.wma');
      final source = FakeDecryptingSource(content);
      await expectLater(
        castFiles([
          CastFileMedia(ok),
          CastFileMedia(bad),
          CastDecryptedMedia(source: source, fileName: 'x.mp3'),
        ]),
        throwsA(
          isA<UnsupportedCastFormat>()
              .having((e) => e.format, 'format', 'WMA')
              .having((e) => e.fileName, 'fileName', '02.wma'),
        ),
      );
      expect(server.current, isNull);
      // The caller still owns the sources of a session that never started.
      expect(source.closed, isFalse);
    });

    test('a file without an extension is an unknown format', () async {
      await expectLater(
        castFiles([CastFileMedia(await file('book'))]),
        throwsA(
          isA<UnsupportedCastFormat>().having(
            (e) => e.format,
            'format',
            'unknown',
          ),
        ),
      );
    });

    test('a custom receiver table is honoured', () async {
      server = LocalFileServer(
        network: network,
        clock: clock,
        formats: const CastReceiverFormats({'mp3': 'audio/mpeg'}),
      );
      await expectLater(
        castFiles([CastFileMedia(await file('book.flac'))]),
        throwsA(isA<UnsupportedCastFormat>()),
      );
      expect(await castOne(), isA<CastFileSession>());
    });
  });

  group('shutdown', () {
    Future<void> expectClosed(CastFileSession session, Uri url) async {
      expect(session.isServing, isFalse);
      expect(server.current, isNull);
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv4, url.port),
        throwsA(isA<SocketException>()),
      );
    }

    test('session end closes the port', () async {
      final session = await castOne();
      final url = session.urlFor(0);
      await session.stop();
      expect(await session.ended, CastServingEnd.sessionEnded);
      expect(session.endReason, CastServingEnd.sessionEnded);
      await expectClosed(session, url);
    });

    test('stopping the server ends its session', () async {
      final session = await castOne();
      await server.stop();
      expect(await session.ended, CastServingEnd.sessionEnded);
    });

    test('a new session replaces the old one', () async {
      final source = FakeDecryptingSource(content);
      final old = await castFiles([
        CastDecryptedMedia(source: source, fileName: 'a.mp3'),
      ]);
      final url = old.urlFor(0);
      final next = await castOne();
      expect(await old.ended, CastServingEnd.replaced);
      expect(source.closed, isTrue);
      expect(server.current, same(next));
      final answer = await _get(next.port, url.path);
      expect(answer.status, 404);
    });

    test('a session ended mid-body closes the connection', () async {
      final big = List<int>.filled(16 << 20, 7);
      final session = await castFiles([
        CastFileMedia(await file('big.mp3', big)),
      ]);
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        session.port,
      );
      socket.write('GET ${session.urlFor(0).path} HTTP/1.1\r\nHost: x\r\n\r\n');
      final first = Completer<void>();
      var received = 0;
      late final StreamSubscription<Uint8List> sub;
      sub = socket.listen((chunk) {
        received += chunk.length;
        if (!first.isCompleted) {
          // Stop reading so the server is still mid-body when it stops.
          sub.pause();
          first.complete();
        }
      });
      final done = sub.asFuture<void>().catchError((Object _) {});
      await first.future;
      await session.stop();
      sub.resume();
      await done;
      await sub.cancel();
      socket.destroy();
      expect(received, lessThan(big.length));
    });
  });

  group('expiry', () {
    test('the token expires after its lifetime and serving stops', () async {
      final source = FakeDecryptingSource(content);
      final session = await castFiles([
        CastDecryptedMedia(source: source, fileName: 'a.mp3'),
      ]);
      final url = session.urlFor(0);
      clock.advance(
        CastServingLimits.tokenLifetime - const Duration(seconds: 1),
      );
      expect((await _get(url.port, url.path)).status, 200);
      clock.advance(const Duration(seconds: 1));
      expect(await session.ended, CastServingEnd.tokenExpired);
      expect(source.closed, isTrue);
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv4, url.port),
        throwsA(isA<SocketException>()),
      );
    });
  });

  group('Wi-Fi loss', () {
    test('losing Wi-Fi stops serving', () async {
      final source = FakeDecryptingSource(content);
      final session = await castFiles([
        CastDecryptedMedia(source: source, fileName: 'a.mp3'),
      ]);
      final url = session.urlFor(0);
      network.wifiAddress = null;
      expect(await session.ended, CastServingEnd.networkLost);
      expect(source.closed, isTrue);
      expect(server.current, isNull);
      await expectLater(
        Socket.connect(InternetAddress.loopbackIPv4, url.port),
        throwsA(isA<SocketException>()),
      );
    });

    test('a new Wi-Fi address stops serving', () async {
      final session = await castOne();
      network.wifiAddress = '192.168.1.20';
      expect(await session.ended, CastServingEnd.networkLost);
    });

    test('the same address reported again keeps serving', () async {
      final session = await castOne();
      network.wifiAddress = '127.0.0.1';
      final answer = await _get(session.port, session.urlFor(0).path);
      expect(answer.status, 200);
      expect(session.isServing, isTrue);
    });

    test('rejoining serves again under a new session', () async {
      final old = await castOne();
      final oldUrl = old.urlFor(0);
      network.wifiAddress = null;
      await old.ended;
      network.wifiAddress = '127.0.0.1';
      final next = await castOne();
      expect(next.urlFor(0), isNot(oldUrl));
      expect((await _get(next.port, next.urlFor(0).path)).status, 200);
    });
  });
}
