/// Bounds what one block of the text model can cost the reader
/// (add-companion-texts task 2.27, security findings TXT-220-1 and
/// TXT-220-2). A block holding more spans, links or characters than the
/// per-block limits of [CompanionTextLimits], or a run of characters with no
/// line-break opportunity longer than
/// [CompanionTextLimits.maxUnbrokenRunChars], is split into consecutive
/// blocks of the same kind and layout. Text is never dropped: the plain text
/// of the pieces, concatenated, is the plain text of the block.
///
/// Every converter's output passes through [normaliseTextDocument] on its way
/// into the cache (`TextCacheStore.write`), and the cache read refuses a
/// chapter that [normaliseChapter] would change (a cache written before the
/// limits, or tampered with), so it is rebuilt.
///
/// How a block is split:
/// * A block within every limit is kept as is (the same instance), so a book
///   that never comes near a limit converts exactly as before.
/// * Otherwise empty spans are dropped and adjacent spans of equal kind
///   (runs, equal styles, links and note references to the same target) are
///   merged first; that alone ends most hostile cases.
/// * Paragraphs and headings are cut at a sentence end in the second half of
///   the allowed piece, else after the last space, else (an unbroken run or
///   a script without spaces) at the limit, moved back so the cut never
///   separates a low surrogate, a combining mark, a variation selector, an
///   emoji modifier or a zero-width joiner from what it belongs to. A cut at
///   a space comes after the space, so every word of the block is a word of
///   exactly one piece; only a cut inside an unbroken run splits a word.
/// * Preformatted text is cut after a line break when there is one.
/// * Quotes are split between their child blocks, lists between items (the
///   numbering continues), tables between rows; children are normalised
///   first. One list item or one table cell over a limit stays whole: the
///   reader bounds it (`ReaderBlockView`).
/// * The anchors of a split block stay on its first piece, so a link to one
///   lands where it did (the model gives an anchor no offset in its block).
library;

import 'dart:math' as math;

import '../ingest/limits.dart';
import 'text_model.dart';

/// What one block holds that costs layout time: span nodes (runs, breaks
/// and wrappers, nested ones included), links (links and note references),
/// characters of its plain text, and the longest run of characters without a
/// line-break opportunity.
final class BlockCost {
  const BlockCost({
    this.spans = 0,
    this.links = 0,
    this.chars = 0,
    this.longestRun = 0,
  });

  final int spans;
  final int links;
  final int chars;
  final int longestRun;

  static const zero = BlockCost();

  /// True when every count is within the per-block limits.
  bool get withinLimits =>
      spans <= CompanionTextLimits.maxSpansPerBlock &&
      links <= CompanionTextLimits.maxLinksPerBlock &&
      chars <= CompanionTextLimits.maxCharsPerBlock &&
      longestRun <= CompanionTextLimits.maxUnbrokenRunChars;

  BlockCost operator +(BlockCost o) => BlockCost(
    spans: spans + o.spans,
    links: links + o.links,
    chars: chars + o.chars,
    longestRun: math.max(longestRun, o.longestRun),
  );

  @override
  String toString() =>
      'BlockCost($spans spans, $links links, $chars chars, run $longestRun)';
}

/// The cost of [block], children included. Preformatted text is never
/// wrapped, so it has no unbroken run.
BlockCost blockCost(TextBlock block) => switch (block) {
  ParagraphBlock(:final spans) => inlineCost(spans),
  HeadingBlock(:final spans) => inlineCost(spans),
  PreformattedBlock(:final text) => BlockCost(chars: text.length),
  BlockQuoteBlock(:final blocks) => _blocksCost(blocks),
  ListBlock(:final items) => items.fold(
    BlockCost.zero,
    (a, i) => a + _blocksCost(i.blocks),
  ),
  TableBlock(:final rows) => rows.fold(
    BlockCost.zero,
    (a, r) => a + _rowCost(r),
  ),
  TextImageBlock() || HorizontalRuleBlock() => BlockCost.zero,
};

BlockCost _blocksCost(List<TextBlock> blocks) =>
    blocks.fold(BlockCost.zero, (a, b) => a + blockCost(b));

