/// Chapter boundaries of a converted EPUB (add-companion-texts task 2.31,
/// design D4): the book's own table of contents decides them, not only its
/// file layout.
///
/// Converted spine documents arrive one per chapter. Two rules then apply,
/// both only when the book has a navigation document or an NCX:
///
/// - A document that contents entries target at fragments inside it (several
///   stories or chapters in one file) is cut before each targeted top-level
///   block. Each piece is titled by its entry. What comes before the first
///   target stays a chapter of its own only when it has a heading (a title
///   page, the Project Gutenberg header); otherwise it opens the first piece.
/// - A document that no contents entry targets and that has no heading of its
///   own, right after a document the first rule cut (one body split over
///   files by size, as Project Gutenberg does), continues the last piece and
///   joins it. Other documents without an entry (fixed-layout pages, a
///   dedication) stay chapters of their own.
///
/// Internal links and note references are moved to the chapter that now holds
/// their anchor. Pure: no file is read.
library;

import '../ingest/limits.dart';
import '../model/text_links.dart' show retargetInternalLinks;
import '../model/text_model.dart';
import 'epub_package.dart';

/// The chapters of [package] from [chapters], which holds one converted
/// chapter per linear spine document in spine order; [failed] are the ids of
/// documents that could not be converted (never cut or joined). Returns
/// [chapters] itself when nothing changes or the lists do not line up (a
/// cancelled run).
List<TextChapter> splitEpubChapters(
  EpubPackage package,
  List<TextChapter> chapters, {
  Set<String> failed = const {},
}) {
  if (package.contentsSource == EpubContentsSource.spine) return chapters;
  final linear = [
    for (var i = 0; i < package.spine.length; i++)
      if (package.spine[i].linear) i,
  ];
  if (linear.length != chapters.length) return chapters;
  final targeted = {for (final e in package.contents) e.spineIndex};
  final fragments = <int, List<EpubContentsEntry>>{};
  for (final e in package.contents) {
    if (e.fragment != null) (fragments[e.spineIndex] ??= []).add(e);
  }
  final usedIds = {for (final c in chapters) c.id};
  // Old chapter id to (anchor to new chapter id), and to the chapter an
  // anchorless link now opens.
  final moved = <String, Map<String, String>>{};
  final opens = <String, String>{};
  final out = <TextChapter>[];
  var changed = false;
  // Whether the chapter at the end of [out] is a piece of a cut document (or
  // joined onto one).
  var afterCut = false;

  for (var k = 0; k < chapters.length; k++) {
    final c = chapters[k];
    final spineIndex = linear[k];
    if (c.blocks.isEmpty || failed.contains(c.id)) {
      out.add(c);
      afterCut = false;
      continue;
    }
    if (afterCut &&
        !targeted.contains(spineIndex) &&
        !c.blocks.any((b) => b is HeadingBlock)) {
      final before = out.removeLast();
      out.add(
        TextChapter(
          id: before.id,
          title: before.title,
          blocks: [...before.blocks, ...c.blocks],
        ),
      );
      _record(moved, c.id, c.blocks, before.id);
      opens[c.id] = before.id;
      changed = true;
      continue;
    }
    afterCut = false;
    final starts = _starts(c, fragments[spineIndex] ?? const []);
    if (starts.isEmpty || (starts.length == 1 && starts.containsKey(0))) {
      out.add(c);
      continue;
    }
    final points = starts.keys.toList()..sort();
    final pieces = <(int, int, String)>[];
    final lead = c.blocks.sublist(0, points.first);
    final leadOwn = lead.any((b) => b is HeadingBlock);
    if (leadOwn) {
      final ownEntry = package.contents.any(
        (e) => e.spineIndex == spineIndex && e.fragment == null,
      );
      pieces.add((
        0,
        points.first,
        ownEntry ? c.title : (_headingTitle(lead) ?? c.title),
      ));
    }
    for (var p = 0; p < points.length; p++) {
      final from = p == 0 && !leadOwn ? 0 : points[p];
      final to = p + 1 < points.length ? points[p + 1] : c.blocks.length;
      pieces.add((from, to, starts[points[p]]!));
    }
    if (out.length + (chapters.length - k) + pieces.length - 1 >
        CompanionTextLimits.maxTextChapters) {
      out.add(c);
      continue;
    }
    for (var p = 0; p < pieces.length; p++) {
      final (from, to, title) = pieces[p];
      final id = p == 0 ? c.id : _uniqueId('${c.id}-${p + 1}', usedIds);
      final blocks = c.blocks.sublist(from, to);
      out.add(TextChapter(id: id, title: title, blocks: blocks));
      if (p > 0) _record(moved, c.id, blocks, id);
    }
    changed = true;
    afterCut = true;
  }
  if (!changed) return chapters;
  return retargetInternalLinks(out, (target) {
    final anchor = target.anchorId;
    final to = anchor == null ? opens[target.chapterId] : null;
    final byAnchor = anchor == null ? null : moved[target.chapterId]?[anchor];
    final id = byAnchor ?? to;
    return id == null ? target : InternalLinkTarget(id, anchor);
  });
}

/// The block index each contents entry of [entries] starts at in [c] (top-
/// level blocks only), with the first entry's title for each block.
Map<int, String> _starts(TextChapter c, List<EpubContentsEntry> entries) {
  if (entries.isEmpty) return const {};
  final blockOf = <String, int>{};
  for (var b = 0; b < c.blocks.length; b++) {
    for (final id in c.blocks[b].anchorIds) {
      blockOf.putIfAbsent(id, () => b);
    }
  }
  final starts = <int, String>{};
  for (final e in entries) {
    final b = blockOf[e.fragment];
    if (b != null) starts.putIfAbsent(b, () => e.title);
  }
  return starts;
}

/// Notes that every anchor in [blocks] (nested ones too) of the old chapter
/// [from] now lives in chapter [to].
void _record(
  Map<String, Map<String, String>> moved,
  String from,
  List<TextBlock> blocks,
  String to,
) {
  final map = moved[from] ??= {};
  void walk(TextBlock b) {
    for (final id in b.anchorIds) {
      map[id] = to;
    }
    if (b is BlockQuoteBlock) b.blocks.forEach(walk);
    if (b is ListBlock) {
      for (final i in b.items) {
        i.blocks.forEach(walk);
      }
    }
  }

  blocks.forEach(walk);
}

/// The first heading's text in [blocks], white space collapsed and cut to
/// [CompanionTextLimits.maxEpubTitleChars] characters; null when empty.
String? _headingTitle(List<TextBlock> blocks) {
  for (final b in blocks) {
    if (b is! HeadingBlock) continue;
    final t = b.plainText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.isEmpty) continue;
    final runes = t.runes;
    if (runes.length <= CompanionTextLimits.maxEpubTitleChars) return t;
    return String.fromCharCodes(
      runes.take(CompanionTextLimits.maxEpubTitleChars),
    );
  }
  return null;
}

String _uniqueId(String base, Set<String> used) {
  var id = base;
  for (var n = 2; !used.add(id); n++) {
    id = '$base-$n';
  }
  return id;
}
