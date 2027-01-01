/// TEST ONLY: a stand-in for an AI server on loopback, and connections that
/// are recorded and led to it, so that no test leaves this computer.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:golpo_core/golpo_core.dart';
import 'package:golpo_core/summaries_io.dart';
import 'package:test/test.dart';

import 'secure_transfer_fakes.dart';

/// A request as the server saw it.
typedef SeenRequest = ({
  String method,
  String path,
  Map<String, String> headers,
  String body,
});

/// Answers every request with [answer], and records it.
final class FakeAiServer {
  FakeAiServer._(this._server) {
    _server.listen((request) async {
      final headers = <String, String>{};
      request.headers.forEach((name, values) => headers[name] = '$values');
      seen.add((
        method: request.method,
        path: '${request.uri}',
        headers: headers,
        body: await utf8.decodeStream(request),
      ));
      await answer(request.response);
    });
  }

  static Future<FakeAiServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    return FakeAiServer._(server);
  }

  final HttpServer _server;
  final List<SeenRequest> seen = [];

  int get port => _server.port;

  FutureOr<void> Function(HttpResponse) answer = json(modelsAnswer);
}

const modelsAnswer = {
  'object': 'list',
  'data': [
    {'id': 'gemma', 'object': 'model'},
    {'id': 'qwen', 'object': 'model'},
  ],
};

Future<void> Function(HttpResponse) json(Object? body) => raw(jsonEncode(body));

Future<void> Function(HttpResponse) raw(String body, {int status = 200}) =>
    (response) async {
      response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(body);
      await response.close();
    };

/// A stream with one event for each of [events]: a text as it is, anything else
/// as JSON. The connection ends after it.
Future<void> Function(HttpResponse) eventStream(List<Object?> events) =>
    (response) {
      startEventStream(response);
      return endEventStream(response, events);
    };

/// Every write goes out at once.
void startEventStream(HttpResponse response) => response
  ..headers.contentType = ContentType('text', 'event-stream', charset: 'utf-8')
  ..bufferOutput = false;

Future<void> endEventStream(HttpResponse response, List<Object?> events) {
  events.map(eventOf).forEach(response.write);
  // Golpo hangs up after the last event.
  return response.close().then<void>((_) {}, onError: (Object _) {});
}

String eventOf(Object? event) =>
    'data: ${event is String ? event : jsonEncode(event)}\n\n';

/// A piece of a streamed chat answer.
Map<String, Object?> chatPiece(
  String? content, {
  String? finish,
  Map<String, Object?> more = const {},
}) => {
  'object': 'chat.completion.chunk',
  'choices': [
    {
      'index': 0,
      'delta': {'content': ?content, ...more},
      'finish_reason': finish,
    },
  ],
};

/// The plain connections of one test: which address and port was asked for.
/// Each one is really made to [port] on loopback.
final class PlainConnections {
  PlainConnections(this.port);

  final int port;
  final List<String> made = [];

  /// The sockets that were connected.
  final List<Socket> sockets = [];

  /// Stands in for the address the socket says it is connected to.
  InternetAddress? pretendedRemote;
  final List<PretendingSocket> pretending = [];

  Future<T> run<T>(Future<T> Function() body) => IOOverrides.runZoned(
    body,
    socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) async {
      // An address, never a name: a name would be resolved a second time.
      final address = host as InternetAddress;
      made.add('${address.address}:$port');
      // The root zone has no overrides, or this would call itself.
      final task = await Zone.root.run(
        () => Socket.startConnect(InternetAddress.loopbackIPv4, this.port),
      );
      unawaited(task.socket.then(sockets.add, onError: (Object _) {}));
      final remote = pretendedRemote;
      if (remote == null) return task;
      return ConnectionTask.fromSocket(
        task.socket.then((socket) {
          final pretend = PretendingSocket(socket, remote);
          pretending.add(pretend);
          return pretend;
        }),
        task.cancel,
      );
    },
  );
}

/// A socket that says it is connected to [remoteAddress].
final class PretendingSocket implements Socket {
  PretendingSocket(this._socket, this.remoteAddress);

  final Socket _socket;
  var destroyed = false;

  @override
  final InternetAddress remoteAddress;

  @override
  void destroy() {
    destroyed = true;
    _socket.destroy();
  }

  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw StateError('used although its address is not allowed');
}

/// A server, a resolver and recorded connections, put together.
final class AiServerRig {
  AiServerRig._(this.server) : connections = PlainConnections(server.port);

  static Future<AiServerRig> start() async =>
      AiServerRig._(await FakeAiServer.start());

  final FakeAiServer server;
  final PlainConnections connections;
  final resolver = ScriptedResolver();

  Future<List<String>> models(
    String address, {
    AiServerToken? token,
    AiServerLimits limits = const AiServerLimits(),
    CancelToken? cancel,
  }) => connections.run(
    () => AiServerClient(
      AiServerAddress.parse(address),
      token: token,
      limits: limits,
      resolver: resolver,
    ).models(cancel: cancel),
  );
}

/// Matches an [AiServerException] with [failure].
TypeMatcher<AiServerException> failsWith(
  AiServerFailure failure, {
  int? status,
}) => isA<AiServerException>()
    .having((e) => e.failure, 'failure', failure)
    .having((e) => e.statusCode, 'status', status);
