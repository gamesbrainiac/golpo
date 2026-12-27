/// Storage of chapter matches (add-companion-texts task 3.7) over the
/// `text_chapter_matches` table of schema v5 and one `settings` row per book.
///
/// The table holds ONE ROW PER AUDIO CHAPTER of the audiobook the match was
/// computed for: `text_chapter_index` null means unmatched (an automatic
/// "none" or the user's "No match"), `origin` says who decided, `confidence`
/// is the pair score (1 for a manual row, 0 for an unmatched one). What the
/// table has no column for sits in the `settings` row
/// `companion.matches.<book id>` (JSON): the fingerprint the match was
/// computed from, the text it belongs to, the summary flags (order only, no
/// chapters, over limit), the audio indexes of the uncertain pairs, whether
/// the user refused the correction the chapter lengths suggest, and the
/// chapter titles of both lists (so a later re-match can carry manual rows
/// over by title). No schema change: the row is derived data, removed
/// together with the table rows by [PreservedBookData.dropBookDerivedData],
/// kept with them by an unlink with "Keep file", and never part of a backup
/// (the manual rows travel in the `companionTexts` section). Rows without the
/// settings row (a restored backup, an older build) count as stale.
library;

import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../library/db/library_database.dart';
import 'align.dart';

/// Prefix of the `settings` keys that hold the match details.
const String matchMetaPrefix = 'companion.matches.';

/// The `settings` key of [bookId]'s match details.
String matchMetaKey(String bookId) => '$matchMetaPrefix$bookId';

/// One stored row: an audio chapter and its text chapter.
class MatchRow {
  /// Creates a row.
  const MatchRow({
    required this.audio,
    required this.text,
    required this.confidence,
    required this.uncertain,
    required this.manual,
  });

  /// Audio chapter index.
  final int audio;

  /// Text chapter index, or null when unmatched.
  final int? text;

  /// Score in [0, 1].
  final double confidence;

  /// Whether the match needs checking (never for a manual or unmatched row).
  final bool uncertain;

  /// Whether the user made this row.
  final bool manual;

  @override
  bool operator ==(Object other) =>
      other is MatchRow &&
      other.audio == audio &&
      other.text == text &&
      other.confidence == confidence &&
      other.uncertain == uncertain &&
      other.manual == manual;

  @override
  int get hashCode => Object.hash(audio, text, confidence, uncertain, manual);

  @override
  String toString() =>
      'MatchRow($audio -> $text${manual ? ', manual' : ''}'
      '${uncertain ? ', uncertain' : ''})';
}

/// What a stored match was computed from and its summary inputs.
class MatchMeta {
  /// Creates the details.
  const MatchMeta({
    required this.fingerprint,
    required this.textId,
    required this.orderOnly,
    required this.noChapters,
    required this.overLimit,
    required this.audioTitles,
    required this.textTitles,
    this.shiftDismissed = false,
  });

  /// See `matchFingerprint`.
  final String fingerprint;

  /// The text the match belongs to.
  final String textId;

  /// Matching used order only.
  final bool orderOnly;

  /// The audiobook is one file without chapters.
  final bool noChapters;

  /// A list was over the alignment limit.
  final bool overLimit;

  /// Audio titles the match was made against.
  final List<String> audioTitles;

  /// Text chapter titles the match was made against.
  final List<String> textTitles;

  /// The user refused the correction the chapter lengths suggest for this
  /// text (task 3.31): it is not offered again.
  final bool shiftDismissed;

  /// These details with the suggested correction refused.
  MatchMeta withShiftDismissed() => MatchMeta(
    fingerprint: fingerprint,
    textId: textId,
    orderOnly: orderOnly,
    noChapters: noChapters,
    overLimit: overLimit,
    audioTitles: audioTitles,
    textTitles: textTitles,
    shiftDismissed: true,
  );

  /// The JSON stored in the settings row.
  Map<String, Object?> toJson(List<int> uncertain) => {
    'v': 1,
    'fp': fingerprint,
    'textId': textId,
    'orderOnly': orderOnly,
    'noChapters': noChapters,
    'overLimit': overLimit,
    'uncertain': uncertain,
    'audioTitles': audioTitles,
    'textTitles': textTitles,
    if (shiftDismissed) 'shiftDismissed': true,
  };
}

/// Everything stored for one book.
class StoredMatches {
  /// Creates the value.
  StoredMatches({required List<MatchRow> rows, required this.meta})
    : rows = List.unmodifiable(rows);

  /// One row per audio chapter, by audio index.
  final List<MatchRow> rows;

  /// The details, or null when the settings row is missing or unreadable.
  final MatchMeta? meta;

