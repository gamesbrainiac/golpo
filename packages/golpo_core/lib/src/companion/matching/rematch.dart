/// Pure rules of re-matching (add-companion-texts task 3.7): the fingerprint
/// of what a match was computed from, and how manual rows are carried from an
/// old chapter list to a new one.
library;

import 'align.dart';
import 'normalise.dart';

/// The normalised key of every title: equal for titles that differ only in
/// case, punctuation, noise words or how a number is written.
List<String> titleKeys(List<String> titles) => [
  for (final t in normaliseChapterTitles(titles)) t.text,
];

/// A stable hash of what an alignment is computed from: the algorithm
/// version, whether the audiobook is one file without chapters, and the
/// normalised titles and counts of both lists. Titles that normalise alike
/// give the same fingerprint (a renamed "Chapter 1" to "CHAPTER I." does not
/// trigger a re-match).
String matchFingerprint({
  required List<String> audioTitles,
  required List<String> textTitles,
  required bool noChapters,
}) {
  final b = StringBuffer()
    ..write('v$kAlignAlgorithmVersion|nc${noChapters ? 1 : 0}|')
    ..write('a${audioTitles.length}|');
  for (final k in titleKeys(audioTitles)) {
    b
      ..write(k)
      ..write('\u0001');
  }
  b.write('|t${textTitles.length}|');
  for (final k in titleKeys(textTitles)) {
    b
      ..write(k)
      ..write('\u0001');
  }
  return _hash(b.toString());
}

/// Two 32-bit FNV-1a hashes with different seeds, as 16 hex digits. Not a
/// security hash (the input is local and the fingerprint only detects
/// change; the companion folder keeps cryptography out of matching).
String _hash(String input) {
  var h1 = 0x811c9dc5;
  var h2 = 0x01000193 ^ 0x9e3779b9;
  for (final c in input.codeUnits) {
    h1 = ((h1 ^ c) * 0x01000193) & 0xffffffff;
    h2 = ((h2 ^ (c + 31)) * 0x01000193) & 0xffffffff;
  }
  return h1.toRadixString(16).padLeft(8, '0') +
      h2.toRadixString(16).padLeft(8, '0');
}

/// Where each chapter of the [oldTitles] list sits in [newTitles], or null
/// when it is gone. Rule (design D8 is silent): when both lists have the
/// same count and the same normalised titles, by index; otherwise by
/// normalised title plus ordinal (the n-th "chapter 5" of the old list is the
/// n-th "chapter 5" of the new one); a chapter whose title is not found
/// follows its index when both lists have the same count (a rename), and is
/// gone when the counts differ. (When the old titles were never recorded,
/// [carryManualRows] keeps rows by index while the index exists.)
List<int?> carryOver(List<String> oldTitles, List<String> newTitles) {
  final oldKeys = titleKeys(oldTitles);
  final newKeys = titleKeys(newTitles);
  final sameCount = oldKeys.length == newKeys.length;
  if (sameCount) {
    var same = true;
    for (var i = 0; i < oldKeys.length; i++) {
      if (oldKeys[i] != newKeys[i]) {
        same = false;
        break;
      }
    }
    if (same) return [for (var i = 0; i < oldKeys.length; i++) i];
  }
  final byKey = <String, List<int>>{};
  for (var i = 0; i < newKeys.length; i++) {
    (byKey[newKeys[i]] ??= []).add(i);
  }
  final seen = <String, int>{};
  final out = <int?>[];
  for (var i = 0; i < oldKeys.length; i++) {
    final k = oldKeys[i];
    final n = seen[k] = (seen[k] ?? -1) + 1;
    final hits = byKey[k];
    if (hits != null && n < hits.length) {
      out.add(hits[n]);
    } else {
      out.add(sameCount ? i : null);
    }
  }
  return out;
}

/// A manual row as it was stored.
class ManualRow {
  /// Creates a manual row; [text] null is "No match".
  const ManualRow(this.audio, this.text);

  /// Audio chapter index.
  final int audio;

  /// Text chapter index, or null for "No match".
  final int? text;
}

/// Why a manual row was dropped by a re-match.
enum DropReason {
  /// The audio chapter is gone from the new list.
  audioChapterGone,

  /// The text chapter is gone from the new text.
  textChapterGone,

  /// Two manual rows ended up on the same chapter; the earlier one is kept.
  conflict,
}

/// A manual row a re-match could not keep, with the titles it had.
class DroppedManualRow {
  /// Creates the report entry.
  const DroppedManualRow({
    required this.audioIndex,
    required this.textIndex,
    required this.audioTitle,
    required this.textTitle,
    required this.reason,
  });

  /// Old audio chapter index.
  final int audioIndex;

  /// Old text chapter index, or null (a "No match" row).
  final int? textIndex;

  /// Old audio chapter title, or null when it was not recorded.
  final String? audioTitle;

  /// Old text chapter title, or null when none or not recorded.
  final String? textTitle;

  /// Why.
  final DropReason reason;

  @override
  String toString() =>
      'Dropped($audioIndex "$audioTitle" -> $textIndex "$textTitle", '
      '${reason.name})';
}

/// The manual rows of a re-match: [kept] in the new numbering and [dropped].
class ManualCarry {
  /// Creates the result.
  const ManualCarry(this.kept, this.dropped);

  /// Kept rows by new audio index.
  final Map<int, int?> kept;

  /// Rows that could not be kept.
  final List<DroppedManualRow> dropped;
}

/// Carries [manual] rows from the old lists to the new ones. [oldAudio] and
/// [oldText] are the titles the rows were made against (null when not
/// recorded).
ManualCarry carryManualRows({
  required List<ManualRow> manual,
  required List<String>? oldAudio,
  required List<String>? oldText,
  required List<String> newAudio,
  required List<String> newText,
}) {
  final audioMap = oldAudio == null ? null : carryOver(oldAudio, newAudio);
  final textMap = oldText == null ? null : carryOver(oldText, newText);
  int? mapA(int i) => audioMap == null
      ? (i < newAudio.length ? i : null)
      : (i < audioMap.length ? audioMap[i] : null);
  int? mapT(int j) => textMap == null
      ? (j < newText.length ? j : null)
      : (j < textMap.length ? textMap[j] : null);
  String? title(List<String>? l, int i) =>
      l != null && i < l.length ? l[i] : null;

  final kept = <int, int?>{};
  final usedText = <int>{};
  final dropped = <DroppedManualRow>[];
  for (final r in [...manual]..sort((a, b) => a.audio.compareTo(b.audio))) {
    DropReason? why;
    final na = mapA(r.audio);
    final nt = r.text == null ? null : mapT(r.text!);
    if (na == null) {
      why = DropReason.audioChapterGone;
    } else if (r.text != null && nt == null) {
      why = DropReason.textChapterGone;
    } else if (kept.containsKey(na) || (nt != null && usedText.contains(nt))) {
      why = DropReason.conflict;
    }
    if (why != null) {
      dropped.add(
        DroppedManualRow(
          audioIndex: r.audio,
          textIndex: r.text,
          audioTitle: title(oldAudio, r.audio),
          textTitle: r.text == null ? null : title(oldText, r.text!),
          reason: why,
        ),
      );
      continue;
    }
    kept[na!] = nt;
    if (nt != null) usedText.add(nt);
  }
  return ManualCarry(kept, dropped);
}
