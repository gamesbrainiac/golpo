/// The client for an AI server that speaks the OpenAI-compatible protocol
/// (add-book-summaries design D1 to D4): `GET {base}/models` and
/// `POST {base}/chat/completions`, and nothing else. At the address of a
/// company with a protocol of its own it speaks that one, over the same
/// connection and under the same rules (task 5.2, `anthropic_messages.dart`).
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
///    size and time, and must be uncompressed JSON or a stream of it.
///
/// The token is sent only to the scheme, host and port it was entered for, and
/// book text only with an [AiServerConsent] for them. The list of models needs
/// no consent: the user has just typed the address and tests the connection,
/// and no book text goes out.
///
/// ## Thinking
///
/// A question goes out with `reasoning_effort: "none"` (design D19). When the
/// server answers it with status 400 (a server of the user's own also with 422
/// or 501), and only then, it is asked once more without the field. That is a whole new request: the address is resolved and
/// checked again, and the token and the consent are the same ones. When it
/// succeeds, [ReasoningRefusals] keeps the address and the model.
///
/// ## Streaming
///
/// The answer to a question is asked for as a stream (design D24), so that a
/// connection that broke without a word is noticed; the summary is handed out
/// only when it is whole. A server that sends one JSON object all the same is
/// understood. A server of the user's own that answers 400, 422 or 501 is asked
/// without `reasoning_effort` and a last time without the stream, and
/// [ReasoningRefusals] keeps that too. No company is: the documentation of each
/// one has streams.
///
/// Nothing is logged, and an [AiServerException] says what kind of thing went
/// wrong and never quotes the cause.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder, Uint8List;

import '../net/pinned_connect.dart';
import '../net/pinned_tls_socket.dart';
import '../net/tcp_keep_alive.dart';
import '../search/cancel_token.dart';
import 'ai_answer_stream.dart';
import 'ai_company.dart';
import 'ai_server_address.dart';
import 'ai_server_consent.dart';
import 'ai_server_failure.dart';
import 'ai_server_token.dart';
import 'anthropic_messages.dart';
import 'home_network.dart';
import 'summary_model.dart';
import 'token_estimate.dart';

/// Limits of one request.
final class AiServerLimits {
  const AiServerLimits({
    this.connect = const Duration(seconds: 15),
    this.models = const Duration(seconds: 30),
    this.answer = const Duration(minutes: 15),
    this.forEachToken = const Duration(milliseconds: 10),
    this.longestAnswer = const Duration(hours: 3),
    this.companySilence = const Duration(minutes: 10),
    this.silence = const Duration(minutes: 5),
    this.afterAnswer = const Duration(seconds: 5),
    this.maxAnswerBytes = 4 * 1024 * 1024,
    this.maxStreamBytes = 64 * 1024 * 1024,
    this.maxEventBytes = 1024 * 1024,
  });

  /// Lookup, connection and TLS handshake together.
  final Duration connect;

  /// The whole request for the list of models.
  final Duration models;

  /// The whole request for a summary of a short text. A slow home server needs
  /// minutes for a chapter.
  final Duration answer;

  /// Added to [answer] for each token of the text that is sent (design D21). A
  /// home server reads a few hundred tokens a second, and fewer the longer the
  /// text is; this allows for 100.
  final Duration forEachToken;

  /// The end, however long the text is: a million tokens at 100 a second.
  final Duration longestAnswer;

  /// How long a company may send nothing at all before its answer begins. A
  /// server of the user's own has the time of the whole request for that: it
  /// says nothing while it loads a model or reads a long text (design D24).
  final Duration companySilence;

  /// How long a server may send nothing at all once its answer has begun.
  final Duration silence;

  /// The time for a request whose text has [tokens].
  Duration answerFor(int tokens) {
    final time = answer + forEachToken * tokens;
    return time > longestAnswer ? longestAnswer : time;
  }

  /// How long to wait, after the model said why it ended, for the count of what
  /// it read and for the end of the stream. The answer is whole by then.
  final Duration afterAnswer;

  /// For an answer in one piece, and for the text put together from a stream.
  final int maxAnswerBytes;

