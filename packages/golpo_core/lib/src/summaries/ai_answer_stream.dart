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
///   by `[DONE]`: so `[DONE]` alone does not say that an answer is whole.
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
  /// The bytes of a plain answer, or of a line that has not ended.
  final _bytes = BytesBuilder(copy: false);
  final _data = StringBuffer();
  var _kind = _Kind.unknown;
  var _hasData = false;
  var _hasEvents = false;
  var _endedWithCr = false;

  /// Whether the server said that nothing follows. The rest is not read.
  bool get isOver => _isOver;
  var _isOver = false;

  /// Whether a piece of the answer itself has come, or of the thinking before
  /// it, and not only a sign of life.
  bool get hasBegun => _hasBegun;
  var _hasBegun = false;

  /// Whether the model said that, and why, its answer ended.
  bool get isComplete;

  /// What was put together, in the form of an answer that is not streamed.
  Map<String, Object?> get answer;

  /// Reads the [event] of the protocol.
  void read(Map<String, Object?> event);

  void noteBegun() => _hasBegun = true;

  void noteOver() => _isOver = true;

  /// Takes the next bytes. Fails with an [AiServerException] when they are not
  /// a stream of this protocol, or when the server reports an error in it.
  void add(List<int> chunk) {
    if (_kind == _Kind.unknown) {
      final first = chunk.where((byte) => !_isBlank(byte)).firstOrNull;
      _bytes.add(chunk);
      if (first == null) return;
      _kind = first == 0x7B || first == 0x5B ? _Kind.plain : _Kind.events;
      if (_kind == _Kind.events) _addLines(_bytes.takeBytes());
    } else if (_kind == _Kind.plain) {
      _bytes.add(chunk);
    } else {
      _addLines(chunk);
    }
  }

  void _addLines(List<int> chunk) {
    var start = 0;
    for (var i = 0; i < chunk.length && !_isOver; i++) {
      final byte = chunk[i];
      final isSecondOfTwo = byte == 0x0A && _endedWithCr;
      _endedWithCr = byte == 0x0D;
      if (byte != 0x0A && byte != 0x0D) continue;
      if (!isSecondOfTwo) {
        _bytes.add(chunk.sublist(start, i));
        // Whole lines, so a character cut in two by the network is whole.
        _readLine(_text(_bytes.takeBytes()));
      }
      start = i + 1;
    }
    if (!_isOver) _bytes.add(chunk.sublist(start));
  }

  void _readLine(String line) {
    if (line.isEmpty) return _endEvent();
    final colon = line.indexOf(':');
    // Comments begin with the colon. Other fields than the data say nothing
    // that the data does not say.
    if ((colon < 0 ? line : line.substring(0, colon)) != 'data') return;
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
    if (data.isEmpty) return;
    if (data == '[DONE]') return noteOver();
    final event = _object(data);
    _hasEvents = true;
    if (event['error'] case final error?) throw _errorInStream(error);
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

/// The names of limits and of missing credit: `rate_limit_error` and
/// `billing_error` of Anthropic, `rate_limit_exceeded` and `insufficient_quota`
/// of OpenAI.
final _limit = RegExp('rate_limit|billing|quota');

/// [error] came after the status 200. It gets the status that it has outside a
/// stream, as near as the advice for the user needs it: a limit, or trouble of
/// the server. Never 400, which would send the text again.
AiServerException _errorInStream(Object error) {
  final isLimit =
      error is Map<String, Object?> &&
      [
        error['type'],
        error['code'],
      ].any((n) => n is String && _limit.hasMatch(n));
  return isLimit
      ? const AiServerException(AiServerFailure.limited, statusCode: 429)
      : const AiServerException(AiServerFailure.refused, statusCode: 500);
}

/// A stream of `POST {base}/chat/completions`.
final class ChatAnswerStream extends AiAnswerStream {
  final _content = StringBuffer();
  String? _finish;
  Map<String, Object?>? _usage;

  /// The reason that the model stopped is the end of its answer. `[DONE]` only
  /// ends the stream: it also comes after an error.
  @override
  bool get isComplete => _finish != null;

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
          _content.write(text);
          noteBegun();
        }
        // Names that servers give the thinking. The first chunk often has only
        // the role, and comes long before the first word.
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
        'message': {'content': '$_content'},
        'finish_reason': _finish,
      },
    ],
    'usage': _usage,
  };
}
