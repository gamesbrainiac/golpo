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
///
/// The user starts a lookup with [BookEnrichmentService.lookUp]. It follows
/// the same rules, takes its turn before waiting imports, also covers books
/// that came through a plugin, and says how it ended.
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

/// How a lookup the user started ended for one book.
enum BookLookupOutcome {
  /// At least one missing detail was filled.
  filled,

  /// Nothing was sure enough; matches are kept for the user to choose.
  needsChoice,

  /// The plugins answered, but not with anything the book lacks.
  nothingFound,

  /// The book lacks nothing a plugin could give, so no plugin was asked.
  nothingMissing,

  /// No plugin gave an answer.
  failed,

  /// The book is no longer in the library.
  gone,
}

/// The answer of [BookEnrichmentService.lookUp].
final class BookLookup {
  const BookLookup(
    BookLookupOutcome this.outcome, {
    this.signInNeeded = const {},
  }) : wait = null;

  /// A plugin asked to wait; the book is not done yet.
  const BookLookup.wait(
    ({String pluginId, Duration time}) this.wait, {
    this.signInNeeded = const {},
  }) : outcome = null;

  /// Null only when [wait] is set.
  final BookLookupOutcome? outcome;

  /// Which plugin asked to wait and for how long; look the book up again
  /// afterwards.
  final ({String pluginId, Duration time})? wait;

  /// The plugins that could not answer because the user is not signed in.
  final Set<String> signInNeeded;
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

