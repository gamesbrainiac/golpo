/// Computing, keeping and editing the chapter matches of a book
/// (add-companion-texts task 3.7, design D8).
///
/// [ChapterMatcher.ensure] is cheap when nothing changed: it reads the audio
/// chapter titles and the text's chapter titles, hashes them with the
/// algorithm version and compares with the fingerprint stored with the
/// matches; only a difference (or no matches) runs the alignment. A re-match
/// carries the user's manual rows over (see `carryManualRows`) and aligns the
/// automatic rows around them; manual rows whose chapters are gone are
/// reported in [MatchResult.dropped].
///
/// Every operation on one book runs one after the other; operations on
/// different books run together. The matches belong to the book's linked
/// text: with no linked text nothing is computed and stored rows (preserved
/// by an unlink with "Keep file") are left alone.
library;

import 'dart:async';

import '../../../library/db/library_database.dart';
import '../ingest/limits.dart';
import '../link/companion_text_opener.dart';
import '../link/link_types.dart';
import '../position/correction_points.dart';
import 'align.dart';
import 'audio_chapters.dart';
import 'match_store.dart';
import 'rematch.dart';

/// The chapter titles of a stored text, in reading order.
abstract interface class TextChapterTitles {
  /// The titles of text [textId], or null when it cannot be read.
  Future<List<String>?> titlesOf(String textId);
}

/// [TextChapterTitles] over the reader's opener (which rebuilds a missing
/// cache).
final class OpenerTextChapterTitles implements TextChapterTitles {
  /// Creates the adapter.
  const OpenerTextChapterTitles(this._opener);

  final CompanionTextOpener _opener;

  @override
  Future<List<String>?> titlesOf(String textId) async {
    try {
      final opened = await _opener.open(textId);
      if (opened is! CompanionTextOpened) return null;
      return [for (final c in opened.text.manifest.chapters) c.title];
    } on Object {
      return null;
    }
  }
}

/// The alignment function (replaceable to count runs in tests).
typedef AlignFunction = ChapterAlignment Function(
  List<String> audioTitles,
  List<String> textTitles, {
  bool singleFileWithoutChapters,
  Map<int, int?> fixed,
});

/// What [ChapterMatcher.ensure] did.
enum MatchStatus {
  /// No matches existed; they were computed.
  computed,

  /// The inputs changed; matches were recomputed.
  rematched,

  /// Nothing changed; nothing ran.
  unchanged,

  /// The book has no linked text.
  noText,

  /// The audiobook's chapters could not be read.
  noAudioChapters,

  /// The text's chapter list could not be read.
  textUnavailable,
}

/// The matches of a book as the card and the review screen show them.
class MatchSnapshot {
  /// Creates a snapshot.
  MatchSnapshot(this.stored, this.textChapterCount);

  /// The rows and details.
  final StoredMatches stored;

  /// Number of chapters in the text.
  final int textChapterCount;

  /// One row per audio chapter.
  List<MatchRow> get rows => stored.rows;

  /// "N of M audio chapters matched" and its parts.
  AlignmentSummary get summary => stored.summary;

  /// The audiobook is one file without chapters.
  bool get noChapters => stored.meta?.noChapters ?? false;

  /// A list was over the alignment limit.
  bool get overLimit => stored.meta?.overLimit ?? false;

  /// Text chapters no audio chapter maps to.
  List<int> get unmatchedText {
    final used = {
      for (final r in rows)
        if (r.text != null) r.text,
    };
    return [
      for (var j = 0; j < textChapterCount; j++)
        if (!used.contains(j)) j,
    ];
  }
}

/// The result of [ChapterMatcher.ensure] and [ChapterMatcher.resetToAutomatic].
class MatchResult {
  /// Creates a result.
  const MatchResult(this.status, {this.snapshot, this.dropped = const []});

  /// What happened.
  final MatchStatus status;

  /// The matches after the call; null when [status] says none exist.
  final MatchSnapshot? snapshot;

  /// Manual rows that could not be kept (with their old titles), for the
  /// notice "N manual matches were dropped".
  final List<DroppedManualRow> dropped;

  /// Number of dropped manual rows.
  int get droppedCount => dropped.length;

  /// The notice for the user, or null when nothing was dropped.
  String? get droppedNotice => dropped.isEmpty
      ? null
      : dropped.length == 1
      ? '1 manual match was dropped'
      : '${dropped.length} manual matches were dropped';
}

/// Why a manual edit was refused.
enum MatchEditProblem {
  /// The book has no stored matches (or no readable details).
  notComputed,

  /// The audio index is not a chapter of the stored list.
  audioOutOfRange,

  /// The text index is not a chapter of the stored text.
  textOutOfRange,

  /// Another manual row already uses that text chapter.
  textChapterTaken,
}

/// A refused manual edit.
final class MatchEditException implements Exception {
  /// Creates the exception.
  const MatchEditException(this.problem);

