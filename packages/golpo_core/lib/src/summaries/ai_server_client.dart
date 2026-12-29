/// The client for an AI server that speaks the OpenAI-compatible protocol
/// (add-book-summaries design D1 to D4): `GET {base}/models` and
/// `POST {base}/chat/completions`, and nothing else.
///
/// ## One request
///
/// 1. The host is resolved once. Over plain HTTP **every** address must pass
///    [isHomeNetworkAddress]; one that does not refuses the whole name, and
///    nothing is connected.
/// 2. The connection goes to one of the checked addresses itself, never to the
///    name, so a second DNS answer cannot redirect it. Over plain HTTP the
///    address of the connected socket is checked again before a byte is sent.
/// 3. Over HTTPS the certificate is checked against the typed host with the
///    trusted roots of the platform. There is no way to accept a bad one.
/// 4. The request goes out on exactly that connection: no proxy (neither of
///    the system nor of the environment), no second connection, no reuse.
/// 5. A redirect is an error and is never followed. The answer is limited in
///    size and time, and must be uncompressed JSON.
///
/// The token is sent only to the scheme, host and port it was entered for.
/// Nothing is logged, and an [AiServerException] says what kind of thing went
/// wrong and never quotes the cause.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data' show BytesBuilder;

import '../net/pinned_connect.dart';
import '../net/pinned_tls_socket.dart';
import '../search/cancel_token.dart';
import 'ai_server_address.dart';
import 'ai_server_failure.dart';
import 'ai_server_token.dart';
import 'home_network.dart';
import 'summary_model.dart';

/// Limits of one request.
final class AiServerLimits {
  const AiServerLimits({
    this.connect = const Duration(seconds: 15),
    this.models = const Duration(seconds: 30),
    this.answer = const Duration(minutes: 15),
    this.maxAnswerBytes = 4 * 1024 * 1024,
  });

  /// Lookup, connection and TLS handshake together.
  final Duration connect;

  /// The whole request for the list of models.
  final Duration models;

  /// The whole request for a summary. A slow home server needs minutes for a
  /// chapter, and sends nothing until it is done.
  final Duration answer;

  final int maxAnswerBytes;
}

/// See the library comment. Holds no connection between requests.
final class AiServerClient {
  const AiServerClient(
    this.address, {
    this._token,
    this._limits = const AiServerLimits(),
    this._resolver = const SystemHostResolver(),
    this._connector = const SystemPinnedConnector(),
  });

  final AiServerAddress address;
  final AiServerToken? _token;
  final AiServerLimits _limits;
  final HostResolver _resolver;

  /// Makes the connections for HTTPS.
  final PinnedConnector _connector;

  /// The names of the models the server offers. Fails with an
  /// [AiServerException] only.
  Future<List<String>> models({CancelToken? cancel}) async {
    final answer = await _send('models', null, _limits.models, cancel);
    return switch (answer) {
      // Ollama without a model answers null in place of an empty list.
      {'data': null} when answer.containsKey('data') => const [],
      {'data': final List<Object?> data} => [
        for (final model in data)
          if (model case {'id': final String id} when id.isNotEmpty)
            id
          else
            throw const AiServerException(AiServerFailure.invalidAnswer),
      ],
      _ => throw const AiServerException(AiServerFailure.invalidAnswer),
    };
  }

  /// The model [name] of this server.
  SummaryModel model(String name, {int contextTokens = defaultContextTokens}) =>
      _ServerModel(this, name, contextTokens);

  Future<SummaryAnswer> _answer(
    String model,
    String instruction,
    String text,
    CancelToken? cancel,
  ) async {
    final answer = await _send(
      'chat/completions',
      {
        'model': model,
        'messages': [
          {'role': 'system', 'content': instruction},
          {'role': 'user', 'content': text},
        ],
        'stream': false,
      },
      _limits.answer,
      cancel,
    );
    if (answer
        case {'choices': [{'message': {'content': final String content}}, ...]}
        when content.trim().isNotEmpty) {
      return SummaryAnswer(
        content,
        readTokens: switch (answer) {
          {'usage': {'prompt_tokens': final int tokens}} => tokens,
          _ => null,
        },
      );
    }
    throw const AiServerException(AiServerFailure.invalidAnswer);
  }

