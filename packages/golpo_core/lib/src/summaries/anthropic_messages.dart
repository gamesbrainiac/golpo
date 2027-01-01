/// What Golpo says to Anthropic's Messages API and how it reads the answers
/// (add-book-summaries task 5.2). Only data: the requests go out through
/// `AiServerClient`, with its rules for address, key, consent, time and size.
///
/// Checked in Anthropic's documentation on 2026-12-31:
///
/// * Base address, headers and version. An API key goes into `Authorization:
///   Bearer`, like the keys of the other companies; `x-api-key` is the older
///   way, and only one may be sent. `anthropic-version` is required.
///   https://platform.claude.com/docs/en/api/overview
///   https://platform.claude.com/docs/en/manage-claude/api-keys
///   https://platform.claude.com/docs/en/api/versioning
///   A key for a whole organization also needs a workspace id, which Golpo does
///   not ask for: such a key is answered with 400. A key of one workspace works.
/// * `POST /v1/messages`: `system` stands apart from `messages`, `max_tokens`
///   is required, the answer is a list of blocks. `usage.input_tokens` leaves
///   out what came from or went into a cache.
///   https://platform.claude.com/docs/en/api/messages/create
/// * `stop_reason`: only `end_turn` is a whole answer. A refusal comes with
///   status 200.
///   https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons
/// * Thinking off (design D19) is `disabled` for some models, `between_tools`
///   for one, and impossible for others, where a low effort is the advice. A
///   wrong value is a 400, so the model is looked up first, which sends no book
///   text. A 400 can also be a spending limit, so nothing is sent again after
///   one.
///   https://platform.claude.com/docs/en/build-with-claude/thinking/turn-off
///   https://platform.claude.com/docs/en/build-with-claude/effort
/// * `GET /v1/models` in pages of up to 1,000 (`has_more`, `last_id`,
///   `after_id`), and `GET /v1/models/{id}` for one, also by an alias.
///   https://platform.claude.com/docs/en/api/models/list
///   https://platform.claude.com/docs/en/api/models/retrieve
/// * Errors: 401 and 403 key, 402 and 429 credit and limits, 413 too large, 5xx
///   and 529 trouble or overload.
///   https://platform.claude.com/docs/en/api/errors
/// * Streaming (read 2027-01-01, design D24): `message_start`, blocks with
///   their deltas, `message_delta` with the `stop_reason` and a usage that
///   counts from the start, `message_stop`. Any number of `ping` events, an
///   `error` event after the status 200, and kinds that come later.
///   https://platform.claude.com/docs/en/build-with-claude/streaming
library;

import 'ai_answer_stream.dart';
import 'ai_server_failure.dart';

/// The value of the header `anthropic-version`.
const anthropicVersion = '2026-10-21';

/// The most entries the list of models gives in one page.
const anthropicModelsPerPage = 1000;

/// Room for the answer. A summary needs a few hundred tokens; a model that
/// always thinks also needs room for that, and stops at the limit otherwise.
const _maxTokens = 16000;

/// What the Models API says about one model, as far as a request needs it.
final class AnthropicModel {
  const AnthropicModel._({this.thinkingOff, this.lowEffort = false, this.most});

  /// Reads the answer of `GET /v1/models/{id}`. What it does not say is not
  /// used: the request then leaves the field out.
  factory AnthropicModel.read(Map<String, Object?> answer) {
    if (answer['id'] is! String) {
      throw const AiServerException(AiServerFailure.invalidAnswer);
    }
    bool can(List<String> path) {
      Object? at = answer['capabilities'];
      for (final name in [...path, 'supported']) {
        at = at is Map<String, Object?> ? at[name] : null;
      }
      return at == true;
    }

    return AnthropicModel._(
      thinkingOff: [
        for (final type in const ['disabled', 'between_tools'])
          if (can(['thinking', 'types', type])) type,
      ].firstOrNull,
      lowEffort: can(['effort', 'low']),
      most: switch (answer['max_tokens']) {
        final int most when most > 0 => most,
        _ => null,
      },
    );
  }