BlockCost _rowCost(List<TextTableCell> row) =>
    row.fold(BlockCost.zero, (a, c) => a + inlineCost(c.spans));

/// The cost of one list of inline spans.
BlockCost inlineCost(List<TextSpanNode> spans) {
  var nodes = 0;
  var links = 0;
  final text = StringBuffer();
  void walk(List<TextSpanNode> list) {
    for (final s in list) {
      nodes++;
      switch (s) {
        case TextRun(text: final t):
          text.write(t);
        case LineBreakSpan():
          text.write('\n');
        case StyledSpan(:final children):
          walk(children);
        case LinkSpan(:final children):
          links++;
          walk(children);
        case NoteReferenceSpan(:final children):
          links++;
          walk(children);
      }
    }
  }

  walk(spans);
  final plain = text.toString();
  return BlockCost(
    spans: nodes,
    links: links,
    chars: plain.length,
    longestRun: longestUnbrokenRun(plain),
  );
}

/// The longest run of UTF-16 code units of [text] with no line-break
/// opportunity between them (see [isBreakOpportunity]).
int longestUnbrokenRun(String text) {
  var longest = 0;
  var run = 0;
  for (var i = 0; i < text.length; i++) {
    if (isBreakOpportunity(text.codeUnitAt(i))) {
      run = 0;
    } else if (++run > longest) {
      longest = run;
    }
  }
  return longest;
}

/// Whether a line may break at code unit [c]: white space (not the no-break
/// spaces), the zero-width space, hyphens and dashes, the soft hyphen, and
/// the scripts the line breaker splits between characters or by dictionary
/// (Thai, Lao, Myanmar, Khmer, CJK, kana, Hangul, full-width forms). A
/// conservative list: a character missing here only makes a run look longer.
bool isBreakOpportunity(int c) =>
    c == 0x20 ||
    (c >= 0x09 && c <= 0x0D) ||
    c == 0x2D ||
    c == 0xAD ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x2006) ||
    (c >= 0x2008 && c <= 0x200B) ||
    (c >= 0x2010 && c <= 0x2014 && c != 0x2011) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x205F ||
    c == 0x3000 ||
    (c >= 0x0E00 && c <= 0x0EFF) ||
    (c >= 0x1000 && c <= 0x109F) ||
    (c >= 0x1780 && c <= 0x17FF) ||
    (c >= 0x2E80 && c <= 0x9FFF) ||
    (c >= 0xAC00 && c <= 0xD7AF) ||
    (c >= 0xF900 && c <= 0xFAFF) ||
    (c >= 0xFF00 && c <= 0xFFEF);

// ---------------------------------------------------------------------------
// Documents, chapters, blocks.

/// [document] with every chapter normalised; the same instance when no
/// block needed a change.
TextDocument normaliseTextDocument(TextDocument document) {
  var changed = false;
  final chapters = [
    for (final c in document.chapters)
      () {
        final n = normaliseChapter(c);
        if (!identical(n, c)) changed = true;
        return n;
      }(),
  ];
  if (!changed) return document;
  return TextDocument(
    converterVersion: document.converterVersion,
    title: document.title,
    language: document.language,
    chapters: chapters,
  );
}

/// [chapter] with every block normalised; the same instance when no block
/// needed a change. Id and title never change.
TextChapter normaliseChapter(TextChapter chapter) {
  final blocks = _normaliseAll(chapter.blocks);
  if (identical(blocks, chapter.blocks)) return chapter;
  return TextChapter(id: chapter.id, title: chapter.title, blocks: blocks);
}

/// [blocks] normalised; the same list when nothing changed.
List<TextBlock> _normaliseAll(List<TextBlock> blocks) {
  List<TextBlock>? out;
  for (var i = 0; i < blocks.length; i++) {
    final b = blocks[i];
    final n = normaliseBlock(b);
    if (out == null && (n.length != 1 || !identical(n.first, b))) {
      out = [...blocks.take(i)];
    }
    out?.addAll(n);
  }
  return out ?? blocks;
}

