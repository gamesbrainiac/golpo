/// Chapters of a converted MOBI book, shared by the MOBI 6 and KF8
/// converters (add-companion-texts tasks 2.8 and 2.24) so their chapter
/// lists look alike: the contents entries, page breaks (KF8: part
/// boundaries) and headings, the TXT heuristics, "Front matter", the
/// section limits, unique anchors and links relinked to their chapters.
///
/// The book is a list of top-level blocks cut into [MobiUnit]s, each a run
/// of blocks that a boundary may start.
library;

import '../epub/xhtml_converter.dart' show textBlockWithAnchors;
import '../epub/xml_reader.dart' show collapseWhitespace;
import '../ingest/limits.dart';
import '../model/text_model.dart';
import '../txt/txt_headings.dart';
import 'mobi6_converter.dart'
    show MobiChapterFailure, MobiChapterProblem, mobiFrontMatterTitle;
import 'mobi_indx.dart';

/// One run of converted blocks a chapter boundary may start.
final class MobiUnit {
  MobiUnit(this.offset, this.blockStart);

  /// Byte offset of the unit in the text (for failures and logs).
  final int offset;

  /// Index of its first top-level block.
  final int blockStart;
  int blockCount = 0;

  /// It starts at a page break (KF8: a part boundary).
  bool pageBreak = false;

  /// The contents entries (indexes into the contents list) that start here.
  final List<int> toc = [];
  bool truncated = false;

  /// Why its markup was left out, or null.
  String? failure;
}

final RegExp _titleControls = RegExp(r'[\x00-\x1F\x7F]');

/// [raw] as a plain, bounded title ('' when nothing is left).
String mobiTitle(String raw) {
  var t = collapseWhitespace(raw.replaceAll(_titleControls, ' '));
  const max = CompanionTextLimits.maxMobiTitleChars;
  if (t.length > max) {
    var cut = max;
    final u = t.codeUnitAt(cut - 1);
    if (u >= 0xD800 && u <= 0xDBFF) cut--;
    t = t.substring(0, cut).trimRight();
  }
  return t;
}

/// A chapter starting at top-level block [block]; [title] null means "from
/// its first heading or text".
final class MobiChapterStart {
  MobiChapterStart(this.block, this.title);
  final int block;
  String? title;
}

List<MobiChapterStart> mobiChaptersByContents(
  List<MobiUnit> units,
  List<MobiTocEntry> toc,
) {
  final out = <MobiChapterStart>[];
  for (final u in units) {
    if (u.blockCount == 0 || u.toc.isEmpty) continue;
    final entries = [for (final i in u.toc) toc[i]];
    final titles = <String>[];
    final sameDepth = entries.every((e) => e.depth == entries.first.depth);
    final ordered = sameDepth
        ? entries.take(1)
        : ([...entries]..sort((a, b) => a.depth.compareTo(b.depth)));
    for (final e in ordered) {
      if (e.title.isNotEmpty && !titles.contains(e.title)) titles.add(e.title);
    }
    out.add(
      MobiChapterStart(u.blockStart, titles.isEmpty ? null : titles.join(': ')),
    );
  }
  if (out.isEmpty) return out;
  if (out.first.block > 0) {
    out.insert(0, MobiChapterStart(0, mobiFrontMatterTitle));
  }
  return out;
}