  /// Why.
  final MatchEditProblem problem;

  @override
  String toString() => 'MatchEditException(${problem.name})';
}

/// The outcome of a manual edit.
class MatchEdit {
  /// Creates the outcome.
  const MatchEdit(this.snapshot, this.changedAudio);

  /// The matches after the edit.
  final MatchSnapshot snapshot;

  /// Audio chapters whose text chapter changed (their correction points are
  /// to be discarded by the caller, spec "Correction points are durable").
  final List<int> changedAudio;
}

/// Computes, re-matches and edits the matches of books.
class ChapterMatcher {
  /// Creates the matcher. [align] defaults to [alignChapters].
  ChapterMatcher({
    required LibraryDatabase database,
    required this._audio,
    required this._texts,
    this._align = alignChapters,
  }) : _db = database,
       _store = ChapterMatchStore(database);

  final LibraryDatabase _db;
  final AudioChapterSource _audio;
  final TextChapterTitles _texts;
  final AlignFunction _align;
  final ChapterMatchStore _store;
  final Map<String, Future<void>> _tails = {};

  /// The stored matches of [bookId] (null when none or the book has no
  /// linked text: matches of an unlinked text are not shown).
  Future<MatchSnapshot?> snapshot(String bookId) => _serial(bookId, () async {
    final link = await _linkOf(bookId);
    if (link == null) return null;
    return _snapshotOf(bookId);
  });

  /// Brings the matches of [bookId] up to date: computes them when there are
  /// none, re-matches when the audio chapters, the text's chapters or the
  /// algorithm changed, and does nothing otherwise. Never throws for missing
  /// inputs (see [MatchStatus]).
  Future<MatchResult> ensure(String bookId) =>
      _serial(bookId, () => _ensure(bookId, reset: false));

  /// The hook for `CompanionTextService.onLinked` (compatible with
  /// `ChapterMatchRecomputer`): matches after a link, a restoring relink or
  /// a cache rebuild that swapped the text id.
  Future<void> recomputeAfterLink(
    String bookId,
    CompanionTextLink text,
    bool restored,
  ) async {
    await ensure(bookId);
  }

  /// Discards every manual row and recomputes all rows automatically.
  Future<MatchResult> resetToAutomatic(String bookId) =>
      _serial(bookId, () => _ensure(bookId, reset: true));

  /// Sets the text chapter of audio chapter [audio] as a manual row.
  /// Throws [MatchEditException] when refused.
  Future<MatchEdit> setTextChapter(String bookId, int audio, int text) =>
      _edit(bookId, audio, text);

  /// Sets audio chapter [audio] to "No match" as a manual row.
  Future<MatchEdit> setNoMatch(String bookId, int audio) =>
      _edit(bookId, audio, null);

  Future<MatchEdit> _edit(String bookId, int audio, int? text) => _serial(
    bookId,
    () async {
      final stored = await _store.read(bookId);
      final meta = stored?.meta;
      if (stored == null || meta == null) {
        throw const MatchEditException(MatchEditProblem.notComputed);
      }
      if (audio < 0 || audio >= stored.rows.length) {
        throw const MatchEditException(MatchEditProblem.audioOutOfRange);
      }
      if (text != null && (text < 0 || text >= meta.textTitles.length)) {
        throw const MatchEditException(MatchEditProblem.textOutOfRange);
      }
      final next = [...stored.rows];
      final changed = <int>{};
      if (text != null) {
        for (var i = 0; i < next.length; i++) {
          if (i != audio && next[i].text == text) {
            if (next[i].manual) {
              throw const MatchEditException(MatchEditProblem.textChapterTaken);
            }
            next[i] = MatchRow(
              audio: i,
              text: null,
              confidence: 0,
              uncertain: false,
              manual: false,
            );
            changed.add(i);
          }
        }
      }
      if (next[audio].text != text) changed.add(audio);
      next[audio] = MatchRow(
        audio: audio,
        text: text,
        confidence: 1,
        uncertain: false,
        manual: true,
      );
      await _db.transaction(() async {
        await _store.writeIn(bookId, next, meta);
        await CorrectionPointStore(_db).discardChapters(bookId, changed);
      });
      final fresh = (await _store.read(bookId))!;
      return MatchEdit(
        MatchSnapshot(fresh, meta.textTitles.length),
        changed.toList()..sort(),
      );
    },
  );