  /// For everything that arrives in a stream, most of it wrapping and thinking,
  /// of which nothing is kept: 131,072 tokens, as many as the largest models
  /// write in one answer, with 512 bytes for each (design D24).
  final int maxStreamBytes;

  /// For one event of a stream and for one line of it, which are held until they
  /// end.
  final int maxEventBytes;
}

/// The models, each at its address, for which the server refused the field
/// `reasoning_effort`, or a stream, until the app ends:
/// after a restart one refused request finds it out again. Also what Anthropic
/// said about its models, which is asked for once.
final class ReasoningRefusals {
  /// An empty memory of its own, for a test.
  ReasoningRefusals();

  /// The one that every client uses.
  static final shared = ReasoningRefusals();

  final _models = <(AiServerAddress, String)>{};
  final _streams = <(AiServerAddress, String)>{};
  final _anthropic = <(AiServerAddress, String), AnthropicModel>{};
}

/// See the library comment. Holds no connection between requests.
final class AiServerClient {
  const AiServerClient(
    this.address, {
    this._token,
    this._limits = const AiServerLimits(),
    this._resolver = const SystemHostResolver(),
    this._connector = const SystemPinnedConnector(),
    this._refusals,
    this._protocol,
  });

  final AiServerAddress address;
  final AiServerToken? _token;
  final AiServerLimits _limits;
  final HostResolver _resolver;

  /// Makes the connections for HTTPS.
  final PinnedConnector _connector;

  /// [ReasoningRefusals.shared] when null.
  final ReasoningRefusals? _refusals;

  /// The protocol of the company at [address] when null. Only a test, whose
  /// server is on loopback, gives another.
  final AiCompanyProtocol? _protocol;

  bool get _isAnthropic =>
      (_protocol ?? AiCompany.forAddress(address)?.protocol) ==
      AiCompanyProtocol.anthropicMessages;

  bool get _isCompany => _isAnthropic || AiCompany.forAddress(address) != null;

  /// The names of the models the server offers. Needs no consent, because it
  /// sends no book text. Fails with an [AiServerException] only.
  ///
  /// The names are shown to the user, so one that is empty, very long or has
  /// invisible characters is left out, and so is what exceeds [_maxModels].
  Future<List<String>> models({CancelToken? cancel}) async {
    if (_isAnthropic) return _anthropicModels(cancel);
    final answer = await _send('models', null, _limits.models, cancel);
    return _names(answer).take(_maxModels).toList();
  }

  /// All pages of the list, which together have the time of one request.
  Future<List<String>> _anthropicModels(CancelToken? cancel) async {
    final spent = Stopwatch()..start();
    final names = <String>[];
    String? after;
    for (var page = 0; page < _maxPages; page++) {
      final left = _limits.models - spent.elapsed;
      final answer = await _send(
        'models',
        null,
        left,
        cancel,
        query: {'limit': '$anthropicModelsPerPage', 'after_id': ?after},
      );
      names.addAll(_names(answer));
      if (answer['has_more'] != true || names.length >= _maxModels) break;
      final last = answer['last_id'];
      if (last is! String || !_isModelName(last) || last == after) {
        throw const AiServerException(AiServerFailure.invalidAnswer);
      }
      after = last;
    }
    return names.take(_maxModels).toList();
  }

  static Iterable<String> _names(Map<String, Object?> answer) =>
      switch (answer) {
        // Ollama without a model answers null in place of an empty list.
        {'data': null} when answer.containsKey('data') => const [],
        {'data': final List<Object?> data} =>
          data
              .map(
                (model) => switch (model) {
                  {'id': final String id} => id,
                  _ => throw const AiServerException(
                    AiServerFailure.invalidAnswer,
                  ),
                },
              )
              .where(_isModelName),
        _ => throw const AiServerException(AiServerFailure.invalidAnswer),
      };

  /// The model [name] of this server, to which book text can be sent. Fails
  /// with [AiServerFailure.noConsent] when the user agreed to another scheme,
  /// host or port.
  SummaryModel model(
    String name, {
    required AiServerConsent consent,
    int contextTokens = defaultContextTokens,
  }) {
    if (!consent.covers(address)) {
      throw const AiServerException(AiServerFailure.noConsent);
    }
    return _ServerModel(this, name, contextTokens);
  }