/// Page breaks plus headings. With page breaks: every page break, and every
/// heading at or above the most frequent level of the headings that open
/// the page-break sections. Without: every heading at or above the most
/// frequent level of `h1` to `h3`, when there are at least
/// [CompanionTextLimits.txtMinHeadings]. Ties go to the higher level. A
/// boundary heading right after another (not after a page break) joins it
/// ("Part One: Chapter 1"). Null when neither applies.
List<MobiChapterStart>? mobiChaptersByPageBreaksAndHeadings(
  List<TextBlock> blocks,
  List<MobiUnit> units,
) {
  final breaks = <int>{
    for (final u in units)
      if (u.blockCount > 0 && u.pageBreak && u.blockStart > 0) u.blockStart,
  };
  int? level(int i) {
    final b = blocks[i];
    return b is HeadingBlock ? b.level : null;
  }

  final bounds = <int>{...breaks};
  if (breaks.isNotEmpty) {
    final lead = [
      for (final s in {0, ...breaks}) ?level(s),
    ];
    if (lead.isNotEmpty) {
      final top = _mostFrequent(lead);
      for (var i = 0; i < blocks.length; i++) {
        final l = level(i);
        if (l != null && l <= top) bounds.add(i);
      }
    }
  } else {
    final levels = [
      for (var i = 0; i < blocks.length; i++)
        if (level(i) case final l? when l <= 3) l,
    ];
    if (levels.isEmpty) return null;
    final top = _mostFrequent(levels);
    for (var i = 0; i < blocks.length; i++) {
      final l = level(i);
      if (l != null && l <= top) bounds.add(i);
    }
    if (bounds.length < CompanionTextLimits.txtMinHeadings) return null;
  }
  final sorted = bounds.toList()..sort();
  final out = <MobiChapterStart>[];
  if (sorted.isEmpty || sorted.first != 0) out.add(MobiChapterStart(0, null));
  var last = -2;
  for (final b in sorted) {
    final heading = blocks[b] is HeadingBlock;
    if (out.isNotEmpty &&
        last == b - 1 &&
        !breaks.contains(b) &&
        heading &&
        blocks[b - 1] is HeadingBlock) {
      final prev = out.last;
      prev.title =
          '${prev.title ?? mobiTitle(blocks[b - 1].plainText)}: '
          '${mobiTitle(blocks[b].plainText)}';
      last = b;
      continue;
    }
    out.add(
      MobiChapterStart(b, heading ? mobiTitle(blocks[b].plainText) : null),
    );
    last = b;
  }
  return out;
}

/// The value [values] holds most often; ties go to the smallest (the
/// higher heading level).
int _mostFrequent(List<int> values) {
  final counts = <int, int>{};
  for (final v in values) {
    counts[v] = (counts[v] ?? 0) + 1;
  }
  var best = values.first;
  for (final e in counts.entries) {
    final c = counts[best]!;
    if (e.value > c || (e.value == c && e.key < best)) best = e.key;
  }
  return best;
}

/// A top-level block as the TXT heading detector sees it.
final class _BlockParagraph implements TxtParagraph {
  _BlockParagraph(TextBlock b, this.blankBefore)
    : lines = (b is ParagraphBlock || b is HeadingBlock)
          ? [
              for (final l in b.plainText.split('\n'))
                if (l.trim().isNotEmpty) l.trim(),
            ]
          : const [],
      words = _words(b.plainText);

  @override
  final List<String> lines;
  @override
  final int blankBefore;
  @override
  final int words;
}

int _words(String s) {
  var n = 0;
  var inWord = false;
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    final space = c == 0x20 || c == 0x09 || c == 0x0A || c == 0xA0;
    if (!space && !inWord) n++;
    inWord = !space;
  }
  return n;
}

/// The TXT heuristics over the paragraphs (a paragraph counts as set off by
/// one blank line). Null when fewer than
/// [CompanionTextLimits.txtMinHeadings] headings are found. Text before the
/// first heading is "Front matter" when long enough, else joins the first
/// chapter.
List<MobiChapterStart>? mobiChaptersByHeuristics(List<TextBlock> blocks) {
  final paras = [
    for (var i = 0; i < blocks.length; i++)
      _BlockParagraph(blocks[i], i == 0 ? 2 : 1),
  ];
  final headings = detectTxtHeadings(paras, <int>{});
  if (headings.length < CompanionTextLimits.txtMinHeadings) return null;
  final out = [
    for (final h in headings) MobiChapterStart(h.paragraph, mobiTitle(h.title)),
  ];
  final first = out.first.block;
  if (first > 0) {
    var words = 0;
    for (var i = 0; i < first; i++) {
      words += paras[i].words;
    }
    if (words >= CompanionTextLimits.txtMinChapterWords) {
      out.insert(0, MobiChapterStart(0, mobiFrontMatterTitle));
    } else {
      out[0] = MobiChapterStart(0, out.first.title);
    }
  }
  return out;
}

final class MobiBook {
  final List<TextChapter> chapters = [];
  final List<MobiChapterFailure> failures = [];
  final List<String> truncated = [];
}