  /// One request; a POST when there is a [body].
  Future<Map<String, Object?>> _send(
    String path,
    Map<String, Object?>? body,
    Duration limit,
    CancelToken? cancel,
  ) async {
    if (cancel?.isCancelled ?? false) {
      throw const AiServerException(AiServerFailure.cancelled);
    }
    final run = _Run();
    final timer = Timer(limit, () => run.fail(AiServerFailure.timeout));
    cancel?.onCancel(() => run.fail(AiServerFailure.cancelled));
    try {
      final connecting = Timer(
        _limits.connect,
        () => run.fail(AiServerFailure.timeout),
      );
      final Socket socket;
      try {
        socket = await _connect(run);
      } finally {
        connecting.cancel();
      }
      final bytes = await _exchange(run, socket, address.endpoint(path), body);
      return _decode(bytes);
    } on Object catch (error) {
      // A new exception without the cause, whose text may quote the address or
      // the content. What ended the run wins over the errors it set off.
      throw run.failure ??
          (error is AiServerException
              ? error
              : const AiServerException(AiServerFailure.cannotConnect));
    } finally {
      timer.cancel();
      run.end();
    }
  }

  Future<List<InternetAddress>> _resolve(_Run run) async {
    List<InternetAddress> addresses;
    if (address.isLiteral) {
      addresses = [?InternetAddress.tryParse(address.host)];
    } else {
      try {
        addresses = await run.guard(_resolver.lookup(address.host));
      } on Object {
        addresses = const [];
      }
    }
    if (addresses.isEmpty) {
      throw const AiServerException(AiServerFailure.notFound);
    }
    if (address.isPlainHttp) addresses.forEach(_checkPlain);
    return addresses;
  }

  static void _checkPlain(InternetAddress address) {
    if (!isHomeNetworkAddress(address.rawAddress)) {
      throw const AiServerException(AiServerFailure.needsHttps);
    }
  }

  /// Connects to the first checked address that accepts. Each one gets an
  /// equal share of the time that is left, so that a dead one does not use up
  /// the time of the others.
  Future<Socket> _connect(_Run run) async {
    final addresses = await _resolve(run);
    final spent = Stopwatch()..start();
    for (final (index, target) in addresses.indexed) {
      if (run.failure != null) break;
      final share =
          (_limits.connect - spent.elapsed) ~/ (addresses.length - index);
      if (address.isPlainHttp) {
        final Socket socket;
        try {
          final task = await run.guard(
            Socket.startConnect(target, address.base.port),
          );
          socket = await _connected(
            run,
            task.socket,
            task.cancel,
            run.ownSocket,
            share,
          );
        } on Object {
          continue;
        }
        _checkPlain(socket.remoteAddress);
        return socket;
      }
      final RawSocket raw;
      try {
        final task = _connector.startConnect(target, address.base.port);
        raw = await _connected(
          run,
          task.socket,
          task.cancel,
          run.ownRaw,
          share,
        );
      } on Object {
        continue;
      }
      return _secure(run, raw);
    }
    throw const AiServerException(AiServerFailure.cannotConnect);
  }

  /// The [socket] once it is connected, within [share]. The run owns it from
  /// the start, so one that connects too late is closed.
  static Future<S> _connected<S>(
    _Run run,
    Future<S> socket,
    void Function() cancel,
    void Function(S) own,
    Duration share,
  ) {
    run.own(cancel);
    unawaited(socket.then(own, onError: _ignore));
    return run.guard(
      socket.timeout(
        share,
        onTimeout: () {
          cancel();
          throw TimeoutException(null);
        },
      ),
    );
  }

  Future<Socket> _secure(_Run run, RawSocket raw) async {
    try {
      final handshake = RawSecureSocket.secure(
        raw,
        host: _hostWithoutZone,
        onBadCertificate: (_) => false,
        supportedProtocols: const ['http/1.1'],
      );
      unawaited(handshake.then(run.ownRaw, onError: _ignore));
      final socket = PinnedTlsSocket(await run.guard(handshake));
      run.ownSocket(socket);
      return socket;
    } on Object {
      throw const AiServerException(AiServerFailure.certificate);
    }
  }

  String get _hostWithoutZone => address.host.split('%').first;