  Future<MatchResult> _ensure(String bookId, {required bool reset}) async {
    final link = await _linkOf(bookId);
    if (link == null) return const MatchResult(MatchStatus.noText);
    final audioList = await _audio.chaptersOf(bookId);
    if (!audioList.isReady) {
      return const MatchResult(MatchStatus.noAudioChapters);
    }
    final rawText = await _texts.titlesOf(link.id);
    if (rawText == null) return const MatchResult(MatchStatus.textUnavailable);

    const cap = CompanionTextLimits.maxStoredMatchChapters;
    const maxChars = CompanionTextLimits.maxMatchTitleChars;
    List<String> clip(Iterable<String> l) => [
      for (final t in l.take(cap))
        t.length > maxChars ? t.substring(0, maxChars) : t,
    ];
    final audioTitles = clip([for (final c in audioList.chapters) c.title]);
    final textTitles = clip(rawText);
    final noChapters = audioList.origin == AudioChapterOrigin.wholeBook;
    final fp = matchFingerprint(
      audioTitles: audioTitles,
      textTitles: textTitles,
      noChapters: noChapters,
    );

    final stored = await _store.read(bookId);
    final meta = stored?.meta;
    if (!reset &&
        stored != null &&
        meta != null &&
        meta.fingerprint == fp &&
        stored.rows.length == audioTitles.length) {
      return MatchResult(
        MatchStatus.unchanged,
        snapshot: MatchSnapshot(stored, meta.textTitles.length),
      );
    }

    var fixed = <int, int?>{};
    var dropped = const <DroppedManualRow>[];
    if (!reset && stored != null) {
      final carry = carryManualRows(
        manual: [for (final r in stored.manualRows) ManualRow(r.audio, r.text)],
        oldAudio: meta?.audioTitles,
        oldText: meta?.textTitles,
        newAudio: audioTitles,
        newText: textTitles,
      );
      fixed = carry.kept;
      dropped = carry.dropped;
    }

    final result = _align(
      audioTitles,
      textTitles,
      singleFileWithoutChapters: noChapters,
      fixed: fixed,
    );
    final rows = <MatchRow>[
      for (var i = 0; i < audioTitles.length; i++) _rowFor(i, result, fixed),
    ];
    final newMeta = MatchMeta(
      fingerprint: fp,
      textId: link.id,
      orderOnly: result.orderOnly,
      noChapters: result.noChapters,
      overLimit: result.overLimit,
      audioTitles: audioTitles,
      textTitles: textTitles,
    );
    await _db.transaction(() async {
      await _store.writeIn(bookId, rows, newMeta);
      if (stored != null) {
        await CorrectionPointStore(_db).discardChapters(bookId, [
          for (var i = 0; i < stored.rows.length; i++)
            if (_matchChanged(stored.rows[i], meta, rows, newMeta)) i,
        ]);
      }
    });
    final fresh = (await _store.read(bookId))!;
    return MatchResult(
      stored == null ? MatchStatus.computed : MatchStatus.rematched,
      snapshot: MatchSnapshot(fresh, textTitles.length),
      dropped: dropped,
    );
  }

  /// Whether audio chapter [old].audio no longer has the same text chapter
  /// (same text, same titles on both sides): its correction points go.
  bool _matchChanged(
    MatchRow old,
    MatchMeta? oldMeta,
    List<MatchRow> rows,
    MatchMeta newMeta,
  ) {
    final i = old.audio;
    if (oldMeta == null || oldMeta.textId != newMeta.textId) return true;
    if (i >= rows.length || rows[i].text != old.text) return true;
    if (i >= oldMeta.audioTitles.length ||
        oldMeta.audioTitles[i] != newMeta.audioTitles[i]) {
      return true;
    }
    final t = old.text;
    if (t == null) return false;
    return t >= oldMeta.textTitles.length ||
        oldMeta.textTitles[t] != newMeta.textTitles[t];
  }

  MatchRow _rowFor(int i, ChapterAlignment result, Map<int, int?> fixed) {
    if (fixed.containsKey(i)) {
      return MatchRow(
        audio: i,
        text: fixed[i],
        confidence: 1,
        uncertain: false,
        manual: true,
      );
    }
    final p = result.pairFor(i);
    if (p == null) {
      return MatchRow(
        audio: i,
        text: null,
        confidence: 0,
        uncertain: false,
        manual: false,
      );
    }
    return MatchRow(
      audio: i,
      text: p.text,
      confidence: p.confidence.clamp(0, 1).toDouble(),
      uncertain: p.uncertain,
      manual: false,
    );
  }

  Future<MatchSnapshot?> _snapshotOf(String bookId) async {
    final stored = await _store.read(bookId);
    if (stored == null) return null;
    return MatchSnapshot(stored, stored.meta?.textTitles.length ?? 0);
  }

  Future<CompanionTextRow?> _linkOf(String bookId) => (_db.select(
    _db.companionTexts,
  )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();

  Future<T> _serial<T>(String bookId, Future<T> Function() body) {
    final previous = _tails[bookId] ?? Future<void>.value();
    final done = Completer<void>();
    final mine = previous.then((_) => done.future);
    _tails[bookId] = mine;
    final result = previous.then((_) => body());
    unawaited(
      result.then<void>((_) {}, onError: (_) {}).whenComplete(() {
        done.complete();
        if (identical(_tails[bookId], mine)) _tails.remove(bookId);
      }),
    );
    return result;
  }
}
