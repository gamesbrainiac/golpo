/// The heard text itself: chapter by chapter, and the passages for a name
/// (add-book-summaries design D5, D6 and D14).
///
/// Only blocks of the [HeardPlan] are ever returned. The text is read one
/// chapter at a time, and long work gives way to other work every few
/// milliseconds. Nothing here logs or throws book text; [Object.toString] of
/// the results holds none.
library;

import '../companion/model/text_model.dart';
import '../companion/position/word_index.dart';
import 'heard_plan.dart';
import 'name_query.dart';

/// One paragraph in which a name occurs.
final class HeardPassage {
  /// Creates a passage.
  const HeardPassage({
    required this.audioChapter,
    required this.textChapter,
    required this.block,
    required this.text,
    this.shortened = false,
  });

  /// The player's index of the audio chapter.
  final int audioChapter;

  /// The text chapter.
  final int textChapter;

  /// The block of the text chapter.
  final int block;

  /// The paragraph.
  final String text;

  /// Whether [text] is only the part around the name.
  final bool shortened;

  @override
  String toString() =>
      'HeardPassage(chapter $textChapter, block $block, ${text.length} chars)';
}

/// What looking for a name gave.
sealed class NameSearchResult {
  const NameSearchResult();
}

/// The name occurs in the heard text.
final class NameFound extends NameSearchResult {
  /// Creates the result.
  NameFound(List<HeardPassage> passages, this.total)
    : passages = List.unmodifiable(passages);

  /// The passages that fit, in the order of the book. Empty only when the
  /// budget is too small for the name itself.
  final List<HeardPassage> passages;

  /// In how many heard paragraphs the name occurs.
  final int total;
}

/// The name does not occur in the heard text.
final class NameNotHeard extends NameSearchResult {
  /// Creates the result.
  const NameNotHeard();
}

/// A chapter could not be read, so nothing can be said about the name.
final class HeardTextUnreadable extends NameSearchResult {
  /// Creates the result.
  const HeardTextUnreadable();
}

/// The heard text of one book.
final class HeardText {
  /// The text of [plan], whose chapters [loadChapter] reads
  /// (`OpenedCompanionText.loadChapter`) and [index] counts.
  HeardText({
    required this.textId,
    required this.plan,
    required this._index,
    required this._loadChapter,
  });

  /// The id of the companion text it is from.
  final String textId;

  /// What was heard.
  final HeardPlan plan;

  final WordIndex _index;
  final Future<TextChapter?> Function(int) _loadChapter;

  /// The heard paragraphs of [section] of [plan], in order, headings
  /// included; null when the chapter cannot be read.
  Future<List<String>?> paragraphsOf(HeardSection section) async {
    final pace = _Pace();
    final out = <String>[];
    final read = await _eachBlock(section, pace, (_, text) => out.add(text));
    return read ? out : null;
  }

  /// How many counted words were heard of [section] of [plan].
  int wordsOf(HeardSection section) {
    final chapter = _index.chapters[section.textChapter];
    var words = 0;
    for (final (first, end) in section.blocks) {
      for (var b = first; b < end; b++) {
        words += chapter.wordsInBlock(b);
      }
    }
    return words;
  }

  /// The heard paragraphs in which [name], or another name of the same person
  /// or place ([also]), occurs (see [NameQuery]).
  ///
  /// [cost] says how much of [budget] a paragraph uses, by default its counted
  /// words. When not all fit, they are taken by turns: the first, the latest,
  /// the second, the one before the latest, and so on; one that does not fit
  /// is passed over. When not even one fits, the first is shortened around the
  /// name.
  Future<NameSearchResult> passagesFor(
    String name, {
    required int budget,
    List<String> also = const [],
    int Function(String text) cost = countWords,
  }) async {
    final queries = [
      for (final n in [name, ...also])
        if (NameQuery(n) case final query when !query.isEmpty) query,
    ];
    if (queries.isEmpty) return const NameNotHeard();
    bool occursIn(String text) => queries.any((q) => q.occursIn(text));
    final pace = _Pace();
    final found = <HeardPassage>[];
    for (final section in plan.sections) {
      final read = await _eachBlock(section, pace, (block, text) {
        if (!occursIn(text)) return;
        found.add(
          HeardPassage(
            audioChapter: section.audioChapter,
            textChapter: section.textChapter,
            block: block,
            text: text,
          ),
        );
      });
      if (!read) return const HeardTextUnreadable();
    }
    if (found.isEmpty) return const NameNotHeard();

    final taken = <int>{};
    var left = budget;
    for (var turn = 0; turn < found.length && left > 0; turn++) {
      final i = turn.isEven ? turn ~/ 2 : found.length - 1 - turn ~/ 2;
      final price = cost(found[i].text);
      if (price <= left) {
        taken.add(i);
        left -= price;
      }
      await pace.giveWay();
    }
    if (taken.isEmpty) {
      final short = _shorten(found.first.text, occursIn, budget, cost);
      return NameFound([
        if (short != null)
          HeardPassage(
            audioChapter: found.first.audioChapter,
            textChapter: found.first.textChapter,
            block: found.first.block,
            text: short,
            shortened: true,
          ),
      ], found.length);
    }
    return NameFound([
      for (var i = 0; i < found.length; i++)
        if (taken.contains(i)) found[i],
    ], found.length);
  }

  /// Calls [visit] with every narrated block of [section]. False when the
  /// chapter cannot be read or is not the one the index counted.
  Future<bool> _eachBlock(
    HeardSection section,
    _Pace pace,
    void Function(int block, String text) visit,
  ) async {
    final words = _index.chapters[section.textChapter];
    final chapter = await _loadChapter(section.textChapter);
    if (chapter == null ||
        chapter.id != words.id ||
        chapter.blocks.length != words.blockCount) {
      return false;
    }
    for (final (first, end) in section.blocks) {
      for (var b = first; b < end; b++) {
        if (words.wordsInBlock(b) == 0) continue;
        visit(b, chapter.blocks[b].plainText);
        await pace.giveWay();
      }
    }
    return true;
  }
}

/// The largest part of [text] found by halving that still has a name and
/// costs at most [budget]; null when there is none.
String? _shorten(
  String text,
  bool Function(String) occursIn,
  int budget,
  int Function(String) cost,
) {
  var part = text;
  while (cost(part) > budget) {
    final n = part.length;
    if (n < 2) return null;
    final halves = [
      part.substring(0, _cut(part, n ~/ 2)),
      part.substring(_cut(part, n ~/ 4), _cut(part, n - n ~/ 4)),
      part.substring(_cut(part, n ~/ 2)),
    ];
    final next = halves.where((h) => h.length < n && occursIn(h)).firstOrNull;
    if (next == null) return null;
    part = next;
  }
  return part.trim();
}

/// A place at or shortly before [at] where [text] can be cut: at a space when
/// there is one, never inside a surrogate pair.
int _cut(String text, int at) {
  final space = text.lastIndexOf(RegExp(r'\s'), at);
  if (space > 0 && at - space <= 40) return space;
  final low = text.codeUnitAt(at) & 0xFC00 == 0xDC00;
  return low ? at - 1 : at;
}

/// Lets other work run when this has taken long enough.
final class _Pace {
  final Stopwatch _watch = Stopwatch()..start();

  Future<void> giveWay() async {
    if (_watch.elapsedMilliseconds < 8) return;
    await Future<void>.delayed(Duration.zero);
    _watch.reset();
  }
}