  Future<SummaryAnswer> _answer(
    String model,
    String instruction,
    String text,
    CancelToken? cancel,
  ) async {
    final limit = _limits.answerFor((await estimateLongText(text)).most);
    if (_isAnthropic) {
      return _anthropicAnswer(model, instruction, text, limit, cancel);
    }
    final answer = await _ask(model, limit, {
      'model': model,
      'messages': [
        {'role': 'system', 'content': instruction},
        {'role': 'user', 'content': text},
      ],
    }, cancel);
    switch (answer) {
      case {'choices': [{'finish_reason': 'length'}, ...]}:
        throw const AiServerException(AiServerFailure.answerCutOff);
      case {'choices': [{'finish_reason': 'content_filter'}, ...]}:
        throw const AiServerException(AiServerFailure.refused);
      case {'choices': [{'message': {'content': final String content}}, ...]}:
        return _spoken(content, switch (answer) {
          {'usage': {'prompt_tokens': final int tokens}} => tokens,
          _ => null,
        });
    }
    throw const AiServerException(AiServerFailure.invalidAnswer);
  }

  static SummaryAnswer _spoken(String content, int? readTokens) {
    final spoken = _withoutThinking(content);
    if (spoken.isEmpty) {
      throw const AiServerException(AiServerFailure.invalidAnswer);
    }
    return SummaryAnswer(spoken, readTokens: readTokens);
  }

  /// Looks [model] up once, without book text, and then asks it. Both requests
  /// together have the time of one, and the text goes out once at most.
  Future<SummaryAnswer> _anthropicAnswer(
    String model,
    String instruction,
    String text,
    Duration limit,
    CancelToken? cancel,
  ) async {
    final known = (_refusals ?? ReasoningRefusals.shared)._anthropic;
    final spent = Stopwatch()..start();
    final traits = known[(address, model)] ??= AnthropicModel.read(
      await _send(
        // The user can type any name, so it stays one part of the path.
        'models/${Uri.encodeComponent(model)}',
        null,
        _limits.models,
        cancel,
      ),
    );
    final answer = await _send(
      'messages',
      traits.request(model: model, instruction: instruction, text: text),
      limit - spent.elapsed,
      cancel,
      stream: AnthropicAnswerStream(
        maxAnswerBytes: _limits.maxAnswerBytes,
        maxEventBytes: _limits.maxEventBytes,
      ),
    );
    final read = readAnthropicAnswer(answer);
    return _spoken(read.text, read.readTokens);
  }

  /// Sends the question [body]; see "Thinking" and "Streaming" in the library
  /// comment. All requests together have the time of one.
  Future<Map<String, Object?>> _ask(
    String model,
    Duration limit,
    Map<String, Object?> body,
    CancelToken? cancel,
  ) async {
    final memory = _refusals ?? ReasoningRefusals.shared;
    final key = (address, model);
    final spent = Stopwatch()..start();
    var isThinkingOff = !memory._models.contains(key);
    var isStreamed = !memory._streams.contains(key);
    // Where to note that the field left out last was the one refused.
    Set<(AiServerAddress, String)>? refusing;
    while (true) {
      final stream = isStreamed
          ? ChatAnswerStream(
              maxAnswerBytes: _limits.maxAnswerBytes,
              maxEventBytes: _limits.maxEventBytes,
            )
          : null;
      try {
        final answer = await _send(
          'chat/completions',
          {
            ...body,
            'stream': isStreamed,
            // Without it a stream does not say how much was read (D7).
            if (isStreamed) 'stream_options': {'include_usage': true},
            if (isThinkingOff) 'reasoning_effort': 'none',
          },
          limit - spent.elapsed,
          cancel,
          stream: stream,
        );
        refusing?.add(key);
        return answer;
      } on AiServerException catch (e) {
        // In the middle of a stream it is no refusal of a field.
        if (stream?.hasEvents ?? false) rethrow;
        if (!_mayRefuseField(e.statusCode)) rethrow;
        if (isThinkingOff) {
          isThinkingOff = false;
          refusing = memory._models;
        } else if (isStreamed && !_isCompany) {
          isStreamed = false;
          refusing = memory._streams;
        } else {
          rethrow;
        }
      }
    }
  }

