/// The internal text model every companion text format is converted to
/// (add-companion-texts design D4, D7): blocks holding inline spans, images,
/// anchors and a chapter list. Pure Dart and immutable; the reader renders
/// it and the converters of tasks 2.3 to 2.9 produce it.
///
/// Positions refer to it as (chapter index, top-level block index, character
/// offset into the block's [TextBlock.plainText]), the columns of
/// `text_reading_positions`, so nothing here needs a schema change.
library;

import '../ingest/limits.dart';

/// Where a link or note reference points.
sealed class TextLinkTarget {
  const TextLinkTarget();
}

/// A place inside the book: [chapterId] (a [TextChapter.id]) and, when the
/// link names one, an anchor id of that chapter. A target whose chapter or
/// anchor does not exist is a broken link; the reader tolerates it.
final class InternalLinkTarget extends TextLinkTarget {
  const InternalLinkTarget(this.chapterId, [this.anchorId]);

  final String chapterId;

  /// Null means the start of the chapter.
  final String? anchorId;

  @override
  bool operator ==(Object other) =>
      other is InternalLinkTarget &&
      other.chapterId == chapterId &&
      other.anchorId == anchorId;

  @override
  int get hashCode => Object.hash(chapterId, anchorId);

  @override
  String toString() => 'InternalLinkTarget($chapterId#$anchorId)';
}

/// An address outside the book. The model keeps the text only; the reader
/// asks before opening it and never loads it.
final class ExternalLinkTarget extends TextLinkTarget {
  const ExternalLinkTarget(this.url);

  final String url;

  @override
  bool operator ==(Object other) =>
      other is ExternalLinkTarget && other.url == url;

  @override
  int get hashCode => url.hashCode;

  @override
  String toString() => 'ExternalLinkTarget($url)';
}

/// A run of inline content inside a block.
sealed class TextSpanNode {
  const TextSpanNode();

  /// The text this span contributes to [TextBlock.plainText].
  String get plainText;
}

/// Plain text.
final class TextRun extends TextSpanNode {
  const TextRun(this.text);

  final String text;

  @override
  String get plainText => text;

  @override
  bool operator ==(Object other) => other is TextRun && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => 'TextRun($text)';
}

/// A forced line break; contributes `\n` to the plain text.
final class LineBreakSpan extends TextSpanNode {
  const LineBreakSpan();

  @override
  String get plainText => '\n';

  @override
  bool operator ==(Object other) => other is LineBreakSpan;

  @override
  int get hashCode => 0x1b;

  @override
  String toString() => 'LineBreakSpan()';
}

/// How a [StyledSpan] changes its children.
enum TextSpanStyle {
  emphasis('em'),
  strong('strong'),
  superscript('sup'),
  subscript('sub');

  const TextSpanStyle(this.code);

  /// The value of the `t` key in the cache.
  final String code;
}

/// Children shown emphasised, strong, raised or lowered.
final class StyledSpan extends TextSpanNode {
  const StyledSpan(this.style, this.children);

  final TextSpanStyle style;
  final List<TextSpanNode> children;

  @override
  String get plainText => _plain(children);

  @override
  bool operator ==(Object other) =>
      other is StyledSpan &&
      other.style == style &&
      _listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(style, Object.hashAll(children));

  @override
  String toString() => 'StyledSpan(${style.name}, $children)';
}

/// Children that open [target] when tapped.
final class LinkSpan extends TextSpanNode {
  const LinkSpan(this.target, this.children);

  final TextLinkTarget target;
  final List<TextSpanNode> children;

  @override
  String get plainText => _plain(children);

  @override
  bool operator ==(Object other) =>
      other is LinkSpan &&
      other.target == target &&
      _listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(target, Object.hashAll(children));

  @override
  String toString() => 'LinkSpan($target, $children)';
}

/// A footnote or endnote reference: [children] is the marker shown in the
/// text (for example "1") and [target] the note, resolved to an anchor.
final class NoteReferenceSpan extends TextSpanNode {
  const NoteReferenceSpan(this.target, this.children);

  final InternalLinkTarget target;
  final List<TextSpanNode> children;

  @override
  String get plainText => _plain(children);

  @override
  bool operator ==(Object other) =>
      other is NoteReferenceSpan &&
      other.target == target &&
      _listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(target, Object.hashAll(children));

  @override
  String toString() => 'NoteReferenceSpan($target, $children)';
}