/// The chapters from [starts]: parts past the section limits, anchors made
/// unique in each chapter, internal links pointed at the chapter that holds
/// their anchor (or made plain text when none does).
MobiBook assembleMobiChapters(
  List<TextBlock> blocks,
  List<MobiUnit> units,
  List<MobiChapterStart> starts,
  String bookTitle,
  void Function(String) warn, {
  required bool textCut,
}) {
  final book = MobiBook();
  if (blocks.isEmpty) return book;
  final sorted = <MobiChapterStart>[];
  for (final s in starts..sort((a, b) => a.block.compareTo(b.block))) {
    if (s.block < 0 || s.block >= blocks.length) continue;
    if (sorted.isNotEmpty && sorted.last.block == s.block) continue;
    sorted.add(s);
  }
  if (sorted.isEmpty || sorted.first.block != 0) {
    sorted.insert(0, MobiChapterStart(0, null));
  }
  final fallback = mobiTitle(bookTitle).isEmpty
      ? CompanionTextLimits.txtFallbackTitle
      : mobiTitle(bookTitle);
  final raw = <(String id, String title, List<TextBlock> blocks, int from)>[];
  var cut = false;
  for (var k = 0; k < sorted.length && !cut; k++) {
    final from = sorted[k].block;
    final to = k + 1 < sorted.length ? sorted[k + 1].block : blocks.length;
    final base = _chapterTitle(sorted[k].title, blocks, from, to, fallback);
    var part = 1;
    var at = from;
    while (at < to) {
      if (raw.length >= CompanionTextLimits.maxTextChapters) {
        warn('more chapters than the limit; the rest was left out');
        cut = true;
        break;
      }
      var chars = 0;
      var nodes = 0;
      var end = at;
      while (end < to) {
        final b = blocks[end];
        final c = b.plainText.length;
        final n = _nodes(b);
        if (end > at &&
            (chars + c > CompanionTextLimits.mobiMaxSectionChars ||
                nodes + n > CompanionTextLimits.mobiMaxSectionNodes ||
                end - at >= CompanionTextLimits.mobiMaxSectionBlocks)) {
          break;
        }
        chars += c;
        nodes += n;
        end++;
      }
      final title = part == 1
          ? base
          : mobiTitle(
              '${base.length > 180 ? base.substring(0, 180) : base} ($part)',
            );
      raw.add(('c${raw.length + 1}', title, blocks.sublist(at, end), at));
      part++;
      at = end;
    }
  }

  // Anchors: unique per chapter; each resolves to its first chapter.
  final chapterOf = <String, String>{};
  final cleaned = <List<TextBlock>>[];
  for (final (id, _, list, _) in raw) {
    final seen = <String>{};
    final out = <TextBlock>[];
    for (final b in list) {
      final keep = [
        for (final a in b.anchorIds)
          if (seen.add(a)) a,
      ];
      for (final a in keep) {
        chapterOf.putIfAbsent(a, () => id);
      }
      out.add(
        keep.length == b.anchorIds.length ? b : textBlockWithAnchors(b, keep),
      );
    }
    cleaned.add(out);
  }
  final relink = _Relinker(chapterOf);
  for (var k = 0; k < raw.length; k++) {
    final (id, title, _, _) = raw[k];
    book.chapters.add(
      TextChapter(id: id, title: title, blocks: relink.blocks(cleaned[k])),
    );
  }

  String chapterAt(int block) {
    var id = raw.isEmpty ? '' : raw.first.$1;
    for (final (cid, _, _, from) in raw) {
      if (from > block) break;
      id = cid;
    }
    return id;
  }

  for (final u in units) {
    final at = u.blockStart < blocks.length ? u.blockStart : blocks.length - 1;
    if (u.truncated) {
      final id = chapterAt(at);
      if (!book.truncated.contains(id)) book.truncated.add(id);
    }
    if (u.failure != null) {
      book.failures.add(
        MobiChapterFailure(
          chapterId: chapterAt(at),
          offset: u.offset,
          problem: MobiChapterProblem.unconvertible,
          detail: u.failure!,
        ),
      );
    }
  }
  if ((textCut || cut) && raw.isNotEmpty) {
    final id = raw.last.$1;
    if (!book.truncated.contains(id)) book.truncated.add(id);
  }
  return book;
}

