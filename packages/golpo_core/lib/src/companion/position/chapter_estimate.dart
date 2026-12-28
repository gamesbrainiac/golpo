/// What the reader and the follow controller ask for: a ready estimate of one
/// audio chapter (add-companion-texts task 3.19, design D16).
///
/// [buildChapterEstimate] is pure: the word index, the audio chapter's facts,
/// the matched text chapter, the whole-book flag and the correction points go
/// in, one [ChapterEstimate] comes out, whatever the case (proportional,
/// corrected, very short chapter, whole-book, or no estimate with a reason).
/// [ChapterEstimateSource] reads the flag and the points (the user's own and
/// those found by listening, see [mergeAnchors]) from the library database and
/// rebuilds the estimate when any of them changes. No engine, no
/// files.
library;

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../link/link_types.dart' show TextCorrectionPoint;
import '../matching/audio_chapters.dart' show AudioChapterOrigin;
import 'body_word_space.dart';
import 'correction_points.dart';
import 'heard_points.dart';
import 'position_map.dart';
import 'word_index.dart';

/// How an audio chapter is estimated.
enum EstimateKind {
  /// No estimate and no marker; see [ChapterEstimate.reason].
  none,

  /// The chapter by word proportion, no usable correction point.
  proportional,

  /// Piecewise linear through the chapter's correction points of either kind.
  corrected,

  /// A very short chapter: the reader shows the chapter start and never
  /// scrolls inside it.
  startOnly,

  /// The one-file audiobook without chapters, opted in: the whole audio over
  /// the text body (through its correction points when it has any).
  wholeBook,
}

/// An estimated place in the text.
final class EstimatedPosition {
  /// A position.
  const EstimatedPosition({
    required this.chapter,
    required this.block,
    required this.word,
    required this.blockFraction,
  });

  /// The text chapter's index in `WordIndex.chapters`.
  final int chapter;

  /// The block of that chapter's full block list.
  final int block;

  /// The counted word, 1-based: in the chapter, or over the whole body for a
  /// whole-book estimate.
  final int word;

  /// How far through [block] the position is, in `[0, 1]`.
  final double blockFraction;

  @override
  bool operator ==(Object other) =>
      other is EstimatedPosition &&
      other.chapter == chapter &&
      other.block == block &&
      other.word == word &&
      other.blockFraction == blockFraction;

  @override
  int get hashCode => Object.hash(chapter, block, word, blockFraction);

  @override
  String toString() => 'EstimatedPosition(chapter $chapter, block $block)';
}

/// The estimate of one audio chapter, ready to ask.
final class ChapterEstimate {
  const ChapterEstimate._({
    required this.kind,
    this.reason,
    this.map,
    this.matchedChapter,
    this.space,
    this.body,
    this.points = 0,
  });

  /// How the chapter is estimated.
  final EstimateKind kind;

  /// Why there is no marker ([EstimateKind.none] and
  /// [EstimateKind.startOnly]); null otherwise.
  final NoEstimateReason? reason;

  /// The map behind [at] and [msOfBlock]: null for [EstimateKind.none].
  final PositionMap? map;

  /// The text chapter (index in `WordIndex.chapters`) the audio chapter is
  /// matched to; null for whole-book and for no estimate without a match.
  /// For [EstimateKind.startOnly] it is the chapter whose start the reader
  /// shows.
  final int? matchedChapter;

  /// The word space the map runs over: the matched chapter, or the body.
  final BlockWordSpace? space;

  /// The body space of a whole-book estimate.
  final BodyWordSpace? body;

  /// How many correction points the estimate passes through, the user's own
  /// and those found by listening.
  final int points;

  /// Whether the reader shows a marker and may auto-scroll.
  bool get hasEstimate => map != null && map!.hasEstimate;

  /// Where audio position [positionMs] is in the text, or null when there is
  /// no estimate or the chapter only shows its start. [positionMs] is
  /// chapter-relative (whole-book: relative to the start of the audio).
  EstimatedPosition? at(int positionMs) {
    final e = map?.estimate(positionMs);
    if (e == null) return null;
    final body = this.body;
    if (body == null) {
      return EstimatedPosition(
        chapter: matchedChapter!,
        block: e.block,
        word: e.word,
        blockFraction: e.blockFraction,
      );
    }
    final where = body.locate(e.block)!;
    return EstimatedPosition(
      chapter: where.chapter,
      block: where.block,
      word: e.word,
      blockFraction: e.blockFraction,
    );
  }