/// How a block's lines sit in the column (add-companion-texts task 2.25).
/// `left` and `right` of a book's CSS map to [start] and [end] (the model
/// does not know a direction).
enum BlockAlignment {
  start('s'),
  end('e'),
  center('c'),
  justify('j');

  const BlockAlignment(this.code);

  /// The value of the `al` key in the cache.
  final String code;
}

/// Layout a book asked for, in steps, never lengths: [indentSteps] of
/// first-line indent (16 px each, up to [maxIndentSteps]), [marginStartSteps]
/// and [marginEndSteps] of inset from the column edges (same step), and
/// [spacingBeforeSteps] and [spacingAfterSteps] of vertical space (8 px each,
/// up to [maxSpacingSteps]). The default is "reader default" everywhere
/// ([alignment] null, every step 0). Out-of-range values are clamped at
/// construction, so the model never holds one. The reader honours the steps
/// as multiples of its own unit and clamps again to the screen.
final class BlockLayout {
  BlockLayout({
    this.alignment,
    int indentSteps = 0,
    int marginStartSteps = 0,
    int marginEndSteps = 0,
    int spacingBeforeSteps = 0,
    int spacingAfterSteps = 0,
  }) : indentSteps = _clamp(indentSteps, maxIndentSteps),
       marginStartSteps = _clamp(marginStartSteps, maxIndentSteps),
       marginEndSteps = _clamp(marginEndSteps, maxIndentSteps),
       spacingBeforeSteps = _clamp(spacingBeforeSteps, maxSpacingSteps),
       spacingAfterSteps = _clamp(spacingAfterSteps, maxSpacingSteps);

  const BlockLayout._none()
    : alignment = null,
      indentSteps = 0,
      marginStartSteps = 0,
      marginEndSteps = 0,
      spacingBeforeSteps = 0,
      spacingAfterSteps = 0;

  /// Reader defaults.
  static const BlockLayout none = BlockLayout._none();

  static const int maxIndentSteps = CompanionTextLimits.maxCssIndentSteps;
  static const int maxSpacingSteps = CompanionTextLimits.maxCssSpacingSteps;

  static int _clamp(int v, int max) => v < 0 ? 0 : (v > max ? max : v);

  /// Null means the reader's default alignment.
  final BlockAlignment? alignment;
  final int indentSteps;
  final int marginStartSteps;
  final int marginEndSteps;
  final int spacingBeforeSteps;
  final int spacingAfterSteps;

  bool get isDefault => this == none;

  @override
  bool operator ==(Object other) =>
      other is BlockLayout &&
      other.alignment == alignment &&
      other.indentSteps == indentSteps &&
      other.marginStartSteps == marginStartSteps &&
      other.marginEndSteps == marginEndSteps &&
      other.spacingBeforeSteps == spacingBeforeSteps &&
      other.spacingAfterSteps == spacingAfterSteps;

  @override
  int get hashCode => Object.hash(
    alignment,
    indentSteps,
    marginStartSteps,
    marginEndSteps,
    spacingBeforeSteps,
    spacingAfterSteps,
  );

  @override
  String toString() =>
      'BlockLayout(${alignment?.name ?? 'default'}, indent $indentSteps, '
      'margins $marginStartSteps/$marginEndSteps, '
      'space $spacingBeforeSteps/$spacingAfterSteps)';
}

/// One block of a chapter. [anchorIds] are the anchors that resolve to this
/// block: stable ids, unique within the chapter, that links, note references
/// and the contents list point at.
sealed class TextBlock {
  const TextBlock({this.anchorIds = const [], this.layout = BlockLayout.none});

  final List<String> anchorIds;

  /// Alignment, indent and spacing the book asked for; defaults mean the
  /// reader's own.
  final BlockLayout layout;

  /// The characters a position's offset counts, in reading order. Child
  /// blocks, list items and table rows are joined with `\n`.
  String get plainText;

  @override
  String toString() => '$runtimeType(${plainText.length} chars, $layout)';
}

/// A paragraph of inline content.
final class ParagraphBlock extends TextBlock {
  const ParagraphBlock(this.spans, {super.anchorIds, super.layout});

  final List<TextSpanNode> spans;

  @override
  String get plainText => _plain(spans);

  @override
  bool operator ==(Object other) =>
      other is ParagraphBlock &&
      _listEquals(other.spans, spans) &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(spans), Object.hashAll(anchorIds), layout);
}

/// A heading of [level] 1 to 6.
final class HeadingBlock extends TextBlock {
  const HeadingBlock(this.level, this.spans, {super.anchorIds, super.layout});