  /// Sends the request on [socket] and reads the whole answer.
  Future<List<int>> _exchange(
    _Run run,
    Socket socket,
    Uri url,
    Map<String, Object?>? body,
  ) async {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..autoUncompress = false
      ..userAgent = null;
    run.own(() => client.close(force: true));
    var handedOver = false;
    client.connectionFactory = (_, proxyHost, _) {
      if (handedOver || proxyHost != null) {
        return Future.error(StateError('only the checked connection is used'));
      }
      handedOver = true;
      return Future.value(
        ConnectionTask.fromSocket(Future.value(socket), socket.destroy),
      );
    };

    final request = await run.guard(
      client.openUrl(body == null ? 'GET' : 'POST', url),
    );
    request.done.ignore();
    request
      ..followRedirects = false
      ..persistentConnection = false;
    final host = _hostWithoutZone;
    final port = url.hasPort ? ':${url.port}' : '';
    request.headers
      ..set(
        HttpHeaders.hostHeader,
        host.contains(':') ? '[$host]$port' : '$host$port',
      )
      ..set(HttpHeaders.acceptHeader, 'application/json')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    final authorization = _token?.headerFor(address);
    if (authorization != null) {
      request.headers.set(HttpHeaders.authorizationHeader, authorization);
    }
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      request
        ..headers.set(HttpHeaders.contentTypeHeader, 'application/json')
        ..contentLength = bytes.length
        ..add(bytes);
    }

    final response = await run.guard(request.close());
    _checkHead(response);
    final answer = BytesBuilder(copy: false);
    final read = Completer<void>();
    final subscription = response.listen(
      (chunk) {
        answer.add(chunk);
        if (answer.length > _limits.maxAnswerBytes) {
          run.fail(AiServerFailure.tooLarge);
        }
      },
      onError: read.completeError,
      onDone: read.complete,
      cancelOnError: true,
    );
    run.own(() => subscription.cancel().ignore());
    await run.guard(read.future);
    return answer.takeBytes();
  }

  void _checkHead(HttpClientResponse response) {
    final status = response.statusCode;
    if (status != HttpStatus.ok) {
      throw AiServerException(switch (status) {
        HttpStatus.unauthorized ||
        HttpStatus.forbidden => AiServerFailure.tokenRefused,
        >= 300 && < 400 => AiServerFailure.redirected,
        _ => AiServerFailure.refused,
      }, statusCode: status);
    }
    if (response.contentLength > _limits.maxAnswerBytes) {
      throw const AiServerException(AiServerFailure.tooLarge);
    }
    final encodings = response.headers[HttpHeaders.contentEncodingHeader];
    if (encodings != null &&
        encodings.any((e) => e.trim().toLowerCase() != 'identity')) {
      throw const AiServerException(AiServerFailure.invalidAnswer);
    }
  }

  static Map<String, Object?> _decode(List<int> bytes) {
    try {
      if (jsonDecode(utf8.decode(bytes)) case final Map<String, Object?> json) {
        return json;
      }
    } on FormatException {
      // Its text quotes the answer, so it stops here.
    }
    throw const AiServerException(AiServerFailure.invalidAnswer);
  }
}

final class _ServerModel implements SummaryModel {
  const _ServerModel(this._client, this.name, this.contextTokens);

  final AiServerClient _client;

  @override
  final String name;

  @override
  final int contextTokens;

  @override
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  }) => _client._answer(name, instruction, text, cancel);
}

void _ignore(Object _) {}

/// What one request holds, and how it ends early. Ending it destroys every
/// socket, also one that connects only afterwards.
final class _Run {
  _Run() {
    _failed.future.ignore();
  }

  final _failed = Completer<Never>();
  final _held = <void Function()>[];
  var _over = false;

  /// Why the run was ended early, or null.
  AiServerException? failure;

  void own(void Function() dispose) {
    if (_over) {
      _dispose(dispose);
    } else {
      _held.add(dispose);
    }
  }

  void ownSocket(Socket socket) => own(socket.destroy);

  void ownRaw(RawSocket socket) => own(() => socket.close().ignore());

  /// Ends the run: every [guard]ed step fails with [reason] at once.
  void fail(AiServerFailure reason) {
    if (_over) return;
    final error = failure = AiServerException(reason);
    _failed.completeError(error);
    end();
  }

  void end() {
    if (_over) return;
    _over = true;
    _held.reversed.forEach(_dispose);
    _held.clear();
  }

  /// [work], or the failure that ends the run first.
  Future<T> guard<T>(Future<T> work) =>
      Future.any(<Future<T>>[work, _failed.future]);

  static void _dispose(void Function() dispose) {
    try {
      dispose();
    } on Object {
      // A socket that is already gone throws; there is nothing left to free.
    }
  }
}
