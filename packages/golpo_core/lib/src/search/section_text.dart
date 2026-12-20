/// What a section says about its source's state.
library;

import 'search_strings.dart';
import 'source_state.dart';

/// The section message for [state], or null when the wording belongs to a
/// later task (results counts, empty). [sourceName] attributes the messages
/// that name the source.
String? sectionMessage(SourceState state, {String? sourceName}) {
  final name = sourceName ?? 'This source';
  return switch (state.status) {
    SourceStatus.timedOut => SearchStrings.takingTooLong,
    SourceStatus.offline => SearchStrings.offline,
    SourceStatus.needsSignIn => SearchStrings.signInTo(name),
    SourceStatus.rateLimited => SearchStrings.tryAgainIn(
      state.retryAfterSeconds,
    ),
    SourceStatus.failed => SearchStrings.couldNotSearch(name),
    SourceStatus.invalidResponse => SearchStrings.unreadable(name),
    _ => null,
  };
}

/// The action a section offers for [state]: "Try again" after a failure, a
/// timeout, an unreadable answer or a rate limit (disabled, see
/// [sectionActionEnabled]), otherwise none.
String? sectionAction(SourceState state) => switch (state.status) {
  SourceStatus.failed ||
  SourceStatus.timedOut ||
  SourceStatus.invalidResponse ||
  SourceStatus.rateLimited => SearchStrings.tryAgain,
  _ => null,
};

/// Whether the action of [sectionAction] can be used: a rate-limited section
/// keeps its retry disabled until the wait is over (the coordinator then
/// answers a retry by calling the source again).
bool sectionActionEnabled(SourceState state) =>
    state.status != SourceStatus.rateLimited;
