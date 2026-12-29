/// Metadata enrichment (add-plugin-runtime design W10, task 8.7;
/// complete-book-details design D1 to D3).
///
/// After books are imported the app calls [BookEnrichmentService.afterImport]
/// without awaiting it. Books are looked up one at a time across the whole
/// app, with every enabled, not suspended metadata plugin in name order,
/// sending only the book's title and author, and its ISBN when the library
/// knows one. The length of the audio is compared here and never sent.
///
/// Only a candidate at or above [metadataAutoApplyConfidence] fills anything
/// by itself, and only what the book lacks, through the compare-and-set
/// [LibraryRepository.fillMissingDetails], so the user's edits and the file's
/// values are never replaced:
///
/// * Of the confident candidates the one closest in length to the audio
///   counts, and only within [metadataLengthTolerancePercent]. It fills every
///   missing detail and no further plugin is asked, so a book's details come
///   from one candidate.
/// * When none of a plugin's confident candidates has a length, a missing
///   author and cover are filled, after the other plugins had their chance to
///   offer a match by length. The rest is kept for the user to choose.
/// * Everything else is kept for the user to choose.
///
/// Failures leave the book as imported, show nothing and are never retried
/// here. With [BookEnrichmentService.covers] a missing cover is downloaded
/// (task 8.8, [EnrichmentCoverFetcher]); a failed cover leaves the other
/// details filled.
library;

import 'dart:async';
import 'dart:collection';

import 'package:golpo_core/golpo_core.dart';

import '../gateway/gateway_arguments.dart';
import '../gateway/gateway_result.dart';
import '../policy.dart';
import 'book_metadata_store.dart';
import 'candidate_details.dart';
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
    this.now = DateTime.now,
  });

  final LibraryRepository library;
  final EnrichmentPlugins plugins;
  final MetadataLookup lookup;
  final BookMetadataStore store;

  /// Downloads a confident candidate's cover; null downloads none.
  final EnrichmentCoverFetcher? covers;

  /// Receives an unexpected internal error (never shown to the user).
  final void Function(Object error, StackTrace stack)? onError;

  /// The clock a candidate's release date is checked against.
  final DateTime Function() now;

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
    final found = await library.getBook(bookId);
    // Replaced books and plugin-acquired books are not looked up (W10).
    if (found == null || found.book.sourceId != null) return;
    final item = found.book;
    final author = item.author?.trim();
    final query = PluginMetadataQuery(
      title: _cut(item.title, maxGatewayMetadataTitleChars),
      authors: [
        if (author != null && author.isNotEmpty)
          _cut(author, maxGatewayMetadataPersonChars),
      ],
      isbn: (await library.getMetadata(bookId))?.isbn.value,
    );
    final audioMs = _audioLengthMs(found.files);
    // Confident answers of sources that gave no length, best candidate first.
    final withoutLength = <(String, List<PluginMetadataCandidate>)>[];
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
            continue;
          }
          final sure = kept
              .where((c) => c.confidence >= metadataAutoApplyConfidence)
              .toList();
          if (sure.isNotEmpty && sure.every((c) => lengthMsOf(c) == null)) {
            withoutLength.add((pluginId, kept));
            continue;
          }
          final best = _closestInLength(sure, audioMs);
          final applied =
              best != null && await _applyAll(bookId, pluginId, best);
          await store.save(
            bookId,
            pluginId,
            applied ? EnrichmentState.applied : EnrichmentState.needsChoice,
            kept,
          );
          if (applied) {
            // The book is filled; later plugins add nothing.
            return _settle(bookId, withoutLength, fill: false);
          }
      }
    }
    await _settle(bookId, withoutLength, fill: true);
  }

  /// The length of the whole book, or null when that of a file is not known.
  static int? _audioLengthMs(List<BookFile> files) {
    if (files.isEmpty || files.any((f) => f.durationMs <= 0)) return null;
    return files.fold<int>(0, (sum, f) => sum + f.durationMs);
  }

  /// The one of [sure] whose length is closest to [audioMs] and within
  /// [metadataLengthTolerancePercent] of it, or null. Between equals the more
  /// confident one, which comes first, wins.
  static PluginMetadataCandidate? _closestInLength(
    List<PluginMetadataCandidate> sure,
    int? audioMs,
  ) {
    if (audioMs == null) return null;
    PluginMetadataCandidate? best;
    var smallest = 0;
    for (final candidate in sure) {
      final length = lengthMsOf(candidate);
      if (length == null) continue;
      final off = (length - audioMs).abs();
      // not-a-limit: percent
      if (off * 100 > audioMs * metadataLengthTolerancePercent) continue;
      if (best == null || off < smallest) {
        best = candidate;
        smallest = off;
      }
    }
    return best;
  }

  /// Fills everything the book lacks from [best]. False, with nothing filled,
  /// when an earlier lookup filled the book from another edition.
  Future<bool> _applyAll(
    String bookId,
    String pluginId,
    PluginMetadataCandidate best,
  ) async {
    final known = await library.getMetadata(bookId);
    final details = detailValuesOf(best, now: now());
    if (known != null && _isOtherEdition(known, details)) return false;
    await library.fillMissingDetails(
      bookId,
      author: authorLineOf(best),
      details: details,
      source: DetailSource.plugin(pluginId),
    );
    await _fillCover(bookId, pluginId, best);
    return true;
  }

  /// Ends the lookups whose source gave no length: with [fill] their best
  /// candidate gives a missing author and cover. What they offer beyond that
  /// and the book still lacks is left for the user to choose.
  Future<void> _settle(
    String bookId,
    List<(String, List<PluginMetadataCandidate>)> answers, {
    required bool fill,
  }) async {
    for (final (pluginId, kept) in answers) {
      final best = kept.first;
      if (fill) {
        await library.fillMissingDetails(
          bookId,
          author: authorLineOf(best),
          source: DetailSource.plugin(pluginId),
        );
        await _fillCover(bookId, pluginId, best);
      }
      final known = await library.getMetadata(bookId);
      final offersMore =
          known != null &&
          _stored(detailValuesOf(best, now: now())).keys.any(
            (field) => known[field].value == null && !known[field].isCleared,
          );
      await store.save(
        bookId,
        pluginId,
        offersMore ? EnrichmentState.needsChoice : EnrichmentState.applied,
        kept,
      );
    }
  }

  Future<void> _fillCover(
    String bookId,
    String pluginId,
    PluginMetadataCandidate best,
  ) async {
    final url = best.details.item.coverUrl;
    final fetcher = covers;
    if (url != null && fetcher != null) {
      // Through the producing plugin's allowlist; never throws.
      await fetcher.fillCover(library, bookId, pluginId, url);
    }
  }

  /// Whether a plugin gave the book a detail of its recording for which
  /// [details] has another value. The two must not be mixed.
  static bool _isOtherEdition(BookMetadata known, BookDetailValues details) {
    final offered = _stored(details);
    return editionDetails.any((field) {
      final there = known[field];
      final text = offered[field];
      return text != null &&
          there.source?.origin == DetailOrigin.plugin &&
          encodeDetail(field, there.value, lenient: true).text != text;
    });
  }

  /// The usable values of [details] as the library stores them.
  static Map<MissingDetail, String> _stored(BookDetailValues details) => {
    for (final MapEntry(key: field, :value) in details.byField.entries)
      field: ?encodeDetail(field, value, lenient: true).text,
  };

  static String _cut(String text, int max) {
    final runes = text.runes;
    return runes.length <= max ? text : String.fromCharCodes(runes.take(max));
  }
}
