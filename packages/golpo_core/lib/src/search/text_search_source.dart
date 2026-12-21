/// The text section of a unified search: a `texts`-capability plugin as a
/// search source (task 1.15 of add-search-and-downloads; the same source is
/// reused by the Link a text screen of add-companion-texts, design D11).
library;

import '../../playback/clock.dart';
import '../plugins/contracts/contracts.dart';
import 'cancel_token.dart';
import 'plugin_search_port.dart';
import 'plugin_search_source.dart';
import 'search_result_vm.dart';
import 'search_source.dart';
import 'source_searcher.dart';
import 'source_state.dart';

/// How one `searchTexts` call ended; the plugin host adapter (over
/// `PluginGateway.searchTexts`) produces it. The gateway has already
/// validated the answer with `validateTextSearchResult` (items without a
/// usable format are dropped, repeated ids collapsed, at most
/// `ContractLimits.maxTextSearchItems` kept).
sealed class TextSearchAnswer {
  const TextSearchAnswer();
}

/// The plugin answered with a validated page.
final class TextSearchPageAnswer extends TextSearchAnswer {
  const TextSearchPageAnswer(this.page, {this.droppedCount = 0});

  final TextSearchPage page;

  /// How many items or fields the validator dropped or cut.
  final int droppedCount;
}

/// The call produced no page; [status] is the section state to show (the
/// same table as [PluginSearchRefusal]).
final class TextSearchRefusal extends TextSearchAnswer {
  const TextSearchRefusal(this.status, {this.retryAfterSeconds, this.reason});

  final SourceStatus status;
  final int? retryAfterSeconds;
  final String? reason;
}

/// Calls the `searchTexts` entry point of a plugin. Never throws for an
/// expected failure; cancelling [cancel] aborts the plugin call.
abstract interface class TextSearchPort {
  /// The first page, or the page [page] (the plugin's own token, unchanged).
  Future<TextSearchAnswer> searchTexts(
    String pluginId,
    String query,
    String? page,
    CancelToken cancel,
  );
}

/// Searches the texts of one plugin through a [TextSearchPort].
///
/// It behaves like [PluginSearchSource] (cancel token to the port, refusal
/// to a section state, host back-off after a rate limit, a page of distinct
/// ids cut at [searchPageLimit], invalid pages and tokens guarded) but builds
/// text rows: the "Free text" badge and the offered formats. The plugin
/// receives the query of `source.pluginId`.
final class TextSearchSource implements PagedSourceSearcher {
  TextSearchSource({
    required this.source,
    required this._port,
    required this._clock,
    this._log,
  }) : assert(source.kind == SearchSourceKind.text, 'a text source');

  @override
  final SearchSource source;
  final TextSearchPort _port;
  final Clock _clock;
  final PluginSearchLog? _log;

  DateTime? _blockedUntil;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _call(query, null, cancel);

  @override
  Future<SourceResults> searchPage(
    String query,
    String page,
    CancelToken cancel,
  ) => _call(query, page, cancel);

  Future<SourceResults> _call(
    String query,
    String? page,
    CancelToken cancel,
  ) async {
    final until = _blockedUntil;
    if (until != null) {
      final left = until.difference(_clock.now());
      if (left > Duration.zero) {
        throw SearchSourceFailure(
          SourceStatus.rateLimited,
          retryAfterSeconds: (left.inMilliseconds / 1000).ceil(),
        );
      }
      _blockedUntil = null;
    }
    final TextSearchAnswer answer;
    try {
      answer = await _port.searchTexts(source.pluginId, query, page, cancel);
    } on SearchSourceFailure {
      rethrow;
    } on Object {
      throw const SearchSourceFailure(SourceStatus.failed);
    }
    switch (answer) {
      case TextSearchRefusal():
        throw _failureOf(answer);
      case TextSearchPageAnswer():
        return _resultsOf(answer);
    }
  }

  SearchSourceFailure _failureOf(TextSearchRefusal refusal) {
    switch (refusal.status) {
      case SourceStatus.rateLimited:
        final seconds =
            (refusal.retryAfterSeconds ?? searchDefaultBackoffSeconds).clamp(
              searchMinBackoffSeconds,
              searchMaxBackoffSeconds,
            );
        final until = _clock.now().add(Duration(seconds: seconds));
        final current = _blockedUntil;
        if (current == null || until.isAfter(current)) _blockedUntil = until;
        _log?.add(
          source.pluginId,
          PluginSearchLogLevel.warn,
          'text search rate limited; not called again until the wait is over',
          counts: {'seconds': seconds},
        );
        return SearchSourceFailure(
          SourceStatus.rateLimited,
          retryAfterSeconds: seconds,
        );
      case SourceStatus.failed ||
          SourceStatus.needsSignIn ||
          SourceStatus.offline ||
          SourceStatus.timedOut ||
          SourceStatus.invalidResponse:
        return SearchSourceFailure(refusal.status);
      case SourceStatus.idle ||
          SourceStatus.searching ||
          SourceStatus.results ||
          SourceStatus.empty:
        return const SearchSourceFailure(SourceStatus.failed);
    }
  }

  SourceResults _resultsOf(TextSearchPageAnswer answer) {
    final items = answer.page.items;
    final scanned = items.length < ContractLimits.maxTextSearchItems
        ? items.length
        : ContractLimits.maxTextSearchItems;
    final seen = <String>{};
    final rows = <SearchResultVm>[];
    var duplicates = 0;
    var overflow = items.length - scanned;
    for (var i = 0; i < scanned; i++) {
      final item = items[i];
      if (!seen.add(item.id)) {
        duplicates++;
      } else if (rows.length >= searchPageLimit) {
        overflow++;
      } else {
        rows.add(SearchResultVm.fromTextItem(source, item));
      }
    }
    if (rows.isEmpty && answer.droppedCount > 0) {
      _log?.add(
        source.pluginId,
        PluginSearchLogLevel.error,
        'text search answer had no readable item',
        counts: {'dropped': answer.droppedCount},
      );
      throw const SearchSourceFailure(SourceStatus.invalidResponse);
    }
    if (overflow > 0) {
      _log?.add(
        source.pluginId,
        PluginSearchLogLevel.warn,
        'text search page truncated to $searchPageLimit items',
        counts: {'dropped': overflow, 'limit': searchPageLimit},
      );
    }
    if (duplicates > 0) {
      _log?.add(
        source.pluginId,
        PluginSearchLogLevel.warn,
        'text search page repeated item ids; first of each kept',
        counts: {'duplicates': duplicates},
      );
    }
    var next = answer.page.nextPage;
    if (next != null &&
        (next.isEmpty || next.length > ContractLimits.pageTokenMaxLength)) {
      _log?.add(
        source.pluginId,
        PluginSearchLogLevel.warn,
        'text search page token unusable; paging ends',
        counts: {'length': next.length},
      );
      next = null;
    }
    return SourceResults(List.unmodifiable(rows), nextPage: next);
  }
}