/// [block] as one or more consecutive blocks of its kind and layout, each
/// within the per-block limits (see the library comment for the one
/// exception); `[block]` itself when it already is.
List<TextBlock> normaliseBlock(TextBlock block) {
  if (blockCost(block).withinLimits) return [block];
  List<String> anchors(int i) => i == 0 ? block.anchorIds : const [];
  switch (block) {
    case ParagraphBlock(:final spans, :final layout):
      return [
        for (final (i, s) in _splitInline(spans).indexed)
          ParagraphBlock(s, anchorIds: anchors(i), layout: layout),
      ];
    case HeadingBlock(:final level, :final spans, :final layout):
      return [
        for (final (i, s) in _splitInline(spans).indexed)
          HeadingBlock(level, s, anchorIds: anchors(i), layout: layout),
      ];
    case PreformattedBlock(:final text, :final layout):
      return [
        for (final (i, t) in _splitPreformatted(text).indexed)
          PreformattedBlock(t, anchorIds: anchors(i), layout: layout),
      ];
    case BlockQuoteBlock(:final blocks, :final layout):
      final children = _normaliseAll(blocks);
      final groups = _group(children, blockCost);
      if (groups.length == 1 && identical(children, blocks)) return [block];
      return [
        for (final (i, g) in groups.indexed)
          BlockQuoteBlock(g, anchorIds: anchors(i), layout: layout),
      ];
    case ListBlock(:final ordered, :final start, :final items, :final layout):
      var changed = false;
      final normalised = [
        for (final item in items)
          () {
            final blocks = _normaliseAll(item.blocks);
            if (identical(blocks, item.blocks)) return item;
            changed = true;
            return TextListItem(blocks);
          }(),
      ];
      final groups = _group(normalised, (i) => _blocksCost(i.blocks));
      if (groups.length == 1 && !changed) return [block];
      var number = start;
      final out = <TextBlock>[];
      for (final (i, g) in groups.indexed) {
        out.add(
          ListBlock(
            ordered: ordered,
            start: number,
            items: g,
            anchorIds: anchors(i),
            layout: layout,
          ),
        );
        number += g.length;
      }
      return out;
    case TableBlock(:final rows, :final layout):
      final groups = _group(rows, _rowCost);
      if (groups.length == 1) return [block];
      return [
        for (final (i, g) in groups.indexed)
          TableBlock(g, anchorIds: anchors(i), layout: layout),
      ];
    case TextImageBlock() || HorizontalRuleBlock():
      return [block];
  }
}

/// [items] in consecutive groups whose summed cost stays within the limits;
/// an item over them alone is a group of its own.
List<List<T>> _group<T>(List<T> items, BlockCost Function(T) costOf) {
  final groups = <List<T>>[];
  var current = <T>[];
  var cost = BlockCost.zero;
  for (final item in items) {
    final c = costOf(item);
    if (current.isNotEmpty && !(cost + c).withinLimits) {
      groups.add(current);
      current = <T>[];
      cost = BlockCost.zero;
    }
    current.add(item);
    cost += c;
  }
  if (current.isNotEmpty || groups.isEmpty) groups.add(current);
  return groups;
}

List<String> _splitPreformatted(String text) {
  const max = CompanionTextLimits.maxCharsPerBlock;
  final out = <String>[];
  var start = 0;
  while (text.length - start > max) {
    final hard = start + max;
    var cut = -1;
    for (var p = hard; p > start + max ~/ 2; p--) {
      if (text.codeUnitAt(p - 1) == 0x0A) {
        cut = p;
        break;
      }
    }
    if (cut < 0) cut = graphemeSafeCut(text, hard, start);
    out.add(text.substring(start, cut));
    start = cut;
  }
  out.add(text.substring(start));
  return out;
}

// ---------------------------------------------------------------------------
// Inline spans.

/// [spans] merged (see [mergeSpans]) and, when still over a limit, cut into
/// span lists each within the limits.
List<List<TextSpanNode>> _splitInline(List<TextSpanNode> spans) {
  final merged = mergeSpans(spans);
  if (inlineCost(merged).withinLimits) return [merged];
  final b = StringBuffer();
  final leaves = <_Leaf>[];
  _flatten(merged, null, b, leaves);
  final plain = b.toString();
  return _slice(merged, _cuts(leaves, plain));
}

