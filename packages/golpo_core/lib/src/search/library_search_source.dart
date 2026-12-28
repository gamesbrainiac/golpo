/// The "In your library" section and the duplicate hints on plugin sections.
library;

import 'dart:async';

import '../../library/library_repository.dart';
import '../../library/models.dart';
import '../../playback/clock.dart';
import 'cancel_token.dart';
import 'library_duplicate.dart';
import 'search_result_vm.dart';
import 'search_source.dart';
import 'source_searcher.dart';
import 'source_state.dart';

/// The library's own search (`LibraryRepository.searchLibrary`).
typedef LibrarySearchFn = Future<List<LibrarySearchHit>> Function(
  String query, {
  int? limit,
});

/// Most library rows one search shows. The spec states no library limit; this
/// equals the plugin page cap (judgement call).
const int librarySearchLimit = 50;

/// Searches the library with the library screen's own search: same query
/// folding (case and Latin diacritics, title and author), same ranking.
///
/// Only books become rows (folders are not results). A book whose files are
/// missing is listed like any other: the spec is silent, and Play surfaces the
/// missing-file flow.
final class LibrarySearchSource implements SourceSearcher {
  LibrarySearchSource(this._search, {this.limit = librarySearchLimit});

  /// Over a repository's `searchLibrary`.
  factory LibrarySearchSource.repository(
    LibraryRepository repository, {
    int limit = librarySearchLimit,
  }) => LibrarySearchSource(
    (query, {limit}) => repository.searchLibrary(query, limit: limit),
    limit: limit,
  );

  final LibrarySearchFn _search;
  final int limit;

  @override
  SearchSource get source => SearchSource.library;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) async {
    if (cancel.isCancelled) return const SourceResults([]);
    final hits = await _search(query, limit: limit);
    if (cancel.isCancelled) return const SourceResults([]);
    return SourceResults([
      for (final h in hits)
        if (h.item case final LibraryBook book)
          SearchResultVm.fromLibraryBook(book),
    ]);
  }
}

/// Every book of [repository], found by walking the folder tree (one query
/// per folder, not per result), bounded by [maxFolders].
Future<List<LibraryBook>> allLibraryBooks(
  LibraryRepository repository, {
  int maxFolders = 5000,
}) async {
  final books = <LibraryBook>[];
  final pending = <String?>[null];
  var folders = 0;
  while (pending.isNotEmpty && folders++ < maxFolders) {
    for (final item in await repository.listChildren(pending.removeLast())) {
      switch (item) {
        case LibraryBook():
          books.add(item);
        case LibraryFolder():
          pending.add(item.id);
      }
    }
  }
  return books;
}

/// One library snapshot shared by every plugin section of a query, so the
/// library is read once per query and not once per result or per plugin.
///
/// [index] never throws: a failing or slow ([timeout]) library read answers
/// null, which means "no hints". A good snapshot is reused for [ttl] (the
/// sections of one query start within it); a failure is never reused.
final class LibraryIndexSnapshots {
  LibraryIndexSnapshots({
    required this.loadBooks,
    required this.clock,
    this.ttl = const Duration(seconds: 5),
    this.timeout = const Duration(seconds: 2),
  });

  final Future<Iterable<LibraryBook>> Function() loadBooks;
  final Clock clock;
  final Duration ttl;
  final Duration timeout;

  Future<LibraryDuplicateIndex?>? _current;
  DateTime? _takenAt;

  /// The index for the query now starting, or null.
  Future<LibraryDuplicateIndex?> index() {
    final at = _takenAt;
    final current = _current;
    if (current != null && at != null && clock.now().difference(at) < ttl) {
      return current;
    }
    final fresh = _load();
    _current = fresh;
    _takenAt = clock.now();
    unawaited(
      fresh.then((i) {
        if (i == null && identical(_current, fresh)) _current = null;
      }),
    );
    return fresh;
  }

  Future<LibraryDuplicateIndex?> _load() {
    final done = Completer<LibraryDuplicateIndex?>();
    final timer = clock.schedule(timeout, () {
      if (!done.isCompleted) done.complete();
    });
    Future<LibraryDuplicateIndex?>(() async {
      return LibraryDuplicateIndex.fromBooks(await loadBooks());
    }).then(
      (i) {
        timer.cancel();
        if (!done.isCompleted) done.complete(i);
      },
      onError: (Object _) {
        timer.cancel();
        if (!done.isCompleted) done.complete();
      },
    );
    return done.future;
  }
}

/// Wraps a plugin searcher and annotates its rows with library matches after
/// they arrive (see [SearchResultVm.withLibraryMatch]). Rows are never
/// removed, reordered or given another action unless the match is exact. When
/// the library snapshot is unavailable the plugin's rows pass through
/// unchanged; a library failure is never an error of the plugin section.
final class DuplicateHintingSearcher
    implements PagedSourceSearcher, AnnotatingSearcher {
  DuplicateHintingSearcher(this._inner, this._snapshots);

  final SourceSearcher _inner;
  final LibraryIndexSnapshots _snapshots;

  @override
  SearchSource get source => _inner.source;

  @override
  Future<SourceResults> search(String query, CancelToken cancel) =>
      _hint(_inner.search(query, cancel), cancel);

  /// Later pages get hints too; an inner searcher without paging fails.
  @override
  Future<SourceResults> searchPage(
    String query,
    String page,
    CancelToken cancel,
  ) {
    final inner = _inner;
    if (inner is! PagedSourceSearcher) {
      return Future.error(const SearchSourceFailure(SourceStatus.failed));
    }
    return _hint(inner.searchPage(query, page, cancel), cancel);
  }

  Future<SourceResults> _hint(
    Future<SourceResults> answer,
    CancelToken cancel,
  ) async {
    final snapshot = _snapshots.index();
    final results = await answer;
    final index = await snapshot;
    if (index == null || cancel.isCancelled) return results;
    return SourceResults(
      _matched(results.items, index),
      nextPage: results.nextPage,
      plainItems: results.items,
    );
  }

  @override
  Future<List<SearchResultVm>> annotate(List<SearchResultVm> rows) async {
    final index = await _snapshots.index();
    return index == null ? rows : _matched(rows, index);
  }

  List<SearchResultVm> _matched(
    List<SearchResultVm> rows,
    LibraryDuplicateIndex index,
  ) => [
    for (final row in rows)
      switch (index.match(
        pluginId: source.id,
        itemId: row.itemId,
        title: row.title,
        authors: row.authors,
      )) {
        final LibraryMatch m => row.withLibraryMatch(m),
        null => row,
      },
  ];
}
