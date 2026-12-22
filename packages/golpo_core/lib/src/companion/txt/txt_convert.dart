/// TXT to the internal text model (add-companion-texts task 2.9, design D6).
///
/// Pure Dart over the decoded text: line endings and control characters are
/// normalised, Project Gutenberg START and END markers bound the body,
/// paragraphs split on blank lines, hard-wrapped lines are reflowed, chapter
/// headings are found by score and the result falls back to one chapter.
/// Deterministic, never throws, bounded by the limits in
/// [CompanionTextLimits].
library;

import '../ingest/limits.dart';
import '../model/text_model.dart';
import 'txt_headings.dart';

/// The version written to the cache by this converter (`converted_version`).
const txtConverterVersion = 1;

final RegExp _controls = RegExp(r'[\x00-\x08\x0B\x0E-\x1F\x7F]');
final RegExp _spaces = RegExp(r'\s+');
final RegExp _gutStart = RegExp(
  r'^\s*(\*{3}\s*START OF (THE|THIS) PROJECT GUTENBERG|\*END\*\s*THE SMALL PRINT)',
  caseSensitive: false,
);
final RegExp _gutEnd = RegExp(
  r'^\s*(\*{3}\s*END OF (THE|THIS) PROJECT GUTENBERG|End of (the )?Project Gutenberg)',
  caseSensitive: false,
);
final RegExp _gutTitle = RegExp(r'^Title:\s*(\S.*)$');
final RegExp _gutEbookOf = RegExp(
  r'^The Project Gutenberg E-?[Bb]ook of (.+?)(?:,\s+by\s.*)?$',
);

/// Converts decoded TXT [text] to a [TextDocument].
///
/// [title] names the single chapter of the fallback (and the document); when
/// null the Gutenberg header's title or [CompanionTextLimits.txtFallbackTitle]
/// is used. [isCancelled] is polled now and then; when it turns true an empty
/// document is returned. An empty or blank text gives a document with no
/// chapters.
TextDocument convertTxt(
  String text, {
  String? title,
  bool Function()? isCancelled,
}) {
  final lines = _normalise(text).split('\n');
  var from = 0;
  var to = lines.length;
  String? headerTitle;
  var sawStart = false;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.isEmpty ||
        (l[0] != '*' && l[0] != ' ' && l[0] != 'T' && l[0] != 'E')) {
      continue;
    }
    if (!sawStart && _gutStart.hasMatch(l)) {
      sawStart = true;
      from = i + 1;
      headerTitle = _headerTitle(lines, i);
    } else if (_gutEnd.hasMatch(l)) {
      to = i;
      if (sawStart) break;
    }
  }
  if (to < from) to = from;

  final bookTitle = _limitTitle(
    _clean(title ?? headerTitle ?? CompanionTextLimits.txtFallbackTitle),
    CompanionTextLimits.txtFallbackTitle,
  );

  final paras = _paragraphs(lines, from, to, isCancelled);
  if (paras == null || paras.isEmpty) {
    return TextDocument(
      converterVersion: txtConverterVersion,
      title: bookTitle,
      chapters: const [],
    );
  }
  final rows = _reflow(paras);
  final toc = <int>{};
  final headings = _detectHeadings(paras, toc);

  final chapters = <_RawChapter>[];
  if (headings.length >= CompanionTextLimits.txtMinHeadings) {
    final first = headings.first.paragraph;
    if (first > 0) {
      var words = 0;
      for (var i = 0; i < first; i++) {
        if (!toc.contains(i)) words += paras[i].words;
      }
      if (words >= CompanionTextLimits.txtMinChapterWords) {
        chapters.add(_RawChapter('Front matter', 0, first, const []));
      }
    }
    for (var h = 0; h < headings.length; h++) {
      final start = headings[h].paragraph;
      final end = h + 1 < headings.length
          ? headings[h + 1].paragraph
          : paras.length;
      chapters.add(
        _RawChapter(
          headings[h].title,
          start,
          end,
          headings[h].subHeadings,
          headingText: headings[h].text,
        ),
      );
    }
  } else {
    chapters.add(_RawChapter(bookTitle, 0, paras.length, const []));
  }

  final out = <TextChapter>[];
  for (final c in chapters) {
    if (isCancelled?.call() ?? false) {
      return TextDocument(
        converterVersion: txtConverterVersion,
        title: bookTitle,
        chapters: const [],
      );
    }
    _emit(c, paras, rows, toc, out);
    if (out.length >= CompanionTextLimits.maxTextChapters) break;
  }
  if (out.length > CompanionTextLimits.maxTextChapters) {
    out.removeRange(CompanionTextLimits.maxTextChapters, out.length);
  }
  return TextDocument(
    converterVersion: txtConverterVersion,
    title: bookTitle,
    chapters: out,
  );
}