  final int level;
  final List<TextSpanNode> spans;

  @override
  String get plainText => _plain(spans);

  @override
  bool operator ==(Object other) =>
      other is HeadingBlock &&
      other.level == level &&
      _listEquals(other.spans, spans) &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode => Object.hash(
    level,
    Object.hashAll(spans),
    Object.hashAll(anchorIds),
    layout,
  );
}

/// A block quote holding blocks.
final class BlockQuoteBlock extends TextBlock {
  const BlockQuoteBlock(this.blocks, {super.anchorIds, super.layout});

  final List<TextBlock> blocks;

  @override
  String get plainText => blocks.map((b) => b.plainText).join('\n');

  @override
  bool operator ==(Object other) =>
      other is BlockQuoteBlock &&
      _listEquals(other.blocks, blocks) &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(blocks), Object.hashAll(anchorIds), layout);
}

/// One item of a [ListBlock]; items hold blocks so lists can nest.
final class TextListItem {
  const TextListItem(this.blocks);

  final List<TextBlock> blocks;

  String get plainText => blocks.map((b) => b.plainText).join('\n');

  @override
  bool operator ==(Object other) =>
      other is TextListItem && _listEquals(other.blocks, blocks);

  @override
  int get hashCode => Object.hashAll(blocks);
}

/// An ordered (numbered from [start]) or unordered list.
final class ListBlock extends TextBlock {
  const ListBlock({
    required this.ordered,
    required this.items,
    this.start = 1,
    super.anchorIds,
    super.layout,
  });

  final bool ordered;
  final int start;
  final List<TextListItem> items;

  @override
  String get plainText => items.map((i) => i.plainText).join('\n');

  @override
  bool operator ==(Object other) =>
      other is ListBlock &&
      other.ordered == ordered &&
      other.start == start &&
      _listEquals(other.items, items) &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode => Object.hash(
    ordered,
    start,
    Object.hashAll(items),
    Object.hashAll(anchorIds),
    layout,
  );
}

/// Preformatted text: whitespace and line breaks kept, no inline styling.
final class PreformattedBlock extends TextBlock {
  const PreformattedBlock(this.text, {super.anchorIds, super.layout});

  final String text;

  @override
  String get plainText => text;

  @override
  bool operator ==(Object other) =>
      other is PreformattedBlock &&
      other.text == text &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode => Object.hash(text, Object.hashAll(anchorIds), layout);
}

/// A horizontal rule (a scene break).
final class HorizontalRuleBlock extends TextBlock {
  const HorizontalRuleBlock({super.anchorIds, super.layout});

  @override
  String get plainText => '';

  @override
  bool operator ==(Object other) =>
      other is HorizontalRuleBlock &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode => Object.hash(Object.hashAll(anchorIds), layout);
}

/// An image stored in the text's own folder. [path] is relative to the
/// chapters directory and has the form `img/<name>` (see
/// [TextImageBlock.isSafePath]); the reader never loads anything else.
final class TextImageBlock extends TextBlock {
  const TextImageBlock({
    required this.path,
    this.altText = '',
    this.width,
    this.height,
    super.anchorIds,
    super.layout,
  });

  final String path;

  /// Alternative text, shown and read when the image cannot be.
  final String altText;

  /// Intrinsic size in pixels when known.
  final int? width;
  final int? height;

  static final RegExp _safe = RegExp(r'^img/[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$');

  /// True when [path] is `img/` plus one plain file name: no separators, no
  /// `..`, no leading dot.
  static bool isSafePath(String path) =>
      _safe.hasMatch(path) && !path.contains('..');

  @override
  String get plainText => altText;

  @override
  bool operator ==(Object other) =>
      other is TextImageBlock &&
      other.path == path &&
      other.altText == altText &&
      other.width == width &&
      other.height == height &&
      _listEquals(other.anchorIds, anchorIds) &&
      other.layout == layout;

  @override
  int get hashCode => Object.hash(
    path,
    altText,
    width,
    height,
    Object.hashAll(anchorIds),
    layout,
  );
}

/// One cell of a table, kept simple: inline content only.
final class TextTableCell {
  const TextTableCell(this.spans, {this.header = false});

  final List<TextSpanNode> spans;
  final bool header;

  @override
  bool operator ==(Object other) =>
      other is TextTableCell &&
      other.header == header &&
      _listEquals(other.spans, spans);

  @override
  int get hashCode => Object.hash(header, Object.hashAll(spans));
}