/// [spans] without empty runs and wrappers (they hold no text), with
/// adjacent runs joined and adjacent wrappers of equal kind (the same style,
/// or links or note references to the same target) merged, recursively. The
/// plain text is unchanged.
List<TextSpanNode> mergeSpans(List<TextSpanNode> spans) {
  final out = <TextSpanNode>[];
  var i = 0;
  while (i < spans.length) {
    final s = spans[i];
    var j = i + 1;
    switch (s) {
      case TextRun():
        final b = StringBuffer(s.text);
        while (j < spans.length && spans[j] is TextRun) {
          b.write((spans[j] as TextRun).text);
          j++;
        }
        if (b.isNotEmpty) out.add(j == i + 1 ? s : TextRun(b.toString()));
      case LineBreakSpan():
        out.add(s);
      case StyledSpan() || LinkSpan() || NoteReferenceSpan():
        while (j < spans.length && _sameWrapper(s, spans[j])) {
          j++;
        }
        final children = mergeSpans([
          for (var k = i; k < j; k++) ..._childrenOf(spans[k]),
        ]);
        if (children.isNotEmpty) out.add(_rewrap(s, children));
    }
    i = j;
  }
  return out;
}

bool _sameWrapper(TextSpanNode a, TextSpanNode b) => switch ((a, b)) {
  (StyledSpan(style: final x), StyledSpan(style: final y)) => x == y,
  (LinkSpan(target: final x), LinkSpan(target: final y)) => x == y,
  (NoteReferenceSpan(target: final x), NoteReferenceSpan(target: final y)) =>
    x == y,
  _ => false,
};

List<TextSpanNode> _childrenOf(TextSpanNode s) => switch (s) {
  StyledSpan(:final children) => children,
  LinkSpan(:final children) => children,
  NoteReferenceSpan(:final children) => children,
  _ => const [],
};

TextSpanNode _rewrap(TextSpanNode wrapper, List<TextSpanNode> children) =>
    switch (wrapper) {
      StyledSpan(:final style) => StyledSpan(style, children),
      LinkSpan(:final target) => LinkSpan(target, children),
      NoteReferenceSpan(:final target) => NoteReferenceSpan(target, children),
      _ => wrapper,
    };

/// The chain of wrappers above a leaf, innermost first.
final class _Path {
  _Path(this.node, this.parent)
    : depth = (parent?.depth ?? 0) + 1,
      links =
          (parent?.links ?? 0) +
          (node is LinkSpan || node is NoteReferenceSpan ? 1 : 0);

  final TextSpanNode node;
  final _Path? parent;
  final int depth;
  final int links;
}

/// A run or a line break: where it starts in the plain text, how long it is
/// and the wrappers above it. Merged spans have no empty leaves.
final class _Leaf {
  _Leaf(this.start, this.length, this.path);

  final int start;
  final int length;
  final _Path? path;

  int get end => start + length;
}

void _flatten(
  List<TextSpanNode> spans,
  _Path? path,
  StringBuffer text,
  List<_Leaf> out,
) {
  for (final s in spans) {
    switch (s) {
      case TextRun(text: final t):
        out.add(_Leaf(text.length, t.length, path));
        text.write(t);
      case LineBreakSpan():
        out.add(_Leaf(text.length, 1, path));
        text.write('\n');
      case StyledSpan(:final children) ||
          LinkSpan(:final children) ||
          NoteReferenceSpan(:final children):
        _flatten(children, _Path(s, path), text, out);
    }
  }
}

/// The deepest wrapper [a] and [b] share, or null.
_Path? _common(_Path? a, _Path? b) {
  while (a != null && b != null && a.depth > b.depth) {
    a = a.parent;
  }
  while (a != null && b != null && b.depth > a.depth) {
    b = b.parent;
  }
  while (a != null && b != null && !identical(a, b)) {
    a = a.parent;
    b = b.parent;
  }
  return a == null || b == null ? null : a;
}