// ---------------------------------------------------------------- normalise

String _normalise(String text) {
  var t = text;
  if (t.isNotEmpty && t.codeUnitAt(0) == 0xFEFF) t = t.substring(1);
  if (t.contains('\r')) t = t.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  if (t.contains('\f')) t = t.replaceAll('\f', '\n\n');
  return t.replaceAll(_controls, '');
}

String _clean(String s) => s.replaceAll(_spaces, ' ').trim();

String? _headerTitle(List<String> lines, int markerLine) {
  String? ebook;
  for (var i = 0; i < markerLine && i < 400; i++) {
    final t = _gutTitle.firstMatch(lines[i]);
    if (t != null) return t.group(1);
    ebook ??= _gutEbookOf.firstMatch(lines[i])?.group(1);
  }
  return ebook;
}

String _limitTitle(String s, String fallback) {
  var t = s;
  const max = CompanionTextLimits.txtMaxTitleChars;
  if (t.length > max) {
    var cut = max;
    final u = t.codeUnitAt(cut - 1);
    if (u >= 0xD800 && u <= 0xDBFF) cut--;
    t = t.substring(0, cut).trimRight();
  }
  return t.isEmpty ? fallback : t;
}

// --------------------------------------------------------------- paragraphs

final class _Para {
  _Para(this.lines, this.blankBefore);

  /// Right-trimmed original lines (indent kept) of the paragraph.
  final List<String> lines;
  final int blankBefore;
  int words = 0;
}

List<_Para>? _paragraphs(
  List<String> lines,
  int from,
  int to,
  bool Function()? isCancelled,
) {
  final out = <_Para>[];
  var current = <String>[];
  var blanks = 0;
  var blankBefore = 0;
  void flush() {
    if (current.isEmpty) return;
    final p = _Para(current, blankBefore);
    for (final l in current) {
      p.words += _wordsOf(l);
    }
    out.add(p);
    current = <String>[];
    blanks = 0;
  }

  for (var i = from; i < to; i++) {
    if (i & 0xFFFF == 0 && (isCancelled?.call() ?? false)) return null;
    final l = lines[i].trimRight();
    if (l.trim().isEmpty) {
      flush();
      if (blanks < 1000) blanks++;
      continue;
    }
    if (current.isEmpty) blankBefore = out.isEmpty ? 2 : blanks;
    current.add(l);
  }
  flush();
  return out;
}

int _wordsOf(String line) {
  var n = 0;
  var inWord = false;
  for (var i = 0; i < line.length; i++) {
    final c = line.codeUnitAt(i);
    final space = c == 0x20 || c == 0x09 || c == 0xA0;
    if (!space && !inWord) n++;
    inWord = !space;
  }
  return n;
}

// ------------------------------------------------------------------- reflow

/// One paragraph as rows: lines joined within a row, a line break between
/// rows. Without hard wrapping every line is its own row.
List<List<String>> _reflow(List<_Para> paras) {
  final lengths = <int>[];
  for (final p in paras) {
    for (var i = 0; i + 1 < p.lines.length; i++) {
      lengths.add(p.lines[i].length);
    }
  }
  var lower = -1;
  if (lengths.length >= CompanionTextLimits.txtMinWrappedLines) {
    lengths.sort();
    const tol = CompanionTextLimits.txtWrapToleranceColumns;
    var best = 0;
    var bestTop = 0;
    var lo = 0;
    for (var hi = 0; hi < lengths.length; hi++) {
      while (lengths[hi] - lengths[lo] > tol) {
        lo++;
      }
      if (hi - lo + 1 > best) {
        best = hi - lo + 1;
        bestTop = lengths[hi];
      }
    }
    if (best * 100 >= lengths.length * CompanionTextLimits.txtWrapPercent) {
      lower = bestTop - tol;
    }
  }
  final out = <List<String>>[];
  for (final p in paras) {
    final rows = <String>[];
    final buf = StringBuffer();
    for (var i = 0; i < p.lines.length; i++) {
      final line = p.lines[i];
      final cleaned = _clean(line);
      if (buf.isNotEmpty) buf.write(' ');
      buf.write(cleaned);
      final last = i + 1 == p.lines.length;
      var join = false;
      if (!last && lower >= 0 && line.length >= lower) {
        final next = p.lines[i + 1];
        join = !(next.startsWith('  ') || next.startsWith('\t'));
      }
      if (!join) {
        rows.add(buf.toString());
        buf.clear();
      }
    }
    out.add(rows);
  }
  return out;
}