  /// How much of its block the place [at] passes in a second of audio at
  /// [positionMs] (a fraction of the block, as `blockFraction`): the pace the
  /// margin marker grows at. 0 when [at] gives no place.
  double blockPaceAt(int positionMs) {
    final map = this.map;
    final e = map?.estimate(positionMs);
    if (map == null || e == null) return 0;
    return map.paceAt(positionMs) * 1000 / space!.wordsInBlock(e.block);
  }

  int _flat(int chapter, int block) {
    final body = this.body;
    if (body != null) return body.flatBlock(chapter, block);
    final space = this.space;
    if (space == null || chapter != matchedChapter) return -1;
    return block >= 0 && block < space.blockCount ? block : -1;
  }

  /// The audio position of block [block] of text chapter [chapter]: the
  /// inverse of [at], for "Listen from about here" (through the correction
  /// points). -1 when there is no estimate, [chapter] is not covered or the
  /// block is out of range; 0 for a [EstimateKind.startOnly] chapter.
  int msOfBlock(int chapter, int block) {
    final map = this.map;
    if (map == null) return -1;
    final flat = _flat(chapter, block);
    return flat < 0 ? -1 : map.msOfBlock(flat);
  }

  /// The counted word an "I'm hearing this" on block [block] of [chapter]
  /// stores: the block's first word, in the numbering [at] reports (whole-book:
  /// over the body). -1 when the block has no counted words or is not covered.
  int firstWordOfBlock(int chapter, int block) {
    final space = this.space;
    final flat = _flat(chapter, block);
    if (space == null || flat < 0 || space.wordsInBlock(flat) == 0) return -1;
    return space.startOfBlock(flat) + 1;
  }

  /// The block number the store keeps as `textBlock` for [block] of
  /// [chapter]: the chapter's own block, or the flat body block for a
  /// whole-book estimate. -1 when not covered.
  int storedBlock(int chapter, int block) => _flat(chapter, block);
}

/// The estimate of audio chapter [audioChapter] of a book.
///
/// - [index] is the linked text's word index, or null when it is not
///   available (no estimate, [NoEstimateReason.noIndex]).
/// - [origin] says whether the audio has chapters ([AudioChapterOrigin]); a
///   [AudioChapterOrigin.wholeBook] book is one chapter spanning the whole
///   audio, and is estimated only when [wholeBook] is on (the per-book
///   opt-in), over the text body with front and back matter chapters left
///   out. [textChapter] is ignored then.
/// - Otherwise [textChapter] is the matched text chapter's index in
///   `index.chapters`, or null when the chapter is unmatched (no estimate,
///   [NoEstimateReason.unmatched]).
/// - [points] are the chapter's stored correction points ([audioChapter]'s
///   own); they are sanitised, never trusted.
ChapterEstimate buildChapterEstimate({
  required WordIndex? index,
  required AudioChapterOrigin origin,
  required int durationMs,
  required int? textChapter,
  bool wholeBook = false,
  Iterable<TextCorrectionPoint> points = const [],
}) {
  if (index == null) {
    return const ChapterEstimate._(
      kind: EstimateKind.none,
      reason: NoEstimateReason.noIndex,
    );
  }
  if (origin == AudioChapterOrigin.wholeBook) {
    if (!wholeBook) {
      return const ChapterEstimate._(
        kind: EstimateKind.none,
        reason: NoEstimateReason.wholeBookOff,
      );
    }
    final body = index.bodySpace;
    final map = PositionMap.withCorrections(
      chapter: body,
      durationMs: durationMs,
      points: points,
      veryShortRule: false,
    );
    return ChapterEstimate._(
      kind: map.hasEstimate ? EstimateKind.wholeBook : EstimateKind.none,
      reason: map.noEstimate,
      map: map,
      space: body,
      body: body,
      points: map.correctionAnchors,
    );
  }
  if (textChapter == null ||
      textChapter < 0 ||
      textChapter >= index.chapters.length) {
    return const ChapterEstimate._(
      kind: EstimateKind.none,
      reason: NoEstimateReason.unmatched,
    );
  }
  final chapter = index.chapters[textChapter];
  final map = PositionMap.withCorrections(
    chapter: chapter,
    durationMs: durationMs,
    points: points,
  );
  final EstimateKind kind;
  if (map.noEstimate == NoEstimateReason.veryShort) {
    kind = EstimateKind.startOnly;
  } else if (!map.hasEstimate) {
    kind = EstimateKind.none;
  } else {
    kind = map.correctionAnchors > 0
        ? EstimateKind.corrected
        : EstimateKind.proportional;
  }
  return ChapterEstimate._(
    kind: kind,
    reason: map.noEstimate,
    map: map,
    matchedChapter: textChapter,
    space: chapter,
    points: map.correctionAnchors,
  );
}