/// Offsets into [plain] where the span list is cut, ascending, so that every
/// piece is within the limits: span nodes and links counted as the piece
/// will rebuild them (a wrapper cut by a piece boundary is repeated in the
/// next piece), characters, and the unbroken run.
List<int> _cuts(List<_Leaf> leaves, String plain) {
  const maxSpans = CompanionTextLimits.maxSpansPerBlock;
  const maxLinks = CompanionTextLimits.maxLinksPerBlock;
  const maxChars = CompanionTextLimits.maxCharsPerBlock;
  const maxRun = CompanionTextLimits.maxUnbrokenRunChars;
  final total = plain.length;
  final cuts = <int>[];
  var start = 0;
  var first = 0;
  while (start < total) {
    while (first < leaves.length && leaves[first].end <= start) {
      first++;
    }
    // How far the span and link counts allow this piece to reach: up to the
    // start of the first leaf that would pass them (the piece's first leaf
    // is always taken, so each piece makes progress).
    var reach = total;
    var nodes = 0;
    var links = 0;
    _Path? previous;
    for (var j = first; j < leaves.length; j++) {
      final leaf = leaves[j];
      // The character limit ends the piece here anyway.
      if (leaf.start >= start + maxChars) break;
      final shared = j == first ? null : _common(previous, leaf.path);
      final addNodes = (leaf.path?.depth ?? 0) - (shared?.depth ?? 0) + 1;
      final addLinks = (leaf.path?.links ?? 0) - (shared?.links ?? 0);
      if (j > first &&
          (nodes + addNodes > maxSpans || links + addLinks > maxLinks)) {
        reach = leaf.start;
        break;
      }
      nodes += addNodes;
      links += addLinks;
      previous = leaf.path;
    }
    final hard = math.min(reach, math.min(start + maxChars, total));
    // The first place inside the piece where the unbroken run passes the
    // limit, if any: the piece must end there.
    var runCut = -1;
    var run = 0;
    for (var k = start; k < hard; k++) {
      if (isBreakOpportunity(plain.codeUnitAt(k))) {
        run = 0;
      } else if (++run > maxRun) {
        runCut = k;
        break;
      }
    }
    final int cut;
    if (runCut >= 0) {
      cut = graphemeSafeCut(plain, runCut, start);
    } else if (hard >= total) {
      break;
    } else {
      cut = _bestCut(plain, start, hard);
    }
    cuts.add(cut);
    start = cut;
  }
  return cuts;
}

const _sentenceEnds = {0x2E, 0x21, 0x3F, 0x2026, 0x3002, 0xFF01, 0xFF1F};
const _closers = {0x22, 0x27, 0x29, 0x5D, 0x2019, 0x201D, 0xBB, 0x203A};

bool _isSpace(int c) =>
    c == 0x20 || (c >= 0x09 && c <= 0x0D) || c == 0x3000 || c == 0x2028;

/// The best cut in `(start, hard]`: after the spaces that follow a sentence
/// end in the second half, else after the last space, else (no space at
/// all) at [hard], grapheme-safe.
int _bestCut(String plain, int start, int hard) {
  final floor = start + math.max(1, (hard - start) ~/ 2);
  for (var p = hard; p >= floor; p--) {
    if (_sentenceBoundary(plain, p)) return p;
  }
  for (var p = hard; p > start; p--) {
    if (_isSpace(plain.codeUnitAt(p - 1)) && !_isSpace(plain.codeUnitAt(p))) {
      return p;
    }
  }
  return graphemeSafeCut(plain, hard, start);
}

/// Whether a piece may begin at [p] after a sentence: [p] starts a word, the
/// spaces before it follow a sentence end (closing quotes and brackets
/// allowed), or the character before it is a CJK full stop.
bool _sentenceBoundary(String plain, int p) {
  if (p <= 0 || p >= plain.length) return false;
  final before = plain.codeUnitAt(p - 1);
  if (before == 0x3002 || before == 0xFF01 || before == 0xFF1F) return true;
  if (!_isSpace(before) || _isSpace(plain.codeUnitAt(p))) return false;
  var k = p - 1;
  while (k > 0 && _isSpace(plain.codeUnitAt(k))) {
    k--;
  }
  while (k > 0 && _closers.contains(plain.codeUnitAt(k))) {
    k--;
  }
  return _sentenceEnds.contains(plain.codeUnitAt(k));
}