// ----------------------------------------------------------------- headings

final class _Heading {
  _Heading(this.paragraph, this.title, this.subHeadings) : text = title;
  final int paragraph;
  String title;

  /// The heading line itself (the title also holds merged sub headings).
  final String text;
  final List<_Heading> subHeadings;
}

List<_Heading> _detectHeadings(List<_Para> paras, Set<int> tocParagraphs) {
  final cands = <TxtHeadingCandidate>[];
  for (var i = 0; i < paras.length; i++) {
    final p = paras[i];
    if (p.lines.length > 2) continue;
    final line = _clean(p.lines[0]);
    String? sub;
    if (p.lines.length == 2) {
      sub = _clean(p.lines[1]);
      if (sub.length > 60 || sub.endsWith(',') || sub.endsWith(';')) continue;
    }
    final c = scoreHeading(
      paragraph: i,
      line: line,
      subtitle: sub,
      blankBefore: p.blankBefore,
      nextWords: i + 1 < paras.length ? paras[i + 1].words : 0,
    );
    // A two-line paragraph is only a heading when the second line was used as
    // a subtitle (a bare keyword or numeral); otherwise it is prose.
    if (c != null && (sub == null || c.title.length > line.length)) {
      cands.add(c);
    }
  }
  if (cands.isEmpty) return const [];

  // Repeated running headers: the same non-keyword line three or more times.
  final counts = <String, int>{};
  for (final c in cands) {
    if (c.kind != TxtHeadingKind.keywordOrdinal) {
      counts[c.key] = (counts[c.key] ?? 0) + 1;
    }
  }
  final kept = [
    for (final c in cands)
      if (c.kind == TxtHeadingKind.keywordOrdinal || (counts[c.key] ?? 0) < 3)
        c,
  ];

  // Words of body text between candidate i and i + 1.
  int gap(int a, int b) {
    var w = 0;
    for (var i = kept[a].paragraph + 1; i < kept[b].paragraph; i++) {
      w += paras[i].words;
    }
    return w;
  }

  // Table of contents: runs of close candidates; keep only the last.
  final afterToc = <TxtHeadingCandidate>[];
  var i = 0;
  while (i < kept.length) {
    var j = i;
    while (j + 1 < kept.length &&
        gap(j, j + 1) < CompanionTextLimits.txtMinChapterWords) {
      j++;
    }
    final len = j - i + 1;
    var repeats = false;
    final seen = <String>{};
    for (var k = i; k <= j; k++) {
      final f = kept[k].family.isEmpty ? kept[k].kind.name : kept[k].family;
      if (!seen.add(f)) repeats = true;
    }
    if (len >= 4 || (len == 3 && repeats)) {
      for (var k = i; k < j; k++) {
        tocParagraphs.add(kept[k].paragraph);
      }
      afterToc.add(kept[j]);
    } else {
      for (var k = i; k <= j; k++) {
        afterToc.add(kept[k]);
      }
    }
    i = j + 1;
  }

  // Spacing: merge a part or book heading with the one right below it; drop
  // other candidates that come too soon after the previous one.
  final out = <_Heading>[];
  TxtHeadingCandidate? prev;
  for (final c in afterToc) {
    if (prev == null) {
      out.add(_Heading(c.paragraph, c.title, []));
      prev = c;
      continue;
    }
    var w = 0;
    for (var k = prev.paragraph + 1; k < c.paragraph; k++) {
      w += paras[k].words;
    }
    if (w == 0 && prev.rank < c.rank) {
      out.last.subHeadings.add(_Heading(c.paragraph, c.title, []));
      prev = c;
    } else if (w >= CompanionTextLimits.txtMinChapterWords) {
      out.add(_Heading(c.paragraph, c.title, []));
      prev = c;
    }
  }
  for (final h in out) {
    for (final s in h.subHeadings) {
      h.title = '${h.title}: ${s.title}';
    }
  }
  return out;
}

// -------------------------------------------------------------------- emit

