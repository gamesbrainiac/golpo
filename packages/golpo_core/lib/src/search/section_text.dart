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

/// The action a section offers for [state]: "Try again" after a failure, an
/// offline section (it re-checks connectivity), a timeout, an unreadable answer or a rate limit (disabled, see
/// [sectionActionEnabled]), otherwise none.
String? sectionAction(SourceState state) => switch (state.status) {
  SourceStatus.failed ||
  SourceStatus.offline ||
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

/// The footer message of a results section: "Loading more" while a page
/// loads, "Could not load more" after a failed page load, otherwise none.
String? sectionFooterMessage(SourceState state) {
  if (state.status != SourceStatus.results) return null;
  if (state.loadingMore) return SearchStrings.loadingMore;
  if (state.pagingFailure != null) return SearchStrings.couldNotLoadMore;
  return null;
}

/// The footer action of a results section: "Show more" while a token is held,
/// "Try again" after a failed page load (it repeats the same page), else none.
String? sectionFooterAction(SourceState state) {
  if (state.status != SourceStatus.results || state.loadingMore) return null;
  if (state.pagingFailure != null) return SearchStrings.tryAgain;
  return state.nextPage == null ? null : SearchStrings.showMore;
}

/// Whether the footer action can be used: a rate-limited page load keeps
/// "Try again" disabled; the coordinator also refuses to call the source
/// before the wait is over.
bool sectionFooterActionEnabled(SourceState state) =>
    state.pagingFailure != SourceStatus.rateLimited;