final RegExp _mark = RegExp(r'^[\p{M}\p{Emoji_Modifier}]$', unicode: true);

/// [p], or the nearest offset before it (but after [start]) where a cut does
/// not separate a character from what extends it: the low half of a
/// surrogate pair, a combining mark (any `\p{M}`, Arabic and Hebrew points
/// and Indic vowel signs included), a variation selector, an emoji modifier,
/// either side of a zero-width joiner, or the second of two regional
/// indicators. When every offset back to [start] is such a place (a run of
/// nothing but marks) [p] is kept: the text is still whole, one cluster is
/// shown in two pieces.
int graphemeSafeCut(String text, int p, int start) {
  var q = p;
  while (q > start + 1 && _extendsPrevious(text, q)) {
    q--;
  }
  return _extendsPrevious(text, q) ? p : q;
}

bool _extendsPrevious(String text, int p) {
  if (p <= 0 || p >= text.length) return false;
  final c = text.codeUnitAt(p);
  final b = text.codeUnitAt(p - 1);
  if (c >= 0xDC00 && c <= 0xDFFF && b >= 0xD800 && b <= 0xDBFF) return true;
  if (c == 0x200D || b == 0x200D) return true;
  final rune = _runeAt(text, p);
  if (rune >= 0x1F1E6 && rune <= 0x1F1FF) {
    final prev = p >= 2 ? _runeAt(text, p - 2) : -1;
    return prev >= 0x1F1E6 && prev <= 0x1F1FF;
  }
  return _mark.hasMatch(String.fromCharCode(rune));
}

int _runeAt(String text, int i) {
  final c = text.codeUnitAt(i);
  if (c >= 0xD800 && c <= 0xDBFF && i + 1 < text.length) {
    final d = text.codeUnitAt(i + 1);
    if (d >= 0xDC00 && d <= 0xDFFF) {
      return 0x10000 + ((c - 0xD800) << 10) + (d - 0xDC00);
    }
  }
  return c;
}

/// [spans] cut at [cuts] (ascending plain-text offsets) into
/// `cuts.length + 1` span lists. A wrapper the cut passes through is
/// repeated, around its part, in each list.
List<List<TextSpanNode>> _slice(List<TextSpanNode> spans, List<int> cuts) {
  var offset = 0;
  int pieceOf(int o) {
    var lo = 0;
    var hi = cuts.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (cuts[mid] <= o) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  List<(int, TextSpanNode)> parts(TextSpanNode node) {
    switch (node) {
      case TextRun(:final text):
        final start = offset;
        final end = start + text.length;
        offset = end;
        final out = <(int, TextSpanNode)>[];
        var piece = pieceOf(start);
        var from = start;
        while (piece < cuts.length && cuts[piece] < end) {
          out.add((
            piece,
            TextRun(text.substring(from - start, cuts[piece] - start)),
          ));
          from = cuts[piece];
          piece++;
        }
        out.add((
          piece,
          from == start ? node : TextRun(text.substring(from - start)),
        ));
        return out;
      case LineBreakSpan():
        return [(pieceOf(offset++), node)];
      case StyledSpan(:final children) ||
          LinkSpan(:final children) ||
          NoteReferenceSpan(:final children):
        final at = offset;
        final kids = [for (final c in children) ...parts(c)];
        if (kids.isEmpty) return [(pieceOf(at), node)];
        final out = <(int, TextSpanNode)>[];
        var i = 0;
        while (i < kids.length) {
          final piece = kids[i].$1;
          final group = <TextSpanNode>[];
          while (i < kids.length && kids[i].$1 == piece) {
            group.add(kids[i].$2);
            i++;
          }
          out.add((
            piece,
            group.length == kids.length ? node : _rewrap(node, group),
          ));
        }
        return out;
    }
  }

  final pieces = List.generate(cuts.length + 1, (_) => <TextSpanNode>[]);
  for (final s in spans) {
    for (final (piece, n) in parts(s)) {
      pieces[piece].add(n);
    }
  }
  return pieces;
}
