/// Link, footnote and anchor resolution over a converted text (add-companion-
/// texts task 2.6; design D4, D7; spec "EPUB navigation and internal links"
/// and "External link"): a book-level pass that leaves no dangling internal
/// reference, a lookup from (chapter id, anchor id) to a [TextLocation], note
/// bodies the reader can show in place, and the classification of external
/// addresses.
///
/// Pure Dart over the model only (no parsing, no I/O), so every converter
/// (EPUB, MOBI) shares it and it works on a document read back from the
/// cache.
library;

import '../ingest/limits.dart';
import 'text_model.dart';
import 'text_position.dart';

/// What [resolveBookLinks] did.
final class BookLinkResolution {
  const BookLinkResolution({
    required this.chapters,
    required this.brokenLinks,
    required this.brokenNotes,
    required this.removedBacklinks,
  });

  /// The chapters with every dangling internal link or note reference
  /// replaced by its own text and every note backlink removed.
  final List<TextChapter> chapters;

  /// Internal links that pointed at a missing chapter or anchor.
  final int brokenLinks;

  /// Note references that pointed at a missing note.
  final int brokenNotes;

  /// Backlink markers ("↩") removed.
  final int removedBacklinks;

  /// One English line for the logs, or null when nothing was repaired.
  String? get warning {
    if (brokenLinks == 0 && brokenNotes == 0) return null;
    return '$brokenLinks internal links and $brokenNotes note references '
        'pointed at missing targets and are shown as plain text';
  }
}

final RegExp _backlinkText = RegExp(
  r'^[\s\u21A9\u21A5\u21B5\u23CE\u2191\u2934\u21B0\uFE0E\uFE0F^\[\]()]+$',
);

/// Whether [text] is only a "back to the text" marker such as "↩".
bool _isBacklinkMarker(String text) => _backlinkText.hasMatch(text);

/// Checks every internal link and note reference of [chapters] against their
/// final anchors. A link whose chapter or anchor does not exist, and a note
/// reference whose note does not exist, becomes its own text: the model never
/// holds a dangling reference. A link to a chapter without an anchor resolves
/// to the chapter start and always stays. A link whose text is only a
/// backlink marker ("↩") is removed, since it would lead out of the note.
///
/// Idempotent and linear in the size of the text. Run it after anything that
/// can drop blocks or anchors (truncation, failed chapters, images).
BookLinkResolution resolveBookLinks(List<TextChapter> chapters) {
  final index = TextAnchorIndex.build(chapters);
  final pass = _Pass(index);
  final out = [
    for (final c in chapters)
      TextChapter(
        id: c.id,
        title: c.title,
        blocks: [for (final b in c.blocks) pass.block(b)],
      ),
  ];
  return BookLinkResolution(
    chapters: out,
    brokenLinks: pass.brokenLinks,
    brokenNotes: pass.brokenNotes,
    removedBacklinks: pass.backlinks,
  );
}

/// Rewrites the target of every internal link and note reference of
/// [chapters] through [map] (add-companion-texts task 2.31: an EPUB document
/// cut into several chapters moves its anchors to the new chapter ids). Run
/// it before [resolveBookLinks], which then checks the new targets.
List<TextChapter> retargetInternalLinks(
  List<TextChapter> chapters,
  InternalLinkTarget Function(InternalLinkTarget target) map,
) {
  List<TextSpanNode> spans(List<TextSpanNode> list) => [
    for (final s in list)
      switch (s) {
        StyledSpan() => StyledSpan(s.style, spans(s.children)),
        LinkSpan(:final InternalLinkTarget target) => LinkSpan(
          map(target),
          spans(s.children),
        ),
        LinkSpan() => LinkSpan(s.target, spans(s.children)),
        NoteReferenceSpan() => NoteReferenceSpan(
          map(s.target),
          spans(s.children),
        ),
        _ => s,
      },
  ];
  return [
    for (final c in chapters)
      TextChapter(
        id: c.id,
        title: c.title,
        blocks: [for (final b in c.blocks) _mapBlock(b, spans)],
      ),
  ];
}

