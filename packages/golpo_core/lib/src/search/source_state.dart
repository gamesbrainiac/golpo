/// The state of one source during a search.
library;

import 'search_result_vm.dart';

/// Where one source is in a search.
enum SourceStatus {
  /// Not started (excluded, or the query is below the floor).
  idle,
  searching,
  results,
  empty,
  failed,
  rateLimited,
  needsSignIn,
  offline,
  timedOut,

  /// The plugin answered, but nothing in the answer could be read.
  invalidResponse,
}

/// An immutable per-source state with value equality.
final class SourceState {
  const SourceState._(
    this.status, {
    this.results = const [],
    this.retryAfterSeconds,
    this.nextPage,
    this.loadingMore = false,
    this.pagingFailure,
  });

  const SourceState.idle() : this._(SourceStatus.idle);
  const SourceState.searching() : this._(SourceStatus.searching);
  const SourceState.failed() : this._(SourceStatus.failed);
  const SourceState.needsSignIn() : this._(SourceStatus.needsSignIn);
  const SourceState.offline() : this._(SourceStatus.offline);
  const SourceState.timedOut() : this._(SourceStatus.timedOut);
  const SourceState.invalidResponse() : this._(SourceStatus.invalidResponse);

  /// Rate limited, optionally with the plugin's retry hint.
  const SourceState.rateLimited({int? retryAfterSeconds})
    : this._(SourceStatus.rateLimited, retryAfterSeconds: retryAfterSeconds);

  /// Finished with [results]; no results is [SourceStatus.empty].
  ///
  /// [nextPage] is the token for the next page (ignored when there are no
  /// results): the section then offers "Show more".
  factory SourceState.done(List<SearchResultVm> results, {String? nextPage}) =>
      results.isEmpty
      ? const SourceState._(SourceStatus.empty)
      : SourceState._(
          SourceStatus.results,
          results: List.unmodifiable(results),
          nextPage: nextPage,
        );

  /// This results state while the next page loads: items kept, no failure.
  SourceState withLoadingMore() => SourceState._(
    status,
    results: results,
    nextPage: nextPage,
    loadingMore: true,
  );

  /// This results state after a failed page load: items and the SAME token
  /// kept, the failure recorded apart from the section's own status.
  SourceState withPagingFailure(
    SourceStatus failure, {
    int? retryAfterSeconds,
  }) => SourceState._(
    status,
    results: results,
    nextPage: nextPage,
    pagingFailure: failure,
    retryAfterSeconds: retryAfterSeconds,
  );

  /// This results state with [results] and the token of the page after them
  /// (null on the last page).
  SourceState withPage(List<SearchResultVm> results, {String? nextPage}) =>
      SourceState._(
        status,
        results: List.unmodifiable(results),
        nextPage: nextPage,
      );

  final SourceStatus status;

  /// Rows to show (only [SourceStatus.results] has any).
  final List<SearchResultVm> results;

  /// The back-off hint of [SourceStatus.rateLimited], when the plugin gave one.
  final int? retryAfterSeconds;

  /// The token of the next page; null on the last page. Valid only in the
  /// generation and source of this state.
  final String? nextPage;

  /// Whether the next page is loading (the items stay shown).
  final bool loadingMore;

  /// Why the last page load failed (a problem status), or null. The section's
  /// own [status] stays [SourceStatus.results].
  final SourceStatus? pagingFailure;

  /// Whether "Show more" is offered: there is a token and nothing is loading
  /// or failed (after a failure the footer offers "Try again" instead).
  bool get canLoadMore =>
      status == SourceStatus.results &&
      nextPage != null &&
      !loadingMore &&
      pagingFailure == null;

  /// Whether the source ended in a problem a chip should flag.
  bool get hasProblem => switch (status) {
    SourceStatus.failed ||
    SourceStatus.rateLimited ||
    SourceStatus.needsSignIn ||
    SourceStatus.offline ||
    SourceStatus.timedOut ||
    SourceStatus.invalidResponse => true,
    _ => false,
  };

  @override
  bool operator ==(Object other) =>
      other is SourceState &&
      other.status == status &&
      other.retryAfterSeconds == retryAfterSeconds &&
      other.nextPage == nextPage &&
      other.loadingMore == loadingMore &&
      other.pagingFailure == pagingFailure &&
      other.results.length == results.length &&
      [for (var i = 0; i < results.length; i++) results[i] == other.results[i]]
          .every((same) => same);

  @override
  int get hashCode => Object.hash(
    status,
    retryAfterSeconds,
    nextPage,
    loadingMore,
    pagingFailure,
    Object.hashAll(results),
  );

  @override
  String toString() => 'SourceState(${status.name}, ${results.length})';
}