/// A table as rows of cells; spans across rows or columns are dropped.
final class TableBlock extends TextBlock {
  const TableBlock(this.rows, {super.anchorIds, super.layout});

  final List<List<TextTableCell>> rows;

  @override
  String get plainText =>
      rows.map((r) => r.map((c) => _plain(c.spans)).join('\t')).join('\n');

  @override
  bool operator ==(Object other) {
    if (other is! TableBlock ||
        other.rows.length != rows.length ||
        !_listEquals(other.anchorIds, anchorIds) ||
        other.layout != layout) {
      return false;
    }
    for (var i = 0; i < rows.length; i++) {
      if (!_listEquals(other.rows[i], rows[i])) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(anchorIds),
    Object.hashAll(rows.map(Object.hashAll)),
    layout,
  );
}

/// One entry of the chapter list: stable [id] (unique in the text, made of
/// `A-Za-z0-9_-`), display [title] and how many top-level blocks the chapter
/// has (so a position can be clamped without loading it).
final class TextChapterRef {
  const TextChapterRef({
    required this.id,
    required this.title,
    required this.blockCount,
  });

  final String id;
  final String title;
  final int blockCount;

  @override
  bool operator ==(Object other) =>
      other is TextChapterRef &&
      other.id == id &&
      other.title == title &&
      other.blockCount == blockCount;

  @override
  int get hashCode => Object.hash(id, title, blockCount);

  @override
  String toString() => 'TextChapterRef($id, $title, $blockCount)';
}

/// What the cache's manifest holds: the converter version that built the
/// cache and the chapter list. The chapter at index `n` lives in `<n>.json`.
final class TextManifest {
  const TextManifest({
    required this.converterVersion,
    required this.chapters,
    this.title,
    this.language,
  });

  /// The converter version that built the cache (column
  /// `converted_version`).
  final int converterVersion;

  /// The book's title, if it has one.
  final String? title;

  /// BCP 47 language, if known.
  final String? language;

  /// The chapter list, in reading order.
  final List<TextChapterRef> chapters;

  /// Index of the chapter with [id], or null.
  int? indexOfChapter(String id) {
    for (var i = 0; i < chapters.length; i++) {
      if (chapters[i].id == id) return i;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is TextManifest &&
      other.converterVersion == converterVersion &&
      other.title == title &&
      other.language == language &&
      _listEquals(other.chapters, chapters);

  @override
  int get hashCode =>
      Object.hash(converterVersion, title, language, Object.hashAll(chapters));
}

/// One chapter: ordered top-level blocks.
final class TextChapter {
  const TextChapter({
    required this.id,
    required this.title,
    required this.blocks,
  });

  final String id;
  final String title;
  final List<TextBlock> blocks;

  /// Index of the top-level block that [anchorId] resolves to, or null for a
  /// missing anchor (a broken link). Anchors inside a nested block resolve
  /// to the top-level block that holds it only if that block lists the id.
  int? blockOfAnchor(String anchorId) {
    for (var i = 0; i < blocks.length; i++) {
      if (blocks[i].anchorIds.contains(anchorId)) return i;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is TextChapter &&
      other.id == id &&
      other.title == title &&
      _listEquals(other.blocks, blocks);

  @override
  int get hashCode => Object.hash(id, title, Object.hashAll(blocks));
}

/// A whole converted text in memory: what a converter produces and the cache
/// writes. The reader loads one chapter at a time instead.
final class TextDocument {
  const TextDocument({
    required this.converterVersion,
    required this.chapters,
    this.title,
    this.language,
  });

  final int converterVersion;
  final String? title;
  final String? language;
  final List<TextChapter> chapters;

  /// The manifest the cache stores for this document.
  TextManifest get manifest => TextManifest(
    converterVersion: converterVersion,
    title: title,
    language: language,
    chapters: [
      for (final c in chapters)
        TextChapterRef(id: c.id, title: c.title, blockCount: c.blocks.length),
    ],
  );

  @override
  bool operator ==(Object other) =>
      other is TextDocument &&
      other.converterVersion == converterVersion &&
      other.title == title &&
      other.language == language &&
      _listEquals(other.chapters, chapters);

  @override
  int get hashCode =>
      Object.hash(converterVersion, title, language, Object.hashAll(chapters));
}

String _plain(List<TextSpanNode> spans) {
  final b = StringBuffer();
  for (final s in spans) {
    b.write(s.plainText);
  }
  return b.toString();
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