/// [b] with every span list passed through [spans], nested blocks too.
TextBlock _mapBlock(
  TextBlock b,
  List<TextSpanNode> Function(List<TextSpanNode> list) spans,
) => switch (b) {
  ParagraphBlock() => ParagraphBlock(
    spans(b.spans),
    anchorIds: b.anchorIds,
    layout: b.layout,
  ),
  HeadingBlock() => HeadingBlock(
    b.level,
    spans(b.spans),
    anchorIds: b.anchorIds,
    layout: b.layout,
  ),
  BlockQuoteBlock() => BlockQuoteBlock(
    [for (final c in b.blocks) _mapBlock(c, spans)],
    anchorIds: b.anchorIds,
    layout: b.layout,
  ),
  ListBlock() => ListBlock(
    ordered: b.ordered,
    start: b.start,
    items: [
      for (final i in b.items)
        TextListItem([for (final c in i.blocks) _mapBlock(c, spans)]),
    ],
    anchorIds: b.anchorIds,
    layout: b.layout,
  ),
  TableBlock() => TableBlock(
    [
      for (final r in b.rows)
        [for (final c in r) TextTableCell(spans(c.spans), header: c.header)],
    ],
    anchorIds: b.anchorIds,
    layout: b.layout,
  ),
  _ => b,
};

final class _Pass {
  _Pass(this.index);

  final TextAnchorIndex index;
  var brokenLinks = 0;
  var brokenNotes = 0;
  var backlinks = 0;

  TextBlock block(TextBlock b) => _mapBlock(b, spans);

  List<TextSpanNode> spans(List<TextSpanNode> list) {
    final out = <TextSpanNode>[];
    for (final s in list) {
      switch (s) {
        case StyledSpan():
          out.add(StyledSpan(s.style, spans(s.children)));
        case LinkSpan(:final target, :final children):
          switch (target) {
            case ExternalLinkTarget():
              out.add(LinkSpan(target, spans(children)));
            case InternalLinkTarget():
              if (_isBacklinkMarker(s.plainText)) {
                backlinks++;
                _trimTrailingSpace(out);
              } else if (index.locate(target) == null) {
                brokenLinks++;
                out.addAll(spans(children));
              } else {
                out.add(LinkSpan(target, spans(children)));
              }
          }
        case NoteReferenceSpan(:final target, :final children):
          if (index.locate(target) == null) {
            brokenNotes++;
            out.addAll(spans(children));
          } else {
            out.add(NoteReferenceSpan(target, spans(children)));
          }
        default:
          out.add(s);
      }
    }
    return out;
  }

  static void _trimTrailingSpace(List<TextSpanNode> out) {
    if (out.isNotEmpty && out.last is TextRun) {
      final text = (out.last as TextRun).text.trimRight();
      out.removeLast();
      if (text.isNotEmpty) out.add(TextRun(text));
    }
  }
}

/// A note shown in place: the blocks of the note, with note references and
/// links inside it left as plain text (nested notes are not followed).
final class NoteBody {
  const NoteBody(this.blocks, {required this.location});

  final List<TextBlock> blocks;

  /// Where the note lives, for a "go to note" action.
  final TextLocation location;
}

/// Lookup from (chapter id, anchor id) to a [TextLocation], built once from
/// the converted chapters without parsing anything again.
///
/// Chapter indexes are positions in the list given to [build]; the first
/// block that lists an anchor id owns it.
final class TextAnchorIndex {
  TextAnchorIndex._(this._chapters, this._chapterIndex, this._anchors);

  /// Indexes [chapters].
  factory TextAnchorIndex.build(List<TextChapter> chapters) {
    final chapterIndex = <String, int>{};
    final anchors = <String, Map<String, int>>{};
    for (var c = 0; c < chapters.length; c++) {
      final chapter = chapters[c];
      if (chapterIndex.containsKey(chapter.id)) continue;
      chapterIndex[chapter.id] = c;
      final map = anchors[chapter.id] = <String, int>{};
      for (var b = 0; b < chapter.blocks.length; b++) {
        for (final id in chapter.blocks[b].anchorIds) {
          map.putIfAbsent(id, () => b);
        }
      }
    }
    return TextAnchorIndex._(chapters, chapterIndex, anchors);
  }