  /// The type of `thinking` that turns it off, or null when the model always
  /// thinks.
  final String? thinkingOff;

  final bool lowEffort;

  /// The largest `max_tokens` the model takes, or null when it is not said.
  final int? most;

  /// The body of `POST /v1/messages`.
  Map<String, Object?> request({
    required String model,
    required String instruction,
    required String text,
  }) => {
    'model': model,
    'max_tokens': switch (most) {
      final most? when most < _maxTokens => most,
      _ => _maxTokens,
    },
    'stream': true,
    'system': instruction,
    'messages': [
      {'role': 'user', 'content': text},
    ],
    if (thinkingOff case final type?)
      'thinking': {'type': type}
    else if (lowEffort)
      'output_config': {'effort': 'low'},
  };
}

/// What together says how much the model read.
const _readCounts = [
  'input_tokens',
  'cache_creation_input_tokens',
  'cache_read_input_tokens',
];

/// A stream of `POST /v1/messages`.
final class AnthropicAnswerStream extends AiAnswerStream {
  AnthropicAnswerStream({
    required super.maxAnswerBytes,
    required super.maxEventBytes,
  });

  final _usage = <String, Object?>{};
  Object? _stopReason;
  var _isInText = false;

  @override
  bool get isComplete => isOver;

  @override
  void read(Map<String, Object?> event) {
    switch (event) {
      case {'type': 'message_start', 'message': {'usage': final usage}}:
        _count(usage);
      case {'type': 'content_block_start', 'content_block': final block}:
        _isInText = block is Map<String, Object?> && block['type'] == 'text';
        // A block of thinking can stay empty for as long as the model thinks.
        if (_isInText) noteBegun();
        if (block case {'type': 'text', 'text': final String text}) {
          write(text);
        }
      case {
        'type': 'content_block_delta',
        'delta': {'type': 'text_delta', 'text': final String text},
      }:
        if (_isInText) write(text);
      case {'type': 'message_delta'}:
        if (event['delta'] case {'stop_reason': final String reason}) {
          _stopReason = reason;
        }
        _count(event['usage']);
      case {'type': 'message_stop'}:
        noteOver();
    }
  }

  /// The counts of a later event replace those of an earlier one.
  void _count(Object? usage) {
    if (usage is! Map<String, Object?>) return;
    for (final name in _readCounts) {
      if (usage[name] case final int tokens) _usage[name] = tokens;
    }
  }

  @override
  Map<String, Object?> get answer => {
    'content': [
      {'type': 'text', 'text': content},
    ],
    'stop_reason': _stopReason,
    'usage': _usage,
  };
}

/// The text of a whole answer and how many tokens the model read, or null when
/// it does not say. An answer that was cut off or refused, or that ended in a
/// way Golpo does not know, is an [AiServerException].
({String text, int? readTokens}) readAnthropicAnswer(
  Map<String, Object?> answer,
) {
  switch (answer['stop_reason']) {
    case 'end_turn':
      break;
    case 'max_tokens' || 'model_context_window_exceeded':
      throw const AiServerException(AiServerFailure.answerCutOff);
    case 'refusal':
      throw const AiServerException(AiServerFailure.refused);
    default:
      throw const AiServerException(AiServerFailure.invalidAnswer);
  }
  final content = answer['content'];
  if (content is! List<Object?>) {
    throw const AiServerException(AiServerFailure.invalidAnswer);
  }
  return (
    // Blocks of thinking and of kinds that come later are left out.
    text: [
      for (final block in content)
        if (block case {'type': 'text', 'text': final String text}) text,
    ].join(),
    readTokens: switch (answer['usage']) {
      final Map<String, Object?> usage when usage['input_tokens'] is int => [
        for (final name in _readCounts)
          if (usage[name] case final int tokens) tokens,
      ].fold<int>(0, (sum, tokens) => sum + tokens),
      _ => null,
    },
  );
}
