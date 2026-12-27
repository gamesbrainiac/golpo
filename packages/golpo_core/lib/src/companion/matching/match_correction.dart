/// One correction by the user, applied to the stored rows of a book, and what
/// is needed to undo it (add-companion-texts task 3.28). Pure: the matcher
/// stores the result.
library;

import '../link/link_types.dart' show TextCorrectionPoint;
import 'manual_shift.dart';
import 'match_store.dart';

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

  /// The matches changed after the edit, so it can no longer be undone.
  undoExpired,

  /// The matches changed after the correction was suggested.
  suggestionExpired,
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

/// The state before an edit, for one step of undo: every row with its origin
/// and the correction points the edit discarded.
class MatchUndo {
  /// Creates the undo of an edit that turned [before] into [after].
  MatchUndo({
    required List<MatchRow> before,
    required List<MatchRow> after,
    required this.fingerprint,
    required this.textId,
    List<TextCorrectionPoint> points = const [],
    List<TextCorrectionPoint> heardPoints = const [],
  }) : before = List.unmodifiable(before),
       after = List.unmodifiable(after),
       points = List.unmodifiable(points),
       heardPoints = List.unmodifiable(heardPoints);

  /// The rows to put back.
  final List<MatchRow> before;

  /// The rows the edit left; undo works only while they are still stored.
  final List<MatchRow> after;

  /// The fingerprint of the matches the edit was made on.
  final String fingerprint;

  /// The text the matches belong to.
  final String textId;

  /// The correction points the edit discarded.
  final List<TextCorrectionPoint> points;

  /// The places found by listening the edit discarded.
  final List<TextCorrectionPoint> heardPoints;

  /// Whether [stored] is still what the edit left.
  bool fits(StoredMatches stored) =>
      stored.meta?.fingerprint == fingerprint &&
      stored.meta?.textId == textId &&
      sameMatchRows(stored.rows, after);
}

/// Whether two lists of rows are equal.
bool sameMatchRows(List<MatchRow> a, List<MatchRow> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The audio chapters whose text chapter differs between [before] and
/// [after].
List<int> changedMatches(List<MatchRow> before, List<MatchRow> after) => [
  for (var i = 0; i < after.length; i++)
    if (i >= before.length || before[i].text != after[i].text) i,
];

/// Sets audio chapter [audio] of [stored] to [text] (null: "No match") as a
/// manual row and moves the later rows (see [ManualShift]); returns every row.
/// Throws [MatchEditException] when refused. [shift] is the prepared rule for
/// the titles in the stored details, when the caller has it.
///
/// Rows saved before later chapters moved with a correction do not follow the
/// rule. The user may have accepted them, so there only the chapters after
/// the corrected one, up to the next manual row, are worked out again.
List<MatchRow> correctMatch(
  StoredMatches stored,
  int audio,
  int? text, {
  ManualShift Function(MatchMeta meta)? shift,
}) {
  final meta = stored.meta;
  final rows = stored.rows;
  if (meta == null) {
    throw const MatchEditException(MatchEditProblem.notComputed);
  }
  if (audio < 0 || audio >= rows.length) {
    throw const MatchEditException(MatchEditProblem.audioOutOfRange);
  }
  if (text != null && (text < 0 || text >= meta.textTitles.length)) {
    throw const MatchEditException(MatchEditProblem.textOutOfRange);
  }
  final old = {for (final r in stored.manualRows) r.audio: r.text};
  if (text != null &&
      old.entries.any((e) => e.key != audio && e.value == text)) {
    throw const MatchEditException(MatchEditProblem.textChapterTaken);
  }
  final fixed = {...old, audio: text};
  final rule = (shift ?? manualShiftOf)(meta);
  final next = matchRowsOf(rule.align(fixed), fixed);
  final expected = matchRowsOf(rule.align(old), old);
  var followsRule = rows.length == expected.length;
  for (var i = 0; followsRule && i < rows.length; i++) {
    followsRule = rows[i].text == expected[i].text;
  }
  if (followsRule) return next;

  // Rows of an older version: keep what the edit does not touch.
  var end = rows.length;
  if (text == null) {
    end = audio + 1;
  } else {
    for (final r in stored.manualRows) {
      if (r.audio > audio && r.text != null && r.audio < end) end = r.audio;
    }
  }
  bool stays(MatchRow r) {
    final t = r.text;
    if (r.manual || t == null || text == null) return true;
    return r.audio < audio ? t < text : t != text;
  }

  final kept = {
    for (final r in rows)
      if ((r.audio < audio || r.audio >= end) && stays(r)) r.audio: r,
  };
  final used = {for (final r in kept.values) ?r.text};
  return [
    for (var i = 0; i < rows.length; i++)
      if (i == audio)
        next[i]
      else if (i > audio && i < end)
        rows[i].manual || !used.contains(next[i].text)
            ? next[i]
            : unmatchedRow(i)
      else
        kept[i] ?? unmatchedRow(i),
  ];
}

/// The rule for the titles in [meta].
ManualShift manualShiftOf(MatchMeta meta) => ManualShift.of(
  meta.audioTitles,
  meta.textTitles,
  singleFileWithoutChapters: meta.noChapters,
);