  final List<TextChapter> _chapters;
  final Map<String, int> _chapterIndex;
  final Map<String, Map<String, int>> _anchors;

  /// Whether a chapter with [chapterId] exists.
  bool hasChapter(String chapterId) => _chapterIndex.containsKey(chapterId);

  /// Total anchors indexed.
  int get anchorCount {
    var n = 0;
    for (final m in _anchors.values) {
      n += m.length;
    }
    return n;
  }

  /// The place of [anchorId] in chapter [chapterId]; the start of the
  /// chapter when [anchorId] is null. Null when the chapter or the anchor
  /// does not exist (a broken link).
  TextLocation? resolve(String chapterId, [String? anchorId]) {
    final chapter = _chapterIndex[chapterId];
    if (chapter == null) return null;
    if (anchorId == null) return TextLocation(chapterIndex: chapter);
    final block = _anchors[chapterId]![anchorId];
    if (block == null) return null;
    return TextLocation(chapterIndex: chapter, blockIndex: block);
  }

  /// [resolve] for a link target.
  TextLocation? locate(InternalLinkTarget target) =>
      resolve(target.chapterId, target.anchorId);

  /// The note [target] points at, to show in place: its block and the blocks
  /// after it up to the next block that has an anchor of its own, at most
  /// [CompanionTextLimits.maxNoteBodyBlocks] blocks and
  /// [CompanionTextLimits.maxNoteBodyChars] characters. Null when the note
  /// does not exist, is empty or is too large to show in place: the reader
  /// then follows the note as a jump.
  NoteBody? noteBody(InternalLinkTarget target) {
    final where = locate(target);
    if (where == null || target.anchorId == null) return null;
    final blocks = _chapters[where.chapterIndex].blocks;
    final out = <TextBlock>[];
    var chars = 0;
    for (var i = where.blockIndex; i < blocks.length; i++) {
      final b = blocks[i];
      if (i > where.blockIndex && b.anchorIds.isNotEmpty) break;
      chars += b.plainText.length;
      if (out.length >= CompanionTextLimits.maxNoteBodyBlocks ||
          chars > CompanionTextLimits.maxNoteBodyChars) {
        return null;
      }
      out.add(_plainBlock(b));
    }
    if (out.isEmpty || chars == 0) return null;
    return NoteBody(out, location: where);
  }
}

/// [b] with every link and note reference replaced by its text.
TextBlock _plainBlock(TextBlock b) => _Flatten.block(b);

abstract final class _Flatten {
  static TextBlock block(TextBlock b) => switch (b) {
    ParagraphBlock() => ParagraphBlock(
      spans(b.spans),
      anchorIds: b.anchorIds,
      layout: b.layout,
    ),
    HeadingBlock() => HeadingBlock(
      b.level,
      spans(b.spans),
      anchorIds: b.anchorIds,
      layout: b.layout,
    ),
    BlockQuoteBlock() => BlockQuoteBlock(
      [for (final c in b.blocks) block(c)],
      anchorIds: b.anchorIds,
      layout: b.layout,
    ),
    ListBlock() => ListBlock(
      ordered: b.ordered,
      start: b.start,
      items: [
        for (final i in b.items)
          TextListItem([for (final c in i.blocks) block(c)]),
      ],
      anchorIds: b.anchorIds,
      layout: b.layout,
    ),
    TableBlock() => TableBlock(
      [
        for (final r in b.rows)
          [for (final c in r) TextTableCell(spans(c.spans), header: c.header)],
      ],
      anchorIds: b.anchorIds,
      layout: b.layout,
    ),
    _ => b,
  };

