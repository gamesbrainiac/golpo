/// Chapter matches and points of a book that loses all but one of its copies
/// (add-search-and-downloads task 4.10, design D18). Everything here is keyed
/// by audio chapter INDEX, so it has to be written again when chapters go.
library;

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import '../link/link_types.dart' show TextCorrectionPoint;
import '../position/correction_points.dart';
import 'match_store.dart';

/// Moves the matches, the listener's correction points and the places found
/// by listening of [bookId] to copy [kept] of [copies] equal runs of
/// [length] chapters. [keptLengthsMs] are the chapter lengths of the kept
/// copy. Runs inside the caller's transaction.
///
/// The automatic rows come from the copy with more matched chapters (the kept
/// one on a tie). A manual row of any copy wins over them: the kept copy's
/// before the others', a row with a text chapter before "No match". The
/// fingerprint is cleared, so the next `ChapterMatcher.ensure` matches again
/// around the manual rows. Points stay where the chapter keeps the text
/// chapter they were made for.
Future<void> mergeCopyMatches(
  LibraryDatabase db, {
  required String bookId,
  required int copies,
  required int length,
  required int kept,
  required List<int> keptLengthsMs,
}) async {
  final store = ChapterMatchStore(db);
  final stored = await store.read(bookId);
  final rows = {for (final r in stored?.rows ?? const <MatchRow>[]) r.audio: r};
  final order = [
    kept,
    for (var c = 0; c < copies; c++)
      if (c != kept) c,
  ];
  MatchRow? at(int copy, int i) => rows[copy * length + i];
  int matched(int copy) => [
    for (var i = 0; i < length; i++)
      if (at(copy, i)?.text != null) i,
  ].length;
  var base = kept;
  for (final c in order) {
    if (matched(c) > matched(base)) base = c;
  }
  final next = <MatchRow>[];
  for (var i = 0; i < length; i++) {
    final manual = [
      for (final c in order)
        if (at(c, i) case final row? when row.manual) row,
    ];
    final row =
        manual.where((r) => r.text != null).firstOrNull ??
        manual.firstOrNull ??
        at(base, i);
    if (row == null) continue;
    next.add(
      MatchRow(
        audio: i,
        text: row.text,
        confidence: row.confidence,
        uncertain: row.uncertain,
        manual: row.manual,
      ),
    );
  }
  final text = {for (final r in next) r.audio: r.text};

  Future<Map<int, List<TextCorrectionPoint>>> pointsOf(
    Future<List<TextCorrectionPoint>> Function() read,
  ) async {
    final out = <int, List<TextCorrectionPoint>>{};
    for (final p in await read()) {
      final chapter = audioChapterIndexOf(p.audioChapterId);
      if (chapter == null || chapter >= copies * length) continue;
      final i = chapter % length;
      if (rows[chapter]?.text != text[i]) continue;
      (out[i] ??= []).add(
        TextCorrectionPoint(
          bookId: bookId,
          audioChapterId: audioChapterIdOf(i),
          audioMs: p.audioMs < keptLengthsMs[i] ? p.audioMs : keptLengthsMs[i],
          textBlock: p.textBlock,
          wordOffset: p.wordOffset,
          createdAt: p.createdAt,
        ),
      );
    }
    // The newer of two points that contradict each other wins, as always.
    return out.map((i, points) {
      points.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      return MapEntry(
        i,
        points.fold(<TextCorrectionPoint>[], insertCorrection),
      );
    });
  }

  final own = await pointsOf(
    () async => [
      for (final r in await (db.select(
        db.textCorrectionPoints,
      )..where((t) => t.bookId.equals(bookId))).get())
        TextCorrectionPoint(
          bookId: r.bookId,
          audioChapterId: r.audioChapterId,
          audioMs: r.audioMs,
          textBlock: r.textBlock,
          wordOffset: r.wordOffset,
          createdAt: r.createdAt,
        ),
    ],
  );
  final heard = await pointsOf(
    () async => [
      for (final r in await (db.select(
        db.textHeardPoints,
      )..where((t) => t.bookId.equals(bookId))).get())
        TextCorrectionPoint(
          bookId: r.bookId,
          audioChapterId: r.audioChapterId,
          audioMs: r.audioMs,
          textBlock: r.textBlock,
          wordOffset: r.wordOffset,
          createdAt: r.createdAt,
        ),
    ],
  );
  await CorrectionPointStore(db).clearBook(bookId);
  await db.batch((b) {
    for (final p in own.values.expand((l) => l)) {
      b.insert(
        db.textCorrectionPoints,
        TextCorrectionPointsCompanion.insert(
          bookId: bookId,
          audioChapterId: p.audioChapterId,
          audioMs: p.audioMs,
          textBlock: p.textBlock,
          wordOffset: p.wordOffset,
          createdAt: p.createdAt,
        ),
      );
    }
    for (final MapEntry(key: i, value: points) in heard.entries) {
      for (final p in points) {
        // The listener's own points always win over the found ones.
        if (!(own[i] ?? const []).every((o) => correctionsAgree(o, p))) {
          continue;
        }
        b.insert(
          db.textHeardPoints,
          TextHeardPointsCompanion.insert(
            bookId: bookId,
            audioChapterId: p.audioChapterId,
            audioMs: p.audioMs,
            textBlock: p.textBlock,
            wordOffset: p.wordOffset,
            createdAt: p.createdAt,
          ),
        );
      }
    }
  });

  if (stored == null) return;
  final meta = stored.meta;
  if (meta != null && meta.audioTitles.length >= (kept + 1) * length) {
    await store.writeIn(
      bookId,
      next,
      MatchMeta(
        fingerprint: '',
        textId: meta.textId,
        orderOnly: meta.orderOnly,
        noChapters: meta.noChapters,
        overLimit: meta.overLimit,
        audioTitles: meta.audioTitles.sublist(
          kept * length,
          (kept + 1) * length,
        ),
        textTitles: meta.textTitles,
        shiftDismissed: meta.shiftDismissed,
      ),
    );
    return;
  }
  // Rows without usable details count as stale: they are matched again.
  await store.clear(bookId);
  await db.batch((b) {
    b.insertAll(db.textChapterMatches, [
      for (final r in next)
        TextChapterMatchesCompanion.insert(
          bookId: bookId,
          audioChapterIndex: r.audio,
          textChapterIndex: Value(r.text),
          origin: r.manual ? 'manual' : 'auto',
          confidence: r.confidence,
        ),
    ]);
  });
}
