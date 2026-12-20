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
  factory SourceState.done(List<SearchResultVm> results) => results.isEmpty
      ? const SourceState._(SourceStatus.empty)
      : SourceState._(
          SourceStatus.results,
          results: List.unmodifiable(results),
        );

  final SourceStatus status;

  /// Rows to show (only [SourceStatus.results] has any).
  final List<SearchResultVm> results;

  /// The back-off hint of [SourceStatus.rateLimited], when the plugin gave one.
  final int? retryAfterSeconds;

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
      other.results.length == results.length &&
      [for (var i = 0; i < results.length; i++) results[i] == other.results[i]]
          .every((same) => same);

  @override
  int get hashCode =>
      Object.hash(status, retryAfterSeconds, Object.hashAll(results));

  @override
  String toString() => 'SourceState(${status.name}, ${results.length})';
}
