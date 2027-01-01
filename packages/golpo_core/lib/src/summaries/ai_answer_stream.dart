/// Puts an answer together that arrives as a stream of server-sent events
/// (add-book-summaries design D24). Only data: the bytes come from
/// `AiServerClient`, which holds the limits of size and time.
///
/// Read on 2027-01-01:
///
/// * The form of the stream: lines end with CR LF, LF or CR; a line that begins
///   with a colon is a comment; the `data` lines of an event are joined; a blank
///   line ends the event, and one without it at the end counts for nothing.
///   https://html.spec.whatwg.org/multipage/server-sent-events.html
/// * OpenAI: chunks with `choices[].delta.content`, a `finish_reason` in the
///   last one with a choice, with `stream_options.include_usage` one more chunk
///   with `usage` and no choice, then `data: [DONE]`.
///   https://developers.openai.com/api/reference/resources/chat
/// * Groq documents the same `stream`, `stream_options` and `[DONE]`; Gemini
///   shows `stream` and `include_usage` in its examples and says nothing about
///   `[DONE]` or `finish_reason`.
///   https://console.groq.com/docs/api-reference
///   https://aistudio.google.com/docs/openai
/// * Ollama takes both fields, sends nothing, not even the head, before the
///   first word, and an error in the middle as `data: {"error": ...}` followed
///   by `[DONE]`.
///   https://github.com/ollama/ollama/blob/main/middleware/openai.go
/// * LM Studio takes `stream_options` since 0.3.18; llama.cpp sends a comment
///   every 30 seconds while it is silent.
///   https://lmstudio.ai/docs/developer/api-changelog
///   https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md
///
/// Nothing of a stream is handed out before its end, and no exception quotes
/// it.
library;

import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'ai_server_failure.dart';

/// One answer while it arrives. A server that was asked for a stream may also
/// send one JSON object, which is told apart by its first character, because
/// the content type of such servers is not to be relied on.
abstract base class AiAnswerStream {
  AiAnswerStream({required this._maxAnswerBytes, required this._maxEventBytes});

  /// For the text put together, and for an answer in one piece.
  final int _maxAnswerBytes;

  /// For one event, and for one line.
  final int _maxEventBytes;

  /// The answer so far. The only part of a stream that is kept.
  final _content = StringBuffer();
  var _contentBytes = 0;

  /// The bytes of a plain answer, or of a line that has not ended.
  final _bytes = BytesBuilder(copy: false);
  final _data = StringBuffer();
  var _kind = _Kind.unknown;
  var _hasData = false;

  /// Whether the event that is being read is called an error.
  var _isError = false;

  /// Whether an event was read, so that it is a stream.
  bool get hasEvents => _hasEvents;
  var _hasEvents = false;
  var _endedWithCr = false;

  /// Whether the server said that nothing follows. The rest is not read.
  bool get isOver => _isOver;
  var _isOver = false;

  /// Whether a piece of the answer itself has come, or of the thinking before
  /// it, and not only a sign of life.
  bool get hasBegun => _pieces > 0;

  /// How many of those pieces have come.
  int get pieces => _pieces;
  var _pieces = 0;

  /// Whether the answer came to its end.
  bool get isComplete;

  /// What was put together, in the form of an answer that is not streamed.
  Map<String, Object?> get answer;

  /// Reads the [event] of the protocol.
  void read(Map<String, Object?> event);

  /// Whether [data], which need not be JSON, ends the stream.
  bool isEndMark(String data) => false;

  String get content => _content.toString();

  /// Adds [text] to the answer.
  void write(String text) {
    _contentBytes += utf8.encode(text).length;
    if (_contentBytes > _maxAnswerBytes) throw _tooLarge;
    _content.write(text);
  }

  void noteBegun() => _pieces++;

  void noteOver() => _isOver = true;

  /// Takes the next bytes. Fails with an [AiServerException] when they are not
  /// a stream of this protocol, or when the server reports an error in it.
  void add(List<int> chunk) {
    if (_kind == _Kind.unknown) {
      final first = chunk.where((byte) => !_isBlank(byte)).firstOrNull;
      _hold(chunk, _maxEventBytes);
      if (first == null) return;
      _kind = first == 0x7B || first == 0x5B ? _Kind.plain : _Kind.events;
      if (_kind == _Kind.events) _addLines(_bytes.takeBytes());
    } else if (_kind == _Kind.plain) {
      _hold(chunk, _maxAnswerBytes);
    } else {
      _addLines(chunk);
    }
  }

  void _hold(List<int> bytes, int most) {
    if (_bytes.length + _data.length + bytes.length > most) throw _tooLarge;
    _bytes.add(bytes);
  }

  void _addLines(List<int> chunk) {
    var start = 0;
    for (var i = 0; i < chunk.length && !_isOver; i++) {
      final byte = chunk[i];
      final isSecondOfTwo = byte == 0x0A && _endedWithCr;
      _endedWithCr = byte == 0x0D;
      if (byte != 0x0A && byte != 0x0D) continue;
      if (!isSecondOfTwo) {
        _hold(chunk.sublist(start, i), _maxEventBytes);
        // Whole lines, so a character cut in two by the network is whole.
        _readLine(_text(_bytes.takeBytes()));
      }
      start = i + 1;
    }
    if (!_isOver) _hold(chunk.sublist(start), _maxEventBytes);
  }

  void _readLine(String line) {
    if (line.isEmpty) return _endEvent();
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    if (field == 'event') {
      _isError = colon >= 0 && line.substring(colon + 1).trim() == 'error';
    }
    // Comments begin with the colon. Other names and fields say nothing that
    // the data does not say.
    if (field != 'data') return;
    if (_hasData) _data.write('\n');
    _hasData = true;
    if (colon < 0) return;
    final hasSpace = line.startsWith(' ', colon + 1);
    _data.write(line.substring(colon + (hasSpace ? 2 : 1)));
  }

  void _endEvent() {
    final data = _data.toString().trim();
    _data.clear();
    _hasData = false;
    final isError = _isError;
    _isError = false;
    if (isError) throw _errorInStream(_errorIn(data));
    if (data.isEmpty) return;
    if (isEndMark(data)) return noteOver();
    final event = _object(data);
    _hasEvents = true;
    if (event['error'] case final error?) throw _errorInStream(error);
    if (event['object'] == 'error' || event['type'] == 'error') {
      throw _errorInStream(event);
    }
    read(event);
  }

  /// The whole answer, after the last byte. One that did not come to its end is
  /// an [AiServerException].
  Map<String, Object?> end() {
    if (_kind != _Kind.events) return decodeAiAnswer(_bytes.takeBytes());
    if (isComplete) return answer;
    throw AiServerException(
      _hasEvents && !_isOver
          // It broke off, as a connection does.
          ? AiServerFailure.cannotConnect
          : AiServerFailure.invalidAnswer,
    );
  }
}

