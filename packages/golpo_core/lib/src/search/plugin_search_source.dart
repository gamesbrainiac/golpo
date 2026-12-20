/// The plugin section of a unified search.
library;

import '../../playback/clock.dart';
import '../plugins/contracts/contracts.dart';
import 'cancel_token.dart';
import 'plugin_search_port.dart';
import 'search_result_vm.dart';
import 'search_source.dart';
import 'source_searcher.dart';
import 'source_state.dart';

/// Most rows a page shows (spec "Hostile and invalid plugin results").
const int searchPageLimit = 50;

/// Items of one page looked at: the validator's own limit, the hard cap on
/// work however large the answer.
const int searchPageScanLimit = ContractLimits.maxSearchItems;

/// Back-off used when a rate-limited answer carries no wait hint.
const int searchDefaultBackoffSeconds = 60;

/// Shortest and longest back-off honoured (a hostile hint is clamped).
const int searchMinBackoffSeconds = 1;
const int searchMaxBackoffSeconds = 3600;

/// Searches one plugin through a [PluginSearchPort].
///
/// - The cancel token is passed to the port, which aborts the plugin call.
/// - A refusal becomes a [SearchSourceFailure] with the refusal's status.
/// - A rate-limited refusal records "do not call before T" on the clock; until
///   T a search fails fast as rate limited, carrying the seconds left,
///   without calling the port. The gateway keeps its own back-off with the
///   same hint, so a call after T passes both.
/// - A page keeps its first [searchPageLimit] distinct ids (first wins),
///   logging the overflow and the collapsed duplicates; a page with nothing
///   readable (items dropped, none left) is [SourceStatus.invalidResponse].
/// - Nothing here throws on any answer shape; an unexpected error from the
///   port shows as [SourceStatus.failed].
final class PluginSearchSource implements PagedSourceSearcher {
  PluginSearchSource({
    required this.source,
    required this._port,
    required this._clock,
    this._log,
  });

  @override
  final SearchSource source;
  final PluginSearchPort _port;
  final Clock _clock;
  final PluginSearchLog? _log;

  DateTime? _blockedUntil;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _call(() => _port.search(source.id, query, cancel));

  /// Loads the page [page] (the plugin's own token, passed unchanged). A port
  /// without paging fails the call; the back-off and answer handling are those
  /// of [search].
  @override
  Future<SourceResults> searchPage(
    String query,
    String page,
    CancelToken cancel,
  ) {
    final port = _port;
    if (port is! PagedPluginSearchPort) {
      return Future.error(const SearchSourceFailure(SourceStatus.failed));
    }
    return _call(() => port.searchPage(source.id, query, page, cancel));
  }

  Future<SourceResults> _call(
    Future<PluginSearchAnswer> Function() send,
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
    final PluginSearchAnswer answer;
    try {
      answer = await send();
    } on SearchSourceFailure {
      rethrow;
    } on Object {
      throw const SearchSourceFailure(SourceStatus.failed);
    }
    switch (answer) {
      case PluginSearchRefusal():
        throw _failureOf(answer);
      case PluginSearchPageAnswer():
        return _resultsOf(answer);
    }
  }

  SearchSourceFailure _failureOf(PluginSearchRefusal refusal) {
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
          source.id,
          PluginSearchLogLevel.warn,
          'search rate limited; not called again until the wait is over',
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

  SourceResults _resultsOf(PluginSearchPageAnswer answer) {
    final items = answer.page.items;
    final scanned = items.length < searchPageScanLimit
        ? items.length
        : searchPageScanLimit;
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
        rows.add(SearchResultVm.fromPluginItem(source, item));
      }
    }
    if (rows.isEmpty && answer.droppedCount > 0) {
      _log?.add(
        source.id,
        PluginSearchLogLevel.error,
        'search answer had no readable item',
        counts: {'dropped': answer.droppedCount},
      );
      throw const SearchSourceFailure(SourceStatus.invalidResponse);
    }
    if (overflow > 0) {
      _log?.add(
        source.id,
        PluginSearchLogLevel.warn,
        'search page truncated to $searchPageLimit items',
        counts: {'dropped': overflow, 'limit': searchPageLimit},
      );
    }
    if (duplicates > 0) {
      _log?.add(
        source.id,
        PluginSearchLogLevel.warn,
        'search page repeated item ids; first of each kept',
        counts: {'duplicates': duplicates},
      );
    }
    var next = answer.page.nextPage;
    if (next != null &&
        (next.isEmpty || next.length > ContractLimits.pageTokenMaxLength)) {
      // The gateway already drops an invalid token; this guards a port that
      // does not. An unusable token ends paging.
      _log?.add(
        source.id,
        PluginSearchLogLevel.warn,
        'search page token unusable; paging ends',
        counts: {'length': next.length},
      );
      next = null;
    }
    return SourceResults(List.unmodifiable(rows), nextPage: next);
  }
}
