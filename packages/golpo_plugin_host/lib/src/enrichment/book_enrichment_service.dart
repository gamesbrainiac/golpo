/// Import-time metadata enrichment (add-plugin-runtime design W10, task 8.7).
///
/// After books are imported the app calls [BookEnrichmentService.afterImport]
/// without awaiting it. Books are looked up one at a time across the whole
/// app, with every enabled, not suspended metadata plugin in name order,
/// sending only the book's title and author. A candidate at or above
/// [metadataAutoApplyConfidence] fills only what the book lacks, through the
/// compare-and-set [LibraryRepository.fillMissingDetails], so embedded values
/// and edits made while the lookup ran are never replaced. Lower candidates
/// are kept for the user to choose; failures leave the book as imported, show
/// nothing and are never retried here. With [BookEnrichmentService.covers], a
/// confident candidate's cover is downloaded for a book without one (task
/// 8.8, [EnrichmentCoverFetcher]); a failed cover leaves the author filled.
library;

import 'dart:async';
import 'dart:collection';

import 'package:golpo_core/golpo_core.dart';

import '../gateway/gateway_arguments.dart';
import '../gateway/gateway_result.dart';
import '../policy.dart';
import 'book_metadata_store.dart';
import 'enrichment_cover_fetcher.dart';

/// The gateway's `lookupMetadata`, as the service sees it (pass
/// `gateway.lookupMetadata`).
typedef MetadataLookup =
    Future<GatewayResult<List<PluginMetadataCandidate>>> Function(
      String pluginId,
      PluginMetadataQuery query,
    );

/// Which plugins to ask.
abstract interface class EnrichmentPlugins {
  /// Ids of the installed plugins that declare `metadata` and are enabled and
  /// not suspended now, in display-name order.
  Future<List<String>> metadataPluginIds();
}

/// Looks up freshly imported books and fills what they lack.
final class BookEnrichmentService {
  BookEnrichmentService({
    required this.library,
    required this.plugins,
    required this.lookup,
    required this.store,
    this.covers,
    this.onError,
  });

  final LibraryRepository library;
  final EnrichmentPlugins plugins;
  final MetadataLookup lookup;
  final BookMetadataStore store;

  /// Downloads a confident candidate's cover; null downloads none.
  final EnrichmentCoverFetcher? covers;

  /// Receives an unexpected internal error (never shown to the user).
  final void Function(Object error, StackTrace stack)? onError;

  final Queue<String> _queue = Queue();
  final Set<String> _queued = {};
  final Set<String> _rateLimited = {};
  Future<void>? _running;
  final StreamController<String> _finished = StreamController.broadcast(
    sync: true,
  );

  /// The id of each book once its lookup has ended and its findings are
  /// stored (also when nothing was found), so a screen showing the book can
  /// refresh without polling.
  Stream<String> get lookupsFinished => _finished.stream;

  /// Books waiting for their turn (not counting the one being looked up).
  int get pendingCount => _queue.length;

  /// Queues [bookIds] and returns at once; the lookups run in the background.
  /// Never throws.
  void afterImport(List<String> bookIds) {
    for (final id in bookIds) {
      if (_queued.add(id)) _queue.add(id);
    }
    _running ??= _drain();
  }

  /// Completes when the queue is empty and nothing is being looked up.
  Future<void> whenIdle() async {
    for (var r = _running; r != null; r = _running) {
      await r;
    }
  }

  Future<void> _drain() async {
    // Let the caller's import finish first.
    await Future<void>.delayed(Duration.zero);
    try {
      while (_queue.isNotEmpty) {
        final id = _queue.removeFirst();
        try {
          await _enrich(id);
        } on Object catch (error, stack) {
          onError?.call(error, stack);
        }
        _queued.remove(id);
        _finished.add(id);
      }
    } finally {
      _running = null;
    }
  }

  Future<void> _enrich(String bookId) async {
    final item = await library.getItem(bookId);
    // Replaced books and plugin-acquired books are not looked up (W10).
    if (item is! LibraryBook || item.sourceId != null) return;
    final author = item.author?.trim();
    final query = PluginMetadataQuery(
      title: _cut(item.title, maxGatewayMetadataTitleChars),
      authors: [
        if (author != null && author.isNotEmpty)
          _cut(author, maxGatewayMetadataPersonChars),
      ],
    );
    for (final pluginId in await plugins.metadataPluginIds()) {
      if (_rateLimited.contains(pluginId)) continue;
      final GatewayResult<List<PluginMetadataCandidate>> result;
      try {
        result = await lookup(pluginId, query);
      } on Object {
        await store.save(bookId, pluginId, EnrichmentState.unavailable, []);
        continue;
      }
      switch (result) {
        case GatewayFailure(:final code):
          if (code == GatewayErrorCode.rateLimited) _rateLimited.add(pluginId);
          await store.save(bookId, pluginId, EnrichmentState.unavailable, []);
        case GatewaySuccess(:final value):
          final kept =
              ([...value]..sort((a, b) => b.confidence.compareTo(a.confidence)))
                  .take(ContractLimits.maxMetadataCandidates)
                  .toList();
          if (kept.isEmpty) {
            await store.save(bookId, pluginId, EnrichmentState.noMatch, []);
          } else if (kept.first.confidence >= metadataAutoApplyConfidence) {
            await _apply(bookId, pluginId, kept.first);
            await store.save(bookId, pluginId, EnrichmentState.applied, kept);
            return; // the book is filled; later plugins add nothing.
          } else {
            await store.save(
              bookId,
              pluginId,
              EnrichmentState.needsChoice,
              kept,
            );
          }
      }
    }
  }

  Future<void> _apply(
    String bookId,
    String pluginId,
    PluginMetadataCandidate best,
  ) async {
    final authors = best.details.item.authors;
    await library.fillMissingDetails(
      bookId,
      author: authors.isEmpty ? null : authors.join(', '),
    );
    final url = best.details.item.coverUrl;
    final fetcher = covers;
    if (url != null && fetcher != null) {
      // Through the producing plugin's allowlist; never throws.
      await fetcher.fillCover(library, bookId, pluginId, url);
    }
  }

  static String _cut(String text, int max) {
    final runes = text.runes;
    return runes.length <= max ? text : String.fromCharCodes(runes.take(max));
  }
}