/// [given], or the first heading or text of the chapter, or [fallback].
String _chapterTitle(
  String? given,
  List<TextBlock> blocks,
  int from,
  int to,
  String fallback,
) {
  if (given != null && mobiTitle(given).isNotEmpty) return mobiTitle(given);
  for (var i = from; i < to && i < from + 50; i++) {
    final b = blocks[i];
    if (b is HeadingBlock && mobiTitle(b.plainText).isNotEmpty) {
      return mobiTitle(b.plainText);
    }
  }
  for (var i = from; i < to && i < from + 50; i++) {
    final t = mobiTitle(blocks[i].plainText);
    if (t.isEmpty) continue;
    if (t.length <= 60) return t;
    var cut = t.lastIndexOf(' ', 60);
    if (cut < 20) cut = 60;
    final u = t.codeUnitAt(cut - 1);
    if (u >= 0xD800 && u <= 0xDBFF) cut--;
    return '${t.substring(0, cut).trimRight()}…';
  }
  return fallback;
}

int _nodes(TextBlock b) =>
    1 +
    switch (b) {
      ParagraphBlock(:final spans) ||
      HeadingBlock(:final spans) => _spanNodes(spans),
      BlockQuoteBlock(:final blocks) => blocks.fold(0, (a, c) => a + _nodes(c)),
      ListBlock(:final items) => items.fold(
        0,
        (a, i) => a + i.blocks.fold(0, (x, c) => x + _nodes(c)),
      ),
      TableBlock(:final rows) => rows.fold(
        0,
        (a, r) => a + r.fold(0, (x, c) => x + 1 + _spanNodes(c.spans)),
      ),
      _ => 0,
    };

int _spanNodes(List<TextSpanNode> spans) {
  var n = 0;
  for (final s in spans) {
    n +=
        1 +
        switch (s) {
          StyledSpan(:final children) ||
          LinkSpan(:final children) ||
          NoteReferenceSpan(:final children) => _spanNodes(children),
          _ => 0,
        };
  }
  return n;
}

/// Points internal links at the chapter that holds their anchor; a link
/// whose anchor no chapter holds keeps its text only.
final class _Relinker {
  _Relinker(this._chapterOf);
  final Map<String, String> _chapterOf;

  InternalLinkTarget? _resolve(InternalLinkTarget t) {
    final anchor = t.anchorId;
    if (anchor == null) return null;
    final chapter = _chapterOf[anchor];
    return chapter == null ? null : InternalLinkTarget(chapter, anchor);
  }

  List<TextSpanNode> spans(List<TextSpanNode> list) {
    final out = <TextSpanNode>[];
    for (final s in list) {
      switch (s) {
        case TextRun() || LineBreakSpan():
          out.add(s);
        case StyledSpan(:final style, :final children):
          out.add(StyledSpan(style, spans(children)));
        case LinkSpan(:final target, :final children):
          if (target is InternalLinkTarget) {
            final r = _resolve(target);
            out.addAll(
              r == null ? spans(children) : [LinkSpan(r, spans(children))],
            );
          } else {
            out.add(LinkSpan(target, spans(children)));
          }
        case NoteReferenceSpan(:final target, :final children):
          final r = _resolve(target);
          out.addAll(
            r == null
                ? spans(children)
                : [NoteReferenceSpan(r, spans(children))],
          );
      }
    }
    return out;
  }

  TextBlock block(TextBlock b) => switch (b) {
    ParagraphBlock(:final spans, :final anchorIds) => ParagraphBlock(
      this.spans(spans),
      anchorIds: anchorIds,
      layout: b.layout,
    ),
    HeadingBlock(:final level, :final spans, :final anchorIds) => HeadingBlock(
      level,
      this.spans(spans),
      anchorIds: anchorIds,
      layout: b.layout,
    ),
    BlockQuoteBlock(:final blocks, :final anchorIds) => BlockQuoteBlock(
      this.blocks(blocks),
      anchorIds: anchorIds,
      layout: b.layout,
    ),
    ListBlock(:final ordered, :final items, :final start, :final anchorIds) =>
      ListBlock(
        ordered: ordered,
        start: start,
        items: [for (final i in items) TextListItem(blocks(i.blocks))],
        anchorIds: anchorIds,
        layout: b.layout,
      ),
    TableBlock(:final rows, :final anchorIds) => TableBlock(
      [
        for (final r in rows)
          [for (final c in r) TextTableCell(spans(c.spans), header: c.header)],
      ],
      anchorIds: anchorIds,
      layout: b.layout,
    ),
    PreformattedBlock() || HorizontalRuleBlock() || TextImageBlock() => b,
  };

  List<TextBlock> blocks(List<TextBlock> list) => [
    for (final b in list) block(b),
  ];
}