  final Queue<Future<void> Function()> _queue = Queue();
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
      if (!_queued.add(id)) continue;
      _queue.add(() async {
        try {
          await _enrich(id);
        } on Object catch (error, stack) {
          onError?.call(error, stack);
        }
        _queued.remove(id);
        _finished.add(id);
      });
    }
    _running ??= _drain();
  }

  /// Looks up [bookId] because the user asked for it, before any import that
  /// waits, and completes when its findings are stored. Never throws.
  ///
  /// With [only] no other plugin is asked. With [onlyMissing] nothing is sent
  /// for a book that lacks nothing. With [mayWait] a plugin that asks to wait
  /// ends the lookup with [BookLookup.wait], and other books can be looked up
  /// meanwhile; without it that plugin counts as one that did not answer.
  Future<BookLookup> lookUp(
    String bookId, {
    Set<String>? only,
    bool onlyMissing = false,
    bool mayWait = false,
  }) {
    final done = Completer<BookLookup>();
    _queue.addFirst(() async {
      BookLookup result;
      try {
        result = await _enrich(
          bookId,
          byUser: true,
          only: only,
          onlyMissing: onlyMissing,
          mayWait: mayWait,
        );
      } on Object catch (error, stack) {
        onError?.call(error, stack);
        result = const BookLookup(BookLookupOutcome.failed);
      }
      _finished.add(bookId);
      done.complete(result);
    });
    _running ??= _drain();
    return done.future;
  }

  /// Adds the details of the kept candidate [candidateId] of [pluginId] that
  /// the user chose for [bookId]. The user's edits and the file's values stay,
  /// also a field the user cleared. What a plugin filled before gives way: the
  /// choice says which recording this is, so details of another one go, even
  /// where the chosen one says nothing. Title, author and cover are the
  /// caller's. False when the candidate is no longer kept.
  Future<bool> applyChoice(
    String bookId,
    String pluginId,
    String candidateId,
  ) async {
    final record = await store.load(bookId, pluginId);
    final chosen = record?.candidates
        .where((c) => c.id == candidateId)
        .firstOrNull;
    if (chosen == null) return false;
    final details = detailValuesOf(chosen, now: now());
    final offered = _stored(details).keys.toSet();
    await library.fillMissingDetails(
      bookId,
      details: details,
      source: DetailSource.plugin(pluginId),
      replacingPlugins: {
        ...offered,
        if (offered.any(editionDetails.contains)) ...editionDetails,
      },
    );
    return true;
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
        await _queue.removeFirst()();
      }
    } finally {
      _running = null;
    }
  }

  Future<BookLookup> _enrich(
    String bookId, {
    bool byUser = false,
    Set<String>? only,
    bool onlyMissing = false,
    bool mayWait = false,
  }) async {
    final found = await library.getBook(bookId);
    // Replaced books are not looked up, and plugin-acquired ones only when the
    // user asks (W10).
    if (found == null || (!byUser && found.book.sourceId != null)) {
      return const BookLookup(BookLookupOutcome.gone);
    }
    final item = found.book;
    final known = await library.getMetadata(bookId);
    if (onlyMissing && known != null && !_lacksSomething(known)) {
      return const BookLookup(BookLookupOutcome.nothingMissing);
    }
    final author = item.author?.trim();
    final query = PluginMetadataQuery(
      title: _cut(item.title, maxGatewayMetadataTitleChars),
      authors: [
        if (author != null && author.isNotEmpty)
          _cut(author, maxGatewayMetadataPersonChars),
      ],
      isbn: known?.isbn.value,
    );
    final audioMs = _audioLengthMs(found.files);
    // Confident answers of sources that gave no length, best candidate first.
    final withoutLength = <(String, List<PluginMetadataCandidate>)>[];
    final signIn = <String>{};
    var answered = false;
    var choice = false;
    for (final pluginId in await plugins.metadataPluginIds()) {
      if (only != null && !only.contains(pluginId)) continue;
      // The user's own lookup asks again; the gateway keeps a plugin that
      // must wait from being called.
      if (!byUser && _rateLimited.contains(pluginId)) continue;
      final GatewayResult<List<PluginMetadataCandidate>> result;
      try {
        result = await lookup(pluginId, query);
      } on Object {
        await store.save(bookId, pluginId, EnrichmentState.unavailable, []);
        continue;
      }
      switch (result) {
        case GatewayFailure(:final code, :final error):
          if (code == GatewayErrorCode.authRequired) signIn.add(pluginId);
          if (code == GatewayErrorCode.rateLimited) {
            if (mayWait) {
              final seconds = error.retryAfterSeconds;
              return BookLookup.wait((
                pluginId: pluginId,
                time: seconds == null
                    ? gatewayDefaultBackoff
                    : Duration(seconds: seconds),
              ), signInNeeded: signIn);
            }
            if (!byUser) _rateLimited.add(pluginId);
          }
          await store.save(bookId, pluginId, EnrichmentState.unavailable, []);
        case GatewaySuccess(:final value):
          answered = true;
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
          final filled = best == null
              ? null
              : await _applyAll(bookId, pluginId, best);
          await store.save(
            bookId,
            pluginId,
            filled != null
                ? EnrichmentState.applied
                : EnrichmentState.needsChoice,
            kept,
          );
          if (filled == null) {
            choice = true;
            continue;
          }
          // The book is filled; later plugins add nothing.
          final rest = await _settle(bookId, withoutLength, fill: false);
          return BookLookup(
            filled
                ? BookLookupOutcome.filled
                : choice || rest.choice
                ? BookLookupOutcome.needsChoice
                : BookLookupOutcome.nothingFound,
            signInNeeded: signIn,
          );
      }
    }
    final rest = await _settle(bookId, withoutLength, fill: true);
    return BookLookup(
      choice || rest.choice
          ? BookLookupOutcome.needsChoice
          : rest.filled
          ? BookLookupOutcome.filled
          : answered
          ? BookLookupOutcome.nothingFound
          : BookLookupOutcome.failed,
      signInNeeded: signIn,
    );
  }

  /// Whether [known] lacks a detail a plugin can give. A field the user
  /// cleared is not lacking, and no candidate has an ISBN.
  static bool _lacksSomething(BookMetadata known) => MissingDetail.values.any(
    (field) =>
        field != MissingDetail.isbn &&
        known[field].value == null &&
        !known[field].isCleared,
  );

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

  /// Fills everything the book lacks from [best] and says whether that was
  /// anything. Null, with nothing filled, when an earlier lookup filled the
  /// book from another edition.
  Future<bool?> _applyAll(
    String bookId,
    String pluginId,
    PluginMetadataCandidate best,
  ) async {
    final known = await library.getMetadata(bookId);
    final details = detailValuesOf(best, now: now());
    if (known != null && _isOtherEdition(known, details)) return null;
    final fields = await library.fillMissingDetails(
      bookId,
      author: authorLineOf(best),
      details: details,
      source: DetailSource.plugin(pluginId),
    );
    final cover = await _fillCover(bookId, pluginId, best);
    return cover || fields.isNotEmpty;
  }

  /// Ends the lookups whose source gave no length: with [fill] their best
  /// candidate gives a missing author and cover. What they offer beyond that
  /// and the book still lacks is left for the user to choose. Says whether
  /// anything was filled and whether anything is left to choose.
  Future<({bool filled, bool choice})> _settle(
    String bookId,
    List<(String, List<PluginMetadataCandidate>)> answers, {
    required bool fill,
  }) async {
    var filled = false;
    var choice = false;
    for (final (pluginId, kept) in answers) {
      final best = kept.first;
      if (fill) {
        final fields = await library.fillMissingDetails(
          bookId,
          author: authorLineOf(best),
          source: DetailSource.plugin(pluginId),
        );
        final cover = await _fillCover(bookId, pluginId, best);
        if (cover || fields.isNotEmpty) filled = true;
      }
      final known = await library.getMetadata(bookId);
      final offersMore =
          known != null &&
          _stored(detailValuesOf(best, now: now())).keys.any(
            (field) => known[field].value == null && !known[field].isCleared,
          );
      if (offersMore) choice = true;
      await store.save(
        bookId,
        pluginId,
        offersMore ? EnrichmentState.needsChoice : EnrichmentState.applied,
        kept,
      );
    }
    return (filled: filled, choice: choice);
  }

  Future<bool> _fillCover(
    String bookId,
    String pluginId,
    PluginMetadataCandidate best,
  ) async {
    final url = best.details.item.coverUrl;
    final fetcher = covers;
    // Through the producing plugin's allowlist; never throws.
    return url != null &&
        fetcher != null &&
        await fetcher.fillCover(library, bookId, pluginId, url);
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