  /// Whether an answer with [status] can mean that the server does not know a
  /// field or cannot stream. A company says so with 400. Not 500: it can also
  /// mean that the model ran out of memory.
  bool _mayRefuseField(int? status) => switch (status) {
    HttpStatus.badRequest => true,
    HttpStatus.unprocessableEntity || HttpStatus.notImplemented => !_isCompany,
    _ => false,
  };

  /// One request; a POST when there is a [body]. With a [stream] the answer may
  /// come as one, and is returned when it is whole.
  Future<Map<String, Object?>> _send(
    String path,
    Map<String, Object?>? body,
    Duration limit,
    CancelToken? cancel, {
    Map<String, String>? query,
    AiAnswerStream? stream,
  }) async {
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
      final url = address.endpoint(path).replace(queryParameters: query);
      return await _exchange(run, socket, url, body, stream);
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
          final starting = Socket.startConnect(target, address.base.port);
          // Also when the run ends before there is a task to cancel.
          unawaited(
            starting.then(
              (task) => _hold(run, task.socket, task.cancel, run.ownSocket),
              onError: _ignore,
            ),
          );
          final task = await run.guard(starting);
          socket = await _connected(run, task.socket, task.cancel, share);
        } on Object {
          continue;
        }
        _checkPlain(socket.remoteAddress);
        keepTcpAlive(socket.setRawOption);
        return socket;
      }
      final RawSocket raw;
      try {
        final task = _connector.startConnect(target, address.base.port);
        _hold(run, task.socket, task.cancel, run.ownRaw);
        raw = await _connected(run, task.socket, task.cancel, share);
      } on Object {
        continue;
      }
      keepTcpAlive(raw.setRawOption);
      return _secure(run, raw);
    }
    throw const AiServerException(AiServerFailure.cannotConnect);
  }

  /// Makes [run] own a connection from the start, so that one that is made
  /// too late is stopped or closed.
  static void _hold<S>(
    _Run run,
    Future<S> socket,
    void Function() cancel,
    void Function(S) own,
  ) {
    unawaited(socket.then(own, onError: _ignore));
    run.own(cancel);
  }

  /// The [socket] once it is connected, within [share].
  static Future<S> _connected<S>(
    _Run run,
    Future<S> socket,
    void Function() cancel,
    Duration share,
  ) {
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
  Future<Map<String, Object?>> _exchange(
    _Run run,
    Socket socket,
    Uri url,
    Map<String, Object?>? body,
    AiAnswerStream? stream,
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
      ..set(
        HttpHeaders.acceptHeader,
        stream == null
            ? 'application/json'
            : 'text/event-stream, application/json',
      )
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    final authorization = _token?.headerFor(address);
    if (authorization != null) {
      request.headers.set(HttpHeaders.authorizationHeader, authorization);
    }
    if (_isAnthropic) {
      request.headers.set('anthropic-version', anthropicVersion);
    }
    if (body != null) {
      final bytes = await run.guard(_encode(body));
      request
        ..headers.set(HttpHeaders.contentTypeHeader, 'application/json')
        ..contentLength = bytes.length
        ..add(bytes);
    }

    // From here on, so that waiting for the head counts as silence too.
    final quiet = _Quiet(() => run.fail(AiServerFailure.timeout));
    run.own(quiet.stop);
    if (stream != null && _isCompany) quiet.allow(_limits.companySilence);

    final response = await run.guard(request.close());
    final most = stream == null
        ? _limits.maxAnswerBytes
        : _limits.maxStreamBytes;
    _checkHead(response, most);
    quiet.heard();
    final plain = BytesBuilder(copy: false);
    var length = 0;
    final read = Completer<void>();
    final ending = _Quiet(() {
      if (!read.isCompleted) read.complete();
    });
    run.own(ending.stop);
    var isEnding = false;
    final subscription = response.listen(
      (chunk) {
        if (read.isCompleted) return;
        length += chunk.length;
        if (length > most) {
          return run.fail(AiServerFailure.tooLarge);
        }
        quiet.heard();
        if (stream == null) return plain.add(chunk);
        final before = stream.pieces;
        try {
          stream.add(chunk);
        } on Object catch (e) {
          return read.completeError(e);
        }
        if (stream.isOver) return read.complete();
        if (stream.isComplete) {
          // Only the count of what was read can still come. Not [quiet.heard]:
          // a sign of life does not make this wait longer. New words do, because
          // some servers give a reason with every piece.
          if (!isEnding || stream.pieces > before) {
            ending.allow(_limits.afterAnswer);
          }
          isEnding = true;
        } else if (stream.hasBegun && before == 0) {
          quiet.allow(_limits.silence);
        }
      },
      onError: (Object error) {
        if (read.isCompleted) return;
        if (isEnding) return read.complete();
        read.completeError(error);
      },
      onDone: () {
        if (!read.isCompleted) read.complete();
      },
      cancelOnError: true,
    );
    run.own(() => subscription.cancel().ignore());
    await run.guard(read.future);
    return stream?.end() ?? decodeAiAnswer(plain.takeBytes());
  }

  /// [body] as JSON. A long text is encoded in an isolate, which gets it and
  /// hands the bytes back without a copy, so that the screen is not held up.
  static Future<Uint8List> _encode(Map<String, Object?> body) async {
    Uint8List encode() => utf8.encode(jsonEncode(body));
    return _length(body) < _longBody ? encode() : Isolate.run(encode);
  }

  static int _length(Object? json) => switch (json) {
    final String text => text.length,
    final List<Object?> list => list.fold(0, (sum, v) => sum + _length(v)),
    final Map<String, Object?> map => _length([...map.values]),
    _ => 0,
  };

  /// [most] is the limit for its bytes.
  static void _checkHead(HttpClientResponse response, int most) {
    final status = response.statusCode;
    if (status != HttpStatus.ok) {
      throw AiServerException.ofStatus(status);
    }
    if (response.contentLength > most) {
      throw const AiServerException(AiServerFailure.tooLarge);
    }
    final encodings = response.headers[HttpHeaders.contentEncodingHeader];
    if (encodings != null &&
        encodings.any((e) => e.trim().toLowerCase() != 'identity')) {
      throw const AiServerException(AiServerFailure.invalidAnswer);
    }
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

/// Characters that take a phone a few milliseconds to encode.
const _longBody = 200000;

const _maxModels = 1000;
const _maxPages = 10;
const _maxModelName = 200;

/// Control and format characters (among them those that turn the direction of
/// text or are invisible), line separators and broken surrogates.
final _oddCharacter = RegExp(
  r'[\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]',
  unicode: true,
);

bool _isModelName(String id) =>
    id.trim().isNotEmpty &&
    id.length <= _maxModelName &&
    !_oddCharacter.hasMatch(id);

final _thinkingTag = RegExp(
  '<(/?)(?:think|thinking|thought|reasoning)>',
  caseSensitive: false,
);

/// [content] after the thinking that some models write in front of it between
/// tags. The first tag can be missing, because some servers cut it off. Empty
/// when the thinking does not end.
String _withoutThinking(String content) {
  final tag = _thinkingTag.allMatches(content).lastOrNull;
  if (tag == null) return content.trim();
  return tag[1]!.isEmpty ? '' : content.substring(tag.end).trim();
}

void _ignore(Object _) {}

/// Does something after a time without a byte. It counts in ten short steps and
/// not with one long timer: when the system has stopped the app for a while,
/// that is one step, and an answer that arrived meanwhile is still read.
final class _Quiet {
  _Quiet(this._end);

  static const _steps = 10;

  final void Function() _end;
  Timer? _timer;
  var _passed = 0;

  /// Begins to count, up to [limit] and at most one step more.
  void allow(Duration limit) {
    stop();
    _passed = 0;
    _next(limit ~/ _steps);
  }

  void _next(Duration step) => _timer = Timer(
    step,
    // One more, because the last byte came in the middle of a step.
    () => ++_passed > _steps ? _end() : _next(step),
  );

  void heard() => _passed = 0;

  void stop() => _timer?.cancel();
}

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
