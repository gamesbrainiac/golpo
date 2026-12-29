/// What makes summaries, whatever runs it (add-book-summaries design D1).
library;

import '../search/cancel_token.dart';

/// Text in, text out. Today an AI server of the user; a company's own API or a
/// model on the device can follow without a change to the summaries.
abstract interface class SummaryModel {
  /// The name of the model, for the label of a summary.
  String get name;

  /// How many tokens the model reads at once.
  int get contextTokens;

  /// Answers [instruction] about [text]. [cancel] stops the work.
  Future<SummaryAnswer> answer({
    required String instruction,
    required String text,
    CancelToken? cancel,
  });
}

/// The answer of a [SummaryModel]. It has no `toString` of its own, so its text
/// ends up in no log by accident.
final class SummaryAnswer {
  const SummaryAnswer(this.text, {this.readTokens});

  final String text;

  /// How many tokens the model says it read, or null when it says nothing. A
  /// number far below the expected one means that the text was cut off (D7).
  final int? readTokens;
}

/// The context size Golpo assumes until the user raises it (D7).
const defaultContextTokens = 4096;
