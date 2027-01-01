/// The AI companies that Golpo knows by name: only a key and a model are
/// entered, the address is fixed here (add-book-summaries design D1, D2, D17
/// and task 5.1).
library;

import 'ai_server_address.dart';

/// The language a company speaks. `AiServerClient` picks it by the address, so
/// the rules for the connection, the key and the consent are the same for all.
enum AiCompanyProtocol {
  /// `GET {base}/models` and `POST {base}/chat/completions`, also what a server
  /// of the user's own speaks.
  openAiCompatible,

  /// Anthropic's Messages API, see `anthropic_messages.dart` (task 5.2).
  anthropicMessages,
}

/// A company, its fixed HTTPS address and what to leave out of its model list.
///
/// What the documentation of each company says (read 2026-12-31) and what Golpo
/// does about it:
///
/// * To an OpenAI-compatible company Golpo sends neither `max_tokens` nor
///   `max_completion_tokens`, so the
///   difference between them (OpenAI and Groq deprecate `max_tokens`, o-series
///   models refuse it) never matters. The answer ends when the model ends it,
///   and a `finish_reason` of `length` is an error.
/// * `reasoning_effort: "none"` is sent first (D19). OpenAI lists `none` as a
///   value, but not for every model; Gemini takes it for 2.5 models only and
///   answers 400 for the others; Groq takes it for Qwen 3 models and answers
///   400 for gpt-oss. The client repeats the request once without the field
///   after a 400 and remembers that for the model.
/// * The answer is asked for as a stream (D24), which all of them document; the
///   links are in `ai_answer_stream.dart`. So a company is never asked again
///   without it.
/// * The lists of models also hold models that cannot chat. [isChatModel] leaves
///   out what the name says is not one; a name that no rule knows stays, and the
///   user may type any name.
/// * The context size stays the cautious default of D7. The models are larger,
///   but a company does not cut text off, so the user may raise it.
final class AiCompany {
  AiCompany._(
    this.id,
    this.name,
    this._base,
    this._notChat, {
    this.protocol = AiCompanyProtocol.openAiCompatible,
  });

  /// OpenAI. Base address and bearer key:
  /// https://developers.openai.com/api/reference/resources/chat (2026-12-31).
  static final openAi = AiCompany._(
    'openai',
    'OpenAI',
    'https://api.openai.com/v1',
    RegExp(
      r'embedding|whisper|tts|transcribe|dall-e|moderation|image|realtime|'
      r'audio|sora|davinci|babbage|search|computer-use|codex',
      caseSensitive: false,
    ),
  );

  /// Google Gemini through its OpenAI compatibility:
  /// https://aistudio.google.com/docs/openai (2026-12-31); bearer key, bare
  /// model names such as `gemini-…`. Names with a `models/` in front are
  /// handled by [chatModels].
  static final gemini = AiCompany._(
    'gemini',
    'Google Gemini',
    'https://generativelanguage.googleapis.com/v1beta/openai',
    RegExp(
      r'embedding|imagen|veo|aqa|tts|image|live|audio|robotics|'
      r'computer-use|learnlm',
      caseSensitive: false,
    ),
  );

  /// Groq: https://console.groq.com/docs/openai and
  /// https://console.groq.com/docs/api-reference (2026-12-31); bearer key.
  static final groq = AiCompany._(
    'groq',
    'Groq',
    'https://api.groq.com/openai/v1',
    RegExp(r'whisper|tts|playai|orpheus|guard|safeguard', caseSensitive: false),
  );

  /// Anthropic (Claude) through its own API; `anthropic_messages.dart` has the
  /// links. Every model of its list can chat.
  static final anthropic = AiCompany._(
    'anthropic',
    'Anthropic',
    'https://api.anthropic.com/v1',
    RegExp('(?!)'),
    protocol: AiCompanyProtocol.anthropicMessages,
  );

  /// In the order of the screen.
  static final all = [openAi, anthropic, gemini, groq];

  /// The company with [id], or null.
  static AiCompany? byId(String id) =>
      all.where((company) => company.id == id).firstOrNull;

  /// The company at the scheme, host and port of [address], whatever its path,
  /// or null for a server of the user's own. The token and the consent hold
  /// for exactly that origin (D3, D14), so it must be the same test: the
  /// consent then always names the company.
  static AiCompany? forAddress(AiServerAddress? address) {
    if (address == null) return null;
    return all
        .where((company) => company.address.origin == address.origin)
        .firstOrNull;
  }

  final String id;

  /// For the screen and for the consent: the company the text goes to.
  final String name;

  final AiCompanyProtocol protocol;

  final String _base;
  final RegExp _notChat;

  /// The fixed base address. Always HTTPS.
  String get baseAddress => _base;

  /// [baseAddress], checked.
  AiServerAddress get address => AiServerAddress.parse(_base);

  /// Whether a model of this name can answer a chat request.
  bool isChatModel(String id) => !_notChat.hasMatch(id);

  /// The names in [models] that can chat, as the company writes them in a
  /// request (a `models/` in front is removed), without doubles.
  List<String> chatModels(List<String> models) {
    final seen = <String>{};
    return [
      for (final model in models)
        if (_stripped(model) case final name when isChatModel(name))
          if (seen.add(name)) name,
    ];
  }

  static String _stripped(String id) =>
      id.startsWith('models/') ? id.substring('models/'.length) : id;

  @override
  String toString() => 'AiCompany($id)';
}
