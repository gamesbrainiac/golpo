// A fake of the Review chapter matches screen's port (task 3.9): holds rows
// and answers edits with the matcher's own rule (`correctMatch`), records the
// calls and lets a test hold an edit open or fail a load.
import 'dart:async';

import 'package:golpo/features/companion_text/review/review_port.dart';
import 'package:golpo_core/golpo_core.dart';

/// [n] numbered titles ("Chapter 1" ...).
List<String> numberedTitles(int n, [String prefix = 'Chapter']) => [
  for (var i = 1; i <= n; i++) '$prefix $i',
];

/// One automatic row per audio chapter: audio i matched to text i while
/// [text] < [textCount]; indexes in [uncertain] are uncertain, in [manual]
/// manual, in [none] unmatched.
List<MatchRow> reviewRows(
  int audioCount, {
  int? textCount,
  Set<int> uncertain = const {},
  Set<int> manual = const {},
  Set<int> none = const {},
}) => [
  for (var i = 0; i < audioCount; i++)
    if (none.contains(i) || i >= (textCount ?? audioCount))
      MatchRow(
        audio: i,
        text: null,
        confidence: 0,
        uncertain: false,
        manual: manual.contains(i),
      )
    else
      MatchRow(
        audio: i,
        text: i,
        confidence: manual.contains(i) ? 1 : 0.9,
        uncertain: uncertain.contains(i) && !manual.contains(i),
        manual: manual.contains(i),
      ),
];

MatchMeta reviewMeta({
  required List<String> audioTitles,
  required List<String> textTitles,
  bool orderOnly = false,
  bool noChapters = false,
  bool overLimit = false,
}) => MatchMeta(
  fingerprint: 'fp',
  textId: 't1',
  orderOnly: orderOnly,
  noChapters: noChapters,
  overLimit: overLimit,
  audioTitles: audioTitles,
  textTitles: textTitles,
);

final class FakeReviewPort implements ChapterMatchReviewPort {
  FakeReviewPort({
    required this.rows,
    required this.meta,
    List<MatchRow>? automatic,
    this.header_ = const ChapterReviewHeader(
      bookTitle: 'The Test Book',
      textTitle: 'Test Book (EPUB)',
    ),
  }) : automatic =
           automatic ??
           [
             for (final r in rows)
               MatchRow(
                 audio: r.audio,
                 text: r.text,
                 confidence: r.text == null ? 0 : 0.9,
                 uncertain: r.uncertain,
                 manual: false,
               ),
           ];

  List<MatchRow> rows;
  MatchMeta meta;

  /// What "reset" restores (all rows automatic).
  List<MatchRow> automatic;
  final ChapterReviewHeader header_;

  /// Dropped manual rows the next load reports.
  int dropped = 0;

  /// Makes `load` throw while set.
  Object? loadError;

  /// Makes the next edit throw this.
  Object? editError;

  /// When set, edits wait for it.
  Completer<void>? hold;

  final calls = <String>[];
  final _changes = StreamController<void>.broadcast();

  MatchSnapshot get snapshot => MatchSnapshot(
    StoredMatches(rows: rows, meta: meta),
    meta.textTitles.length,
  );

  /// Something changed underneath (the screen loads again).
  void emitChange() => _changes.add(null);

  @override
  Future<ChapterReviewHeader> header(String bookId) async => header_;

  @override
  Future<MatchResult> load(String bookId) async {
    calls.add('load');
    final error = loadError;
    if (error != null) throw error;
    final d = dropped;
    dropped = 0;
    return MatchResult(
      MatchStatus.unchanged,
      snapshot: snapshot,
      dropped: [
        for (var i = 0; i < d; i++)
          DroppedManualRow(
            audioIndex: i,
            textIndex: i,
            audioTitle: null,
            textTitle: null,
            reason: DropReason.textChapterGone,
          ),
      ],
    );
  }

  Future<MatchEdit> _edit(int audio, int? text) async {
    await hold?.future;
    final error = editError;
    if (error != null) {
      editError = null;
      throw error;
    }
    final before = rows;
    rows = correctMatch(StoredMatches(rows: rows, meta: meta), audio, text);
    return MatchEdit(
      snapshot,
      audio,
      MatchUndo(
        before: before,
        after: rows,
        fingerprint: meta.fingerprint,
        textId: meta.textId,
      ),
    );
  }

  @override
  Future<MatchSnapshot> undo(String bookId, MatchUndo undo) async {
    calls.add('undo');
    await hold?.future;
    final error = editError;
    if (error != null) {
      editError = null;
      throw error;
    }
    if (!undo.fits(StoredMatches(rows: rows, meta: meta))) {
      throw const MatchEditException(MatchEditProblem.undoExpired);
    }
    rows = [...undo.before];
    return snapshot;
  }

  @override
  Future<MatchEdit> setTextChapter(String bookId, int audio, int text) {
    calls.add('set:$audio:$text');
    return _edit(audio, text);
  }

  @override
  Future<MatchEdit> setNoMatch(String bookId, int audio) {
    calls.add('none:$audio');
    return _edit(audio, null);
  }

  @override
  Future<MatchResult> reset(String bookId) async {
    calls.add('reset');
    await hold?.future;
    rows = [...automatic];
    return MatchResult(MatchStatus.rematched, snapshot: snapshot);
  }

  @override
  Stream<void> changes(String bookId) => _changes.stream;
}