const _tooLarge = AiServerException(AiServerFailure.tooLarge);

enum _Kind { unknown, plain, events }

/// White space, and the bytes of a mark for the byte order.
bool _isBlank(int byte) => const {
  0x20, 0x09, 0x0A, 0x0D, //
  0xEF, 0xBB, 0xBF,
}.contains(byte);

/// An answer that is one JSON object.
Map<String, Object?> decodeAiAnswer(List<int> bytes) => _object(_text(bytes));

Map<String, Object?> _object(String text) {
  try {
    if (jsonDecode(text) case final Map<String, Object?> json) return json;
  } on FormatException {
    // Its text quotes the answer, so it stops here.
  }
  throw const AiServerException(AiServerFailure.invalidAnswer);
}

String _text(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    throw const AiServerException(AiServerFailure.invalidAnswer);
  }
}

/// What the [data] of an event called `error` says about it: it may hold the
/// error, be it, or be no JSON at all.
Object _errorIn(String data) {
  try {
    final event = _object(data);
    return event['error'] ?? event;
  } on AiServerException {
    return data;
  }
}

/// The names of limits and of missing credit: `rate_limit_error` and
/// `billing_error` of Anthropic, `rate_limit_exceeded` and `insufficient_quota`
/// of OpenAI.
final _limit = RegExp('rate_limit|billing|quota');

/// [error] came after the status 200. It gets the status that it has outside a
/// stream: the one in its `code`, or else a limit or trouble of the server, as
/// its names say.
AiServerException _errorInStream(Object error) {
  if (error case {'code': final Object code}) {
    final status = int.tryParse('$code');
    if (status != null && status >= 400 && status < 600) {
      return AiServerException.ofStatus(status);
    }
  }
  final isLimit =
      error is Map<String, Object?> &&
      [
        error['type'],
        error['code'],
      ].any((n) => n is String && _limit.hasMatch(n));
  return AiServerException.ofStatus(isLimit ? 429 : 500);
}

/// A stream of `POST {base}/chat/completions`.
final class ChatAnswerStream extends AiAnswerStream {
  ChatAnswerStream({
    required super.maxAnswerBytes,
    required super.maxEventBytes,
  });

  String? _finish;
  Map<String, Object?>? _usage;

  /// The reason that the model stopped is the end of its answer. Some servers
  /// give none, and then `[DONE]` after words is; after an error, which also
  /// ends with it, nothing is read any more.
  @override
  bool get isComplete => _finish != null || isOver && _contentBytes > 0;

  @override
  bool isEndMark(String data) => data == '[DONE]';

  @override
  void read(Map<String, Object?> event) {
    if (event['usage'] case final Map<String, Object?> usage) _usage = usage;
    final choices = event['choices'];
    if (choices is! List<Object?>) return;
    for (final choice in choices) {
      if (choice is! Map<String, Object?> || (choice['index'] ?? 0) != 0) {
        continue;
      }
      if (choice['delta'] case final Map<String, Object?> delta) {
        if (delta['content'] case final String text when text.isNotEmpty) {
          write(text);
          noteBegun();
        }
        // Names that servers give the thinking. The first chunk often has only
        // the role, and comes long before the first word. It is not kept.
        for (final name in const ['reasoning', 'reasoning_content']) {
          if (delta[name] case final String text when text.isNotEmpty) {
            noteBegun();
          }
        }
      }
      // The first one counts, so that nothing later hides that it was cut off.
      if (choice['finish_reason'] case final String why when why.isNotEmpty) {
        _finish ??= why;
      }
    }
  }

  @override
  Map<String, Object?> get answer => {
    'choices': [
      {
        'message': {'content': content},
        'finish_reason': _finish,
      },
    ],
    'usage': _usage,
  };
}