  static List<TextSpanNode> spans(List<TextSpanNode> list) {
    final out = <TextSpanNode>[];
    for (final s in list) {
      switch (s) {
        case StyledSpan():
          out.add(StyledSpan(s.style, spans(s.children)));
        case LinkSpan():
          out.addAll(spans(s.children));
        case NoteReferenceSpan():
          out.addAll(spans(s.children));
        default:
          out.add(s);
      }
    }
    return out;
  }
}

/// How the reader should treat an external address.
enum ExternalLinkKind {
  /// An `http` or `https` address with a host: offered after a
  /// confirmation that shows the full address.
  web,

  /// Anything else (`file:`, `mailto:`, `tel:`, custom schemes, a missing
  /// host, user info, control or direction characters, too long): never
  /// opened (spec "External link": such links are ignored).
  blocked,
}

/// What the confirmation for an external address needs.
final class ExternalLinkInfo {
  const ExternalLinkInfo({
    required this.kind,
    required this.address,
    this.scheme,
    this.host,
    this.secure = false,
    this.internationalizedHost = false,
    this.mixedScriptHost = false,
  });

  final ExternalLinkKind kind;

  /// The full address exactly as stored, for the confirmation to show.
  final String address;

  /// Lower-case scheme, when there is one.
  final String? scheme;

  /// The host in lower case, for the confirmation to show on its own line.
  /// Shown as an ASCII (punycode) name when the address gave one; a host the
  /// address wrote in other characters is flagged by
  /// [internationalizedHost] so the sheet can warn.
  final String? host;

  /// True for `https`.
  final bool secure;

  /// The host has non-ASCII characters or a punycode (`xn--`) label.
  final bool internationalizedHost;

  /// The host mixes Latin, Cyrillic and Greek letters, a common look-alike
  /// trick; the sheet should warn.
  final bool mixedScriptHost;

  /// Whether the reader may offer to open the address.
  bool get canOpen => kind == ExternalLinkKind.web;
}

final RegExp _unsafeAddress = RegExp(
  r'[\x00-\x20\x7F\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);
final RegExp _schemeOf = RegExp(r'^([A-Za-z][A-Za-z0-9+.\-]*):');

/// Classifies [address] for the reader's confirmation. Never throws.
ExternalLinkInfo classifyExternalLink(String address) {
  final scheme = _schemeOf.firstMatch(address)?.group(1)?.toLowerCase();
  ExternalLinkInfo blocked() => ExternalLinkInfo(
    kind: ExternalLinkKind.blocked,
    address: address,
    scheme: scheme,
  );
  if (scheme != 'http' && scheme != 'https') return blocked();
  if (address.length > CompanionTextLimits.maxExternalUrlChars ||
      _unsafeAddress.hasMatch(address)) {
    return blocked();
  }
  final uri = Uri.tryParse(address);
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    return blocked();
  }
  // Dart keeps a non-ASCII host percent-encoded; show the characters.
  var host = uri.host.toLowerCase();
  if (host.contains('%')) {
    try {
      host = Uri.decodeComponent(host);
    } on FormatException {
      return blocked();
    }
  }
  final nonAscii = host.runes.any((r) => r > 0x7F);
  final punycode = host.split('.').any((l) => l.startsWith('xn--'));
  return ExternalLinkInfo(
    kind: ExternalLinkKind.web,
    address: address,
    scheme: scheme,
    host: host,
    secure: scheme == 'https',
    internationalizedHost: nonAscii || punycode,
    mixedScriptHost: _mixedScript(host),
  );
}

bool _mixedScript(String host) {
  var latin = false;
  var cyrillic = false;
  var greek = false;
  for (final r in host.runes) {
    if ((r >= 0x61 && r <= 0x7A) || (r >= 0xC0 && r <= 0x24F)) {
      latin = true;
    } else if (r >= 0x400 && r <= 0x52F) {
      cyrillic = true;
    } else if (r >= 0x370 && r <= 0x3FF) {
      greek = true;
    }
  }
  return (latin ? 1 : 0) + (cyrillic ? 1 : 0) + (greek ? 1 : 0) > 1;
}