  /// The rows the user made.
  Iterable<MatchRow> get manualRows => rows.where((r) => r.manual);

  /// The summary of the stored rows ([AlignmentSummary.total] is the number
  /// of audio chapters).
  AlignmentSummary get summary => AlignmentSummary(
    matched: rows.where((r) => r.text != null).length,
    total: rows.length,
    toCheck: rows.where((r) => r.text != null && r.uncertain).length,
    orderOnly: meta?.orderOnly ?? false,
  );
}

/// Reads and writes the matches of books. Each write is one transaction.
class ChapterMatchStore {
  /// Creates the store over [db].
  ChapterMatchStore(this._db);

  final LibraryDatabase _db;

  /// The stored matches of [bookId], or null when it has no rows.
  Future<StoredMatches?> read(String bookId) async {
    final rows =
        await (_db.select(_db.textChapterMatches)
              ..where((t) => t.bookId.equals(bookId))
              ..orderBy([(t) => OrderingTerm.asc(t.audioChapterIndex)]))
            .get();
    if (rows.isEmpty) return null;
    final meta = await _readMeta(bookId);
    return StoredMatches(rows: _toRows(rows, meta?.$2), meta: meta?.$1);
  }

  /// Replaces every row of [bookId] with [rows] and the details with [meta],
  /// atomically.
  Future<void> write(String bookId, List<MatchRow> rows, MatchMeta meta) =>
      _db.transaction(() => writeIn(bookId, rows, meta));

  /// [write] inside the caller's transaction.
  Future<void> writeIn(
    String bookId,
    List<MatchRow> rows,
    MatchMeta meta,
  ) async {
    await (_db.delete(
      _db.textChapterMatches,
    )..where((t) => t.bookId.equals(bookId))).go();
    await _db.batch((b) {
      b.insertAll(_db.textChapterMatches, [
        for (final r in rows)
          TextChapterMatchesCompanion.insert(
            bookId: bookId,
            audioChapterIndex: r.audio,
            textChapterIndex: Value(r.text),
            origin: r.manual ? 'manual' : 'auto',
            confidence: r.confidence,
          ),
      ]);
    });
    await writeMeta(bookId, rows, meta);
  }

  /// Replaces only the details of [bookId], whose rows are [rows].
  Future<void> writeMeta(
    String bookId,
    List<MatchRow> rows,
    MatchMeta meta,
  ) async {
    await _db
        .into(_db.settings)
        .insertOnConflictUpdate(
          SettingsCompanion.insert(
            key: matchMetaKey(bookId),
            value: jsonEncode(
              meta.toJson([
                for (final r in rows)
                  if (r.uncertain && !r.manual && r.text != null) r.audio,
              ]),
            ),
          ),
        );
  }

  /// Removes the rows and details of [bookId].
  Future<void> clear(String bookId) => _db.transaction(() async {
    await (_db.delete(
      _db.textChapterMatches,
    )..where((t) => t.bookId.equals(bookId))).go();
    await (_db.delete(
      _db.settings,
    )..where((t) => t.key.equals(matchMetaKey(bookId)))).go();
  });

  /// Runs [body] in a transaction.
  Future<T> transaction<T>(Future<T> Function() body) => _db.transaction(body);

  Future<(MatchMeta, Set<int>)?> _readMeta(String bookId) async {
    final row = await (_db.select(
      _db.settings,
    )..where((t) => t.key.equals(matchMetaKey(bookId)))).getSingleOrNull();
    if (row == null) return null;
    try {
      final j = jsonDecode(row.value);
      if (j is! Map || j['v'] != 1) return null;
      List<String> strings(Object? v) => [
        for (final e in v! as List) e as String,
      ];
      return (
        MatchMeta(
          fingerprint: j['fp']! as String,
          textId: j['textId']! as String,
          orderOnly: j['orderOnly']! as bool,
          noChapters: j['noChapters']! as bool,
          overLimit: j['overLimit']! as bool,
          audioTitles: strings(j['audioTitles']),
          textTitles: strings(j['textTitles']),
          shiftDismissed: j['shiftDismissed'] == true,
        ),
        {for (final u in j['uncertain']! as List) u as int},
      );
    } on Object {
      return null;
    }
  }

  List<MatchRow> _toRows(List<TextChapterMatchRow> rows, Set<int>? uncertain) =>
      [
        for (final r in rows)
          MatchRow(
            audio: r.audioChapterIndex,
            text: r.textChapterIndex,
            confidence: r.confidence,
            uncertain:
                r.origin == 'auto' &&
                r.textChapterIndex != null &&
                (uncertain?.contains(r.audioChapterIndex) ?? false),
            manual: r.origin == 'manual',
          ),
      ];
}