final class _RawChapter {
  _RawChapter(
    this.title,
    this.start,
    this.end,
    this.subHeadings, {
    this.headingText,
  });
  final String title;
  final int start;
  final int end;
  final List<_Heading> subHeadings;
  final String? headingText;
}

void _emit(
  _RawChapter c,
  List<_Para> paras,
  List<List<String>> rows,
  Set<int> toc,
  List<TextChapter> out,
) {
  final subs = {for (final s in c.subHeadings) s.paragraph};
  var blocks = <TextBlock>[];
  var chars = 0;
  var part = 1;
  final baseTitle = _limitTitle(c.title, CompanionTextLimits.txtFallbackTitle);

  void closeSection() {
    if (blocks.isEmpty) return;
    final id = 'c${out.length + 1}';
    final title = part == 1
        ? baseTitle
        : _limitTitle(
            '${baseTitle.length > 100 ? baseTitle.substring(0, 100) : baseTitle} ($part)',
            baseTitle,
          );
    final first = blocks.first;
    blocks[0] = _withStartAnchor(first);
    out.add(TextChapter(id: id, title: title, blocks: blocks));
    blocks = <TextBlock>[];
    chars = 0;
    part++;
  }

  for (var i = c.start; i < c.end; i++) {
    if (out.length >= CompanionTextLimits.maxTextChapters) return;
    if (c.headingText != null && i == c.start) {
      blocks.add(
        HeadingBlock(1, [TextRun(_limitTitle(c.headingText!, baseTitle))]),
      );
      continue;
    }
    if (toc.contains(i)) continue;
    if (subs.contains(i)) {
      blocks.add(
        HeadingBlock(2, [
          TextRun(_limitTitle(_clean(paras[i].lines.join(' ')), baseTitle)),
        ]),
      );
      continue;
    }
    for (final b in _blocksOf(rows[i])) {
      final size = b.plainText.length;
      if (blocks.isNotEmpty &&
          (chars + size > CompanionTextLimits.txtMaxSectionChars ||
              blocks.length >= CompanionTextLimits.txtMaxSectionBlocks)) {
        closeSection();
        if (out.length >= CompanionTextLimits.maxTextChapters) return;
      }
      blocks.add(b);
      chars += size;
    }
  }
  closeSection();
}

TextBlock _withStartAnchor(TextBlock b) {
  const a = ['start'];
  return switch (b) {
    HeadingBlock() => HeadingBlock(b.level, b.spans, anchorIds: a),
    ParagraphBlock() => ParagraphBlock(b.spans, anchorIds: a),
    _ => b,
  };
}

/// Blocks for the rows of one paragraph, split where a block would pass the
/// paragraph or row limits.
Iterable<TextBlock> _blocksOf(List<String> rows) sync* {
  const maxChars = CompanionTextLimits.txtMaxParagraphChars;
  const maxRows = CompanionTextLimits.txtMaxRowsPerBlock;
  var cur = <String>[];
  var curChars = 0;
  TextBlock make(List<String> r) {
    final spans = <TextSpanNode>[];
    for (var i = 0; i < r.length; i++) {
      if (i > 0) spans.add(const LineBreakSpan());
      spans.add(TextRun(r[i]));
    }
    return ParagraphBlock(spans);
  }

  for (final row in rows) {
    if (row.length > maxChars) {
      if (cur.isNotEmpty) {
        yield make(cur);
        cur = <String>[];
        curChars = 0;
      }
      var start = 0;
      while (start < row.length) {
        var end = start + maxChars;
        if (end >= row.length) {
          end = row.length;
        } else {
          var sp = end;
          final floor = end - 500 > start ? end - 500 : start;
          while (sp > floor && row.codeUnitAt(sp) != 0x20) {
            sp--;
          }
          if (sp > floor) {
            end = sp;
          } else {
            final u = row.codeUnitAt(end - 1);
            if (u >= 0xD800 && u <= 0xDBFF) end--;
          }
        }
        final piece = row.substring(start, end).trim();
        if (piece.isNotEmpty) yield make([piece]);
        start = end;
      }
      continue;
    }
    if (cur.isNotEmpty &&
        (curChars + row.length > maxChars || cur.length >= maxRows)) {
      yield make(cur);
      cur = <String>[];
      curChars = 0;
    }
    if (row.isNotEmpty) {
      cur.add(row);
      curChars += row.length;
    }
  }
  if (cur.isNotEmpty) yield make(cur);
}