/// The per-book whole-book estimate switch, stored with the link (column
/// `whole_book_estimate` of `companion_texts`, task 1.2): off by default,
/// remembered per book, kept across restarts, backup and unlink with Keep file
/// (the text row keeps it), and independent of the correction points, which
/// turning it off keeps.
final class WholeBookEstimateStore {
  /// The store over [db].
  WholeBookEstimateStore(this._db);

  final LibraryDatabase _db;

  /// Whether the switch is on for [bookId]; false when the book has no
  /// linked text.
  Future<bool> isOn(String bookId) async {
    final row = await (_db.select(
      _db.companionTexts,
    )..where((t) => t.bookId.equals(bookId))).getSingleOrNull();
    return row?.wholeBookEstimate ?? false;
  }

  /// [isOn] as a stream: emits the current value, then again on every change.
  Stream<bool> watch(String bookId) =>
      (_db.select(_db.companionTexts)..where((t) => t.bookId.equals(bookId)))
          .watchSingleOrNull()
          .map((row) => row?.wholeBookEstimate ?? false)
          .distinct();

  /// Turns the switch on or off for [bookId]. Returns false (changing
  /// nothing) when the book has no linked text.
  Future<bool> set(String bookId, {required bool on}) async {
    final n =
        await (_db.update(_db.companionTexts)
              ..where((t) => t.bookId.equals(bookId)))
            .write(CompanionTextsCompanion(wholeBookEstimate: Value(on)));
    return n > 0;
  }
}

/// Builds [ChapterEstimate]s from the library database and keeps them
/// current.
final class ChapterEstimateSource {
  /// A source over [db].
  ChapterEstimateSource(this._db)
    : _points = CorrectionPointStore(_db),
      _heard = HeardPointStore(_db),
      _flag = WholeBookEstimateStore(_db);

  final LibraryDatabase _db;
  final CorrectionPointStore _points;
  final HeardPointStore _heard;
  final WholeBookEstimateStore _flag;

  /// The estimate of audio chapter [audioChapter] of [bookId] now. The
  /// correction points are those stored for [audioChapter] (a whole-book
  /// audiobook has the single chapter 0), and with them the places found by
  /// listening that agree with every one of them.
  Future<ChapterEstimate> estimate({
    required String bookId,
    required int audioChapter,
    required WordIndex? index,
    required AudioChapterOrigin origin,
    required int durationMs,
    required int? textChapter,
  }) async => buildChapterEstimate(
    index: index,
    origin: origin,
    durationMs: durationMs,
    textChapter: textChapter,
    wholeBook: await _flag.isOn(bookId),
    points: mergeAnchors(
      await _points.pointsFor(bookId, audioChapter),
      await _heard.pointsFor(bookId, audioChapter),
    ),
  );

  /// [estimate] again whenever the book's points of either kind or its switch
  /// change (and once at the start). When the chapter's match changes the
  /// matcher discards that chapter's points, which emits here too; a caller
  /// whose match input ([textChapter], [durationMs]) changes calls this
  /// again with the new inputs.
  Stream<ChapterEstimate> watch({
    required String bookId,
    required int audioChapter,
    required WordIndex? index,
    required AudioChapterOrigin origin,
    required int durationMs,
    required int? textChapter,
  }) => _db
      .customSelect(
        'SELECT 1',
        readsFrom: {
          _db.textCorrectionPoints,
          _db.textHeardPoints,
          _db.companionTexts,
        },
      )
      .watch()
      .asyncMap(
        (_) => estimate(
          bookId: bookId,
          audioChapter: audioChapter,
          index: index,
          origin: origin,
          durationMs: durationMs,
          textChapter: textChapter,
        ),
      );
}
