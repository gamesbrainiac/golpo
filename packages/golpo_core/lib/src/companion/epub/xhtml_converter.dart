/// The XHTML to text model converter (add-companion-texts task 2.4; design
/// D4 "EPUB parsing and rendering", D7; spec "EPUB rendering" and "Ebook
/// content is never executed or fetched").
///
/// It is an allowlist: it reads the document tree of `xml_reader.dart` and
/// builds only the blocks and spans of `text_model.dart`. The only
/// attributes it ever reads are `id`, `href`, `src`, `alt`, `start`,
/// `alttext`, `class`, `role` and `epub:type`, and, only when the context
/// carries a [CssBook] (task 2.23), `style`, `type`, `media` and `rel` for
/// the CSS subset of `css_subset.dart`, whose output is typed flags only.
/// The only URLs it keeps are `http` and `https` link addresses, as [ExternalLinkTarget]. Scripts,
/// styles, frames, objects, embeds, forms and inputs, audio and video,
/// canvases, image maps, SVG (except an `image` of the book's own) and
/// MathML (except its `alttext`), event attributes,
/// `javascript:`, `data:`, `file:` and every other non-web URL, remote
/// images, `base` and `meta` produce nothing, so the model cannot express
/// them. The text of an element it does not know is kept as plain text.
///
/// Pure and deterministic: the same document and context give the same
/// blocks. It reads no file (images are referenced, never opened; task 2.5
/// extracts them) and throws only [XmlException], for a document it refuses.
library;

import 'dart:convert';

import '../ingest/limits.dart';
import '../model/text_cache_codec.dart' show encodeTextChapter;
import '../model/text_model.dart';
import 'css_subset.dart';
import 'epub_package_reader.dart' show resolveEpubHref;
import 'xml_reader.dart';

/// What a content document is converted against.
final class XhtmlDocumentContext {
  const XhtmlDocumentContext({
    required this.path,
    required this.chapterId,
    this.chapterIdOfPath = const {},
    this.imageOfPath = const {},
    this.styles,
  });

  /// The archive path of the document; its hrefs resolve against it.
  final String path;

  /// The [TextChapter.id] the document becomes.
  final String chapterId;

  /// Chapter id of each archive path that is a chapter (the linear spine
  /// documents). A link to any other document is kept as plain text.
  final Map<String, String> chapterIdOfPath;

  /// Model image path (`img/<name>`) of each archive path that is an image
  /// manifest item the reader may show. Any other image is dropped.
  final Map<String, String> imageOfPath;

  /// The book's style sheets (task 2.23). Null means no CSS at all: `style`
  /// attributes and sheets are ignored, as before.
  final CssBook? styles;
}

/// One converted content document.
final class XhtmlConversion {
  const XhtmlConversion({
    required this.blocks,
    required this.imagePaths,
    required this.truncated,
    required this.repairs,
    required this.warnings,
  });

  /// The chapter's top-level blocks.
  final List<TextBlock> blocks;

  /// The archive paths of the images the blocks reference, in first-use
  /// order.
  final List<String> imagePaths;

  /// True when a limit cut the chapter short (see
  /// [CompanionTextLimits.maxXhtmlChapterChars]).
  final bool truncated;

  /// Errors the tolerant parse repaired; 0 for a well-formed document.
  final int repairs;

  /// Non-fatal findings, English, for logs.
  final List<String> warnings;
}

/// The anchor id of the raw `id` (or link fragment) [raw]: an injective,
/// ASCII form matching the model's anchor rule `[A-Za-z0-9_.:-]{1,128}`.
/// Letters, digits, `_`, `.` and `-` are kept; any other character becomes
/// `:` + its hexadecimal code point + `.`, so two different ids never share
/// a form. A form longer than 128 characters is cut to 100 and ends with
/// `:z` and 16 hexadecimal digits of two FNV-1a hashes of [raw]. Null for
/// "".
String? epubAnchorId(String raw) {
  if (raw.isEmpty) return null;
  final b = StringBuffer();
  for (final r in raw.runes) {
    final keep =
        (r >= 0x30 && r <= 0x39) ||
        (r >= 0x41 && r <= 0x5A) ||
        (r >= 0x61 && r <= 0x7A) ||
        r == 0x5F ||
        r == 0x2E ||
        r == 0x2D;
    if (keep) {
      b.writeCharCode(r);
    } else {
      b
        ..write(':')
        ..write(r.toRadixString(16))
        ..write('.');
    }
  }
  final s = b.toString();
  if (s.length <= 128) return s;
  final bytes = utf8.encode(raw);
  final hash = '${_fnv1a(bytes, 0x811C9DC5)}${_fnv1a(bytes, 0x050C5D1F)}';
  return '${s.substring(0, 100)}:z$hash';
}

/// FNV-1a over [bytes] from [seed], as 8 hexadecimal digits. (No crypto
/// package: the companion folder holds no key or digest code, a rule the
/// DRM tests check.)
String _fnv1a(List<int> bytes, int seed) {
  var h = seed;
  for (final b in bytes) {
    h = ((h ^ b) * 0x01000193) & 0xFFFFFFFF;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

/// Converts the content document [source]. Strictly well-formed XML is
/// parsed strictly; anything else gets the bounded tolerant parse
/// ([parseXmlRecovering]) and a warning. Throws [XmlException] when the
/// document is refused: [XmlProblem.dtd] for a DOCTYPE with an internal
/// subset, [XmlProblem.tooLarge] or [XmlProblem.tooDeep] over the limits,
/// [XmlProblem.malformed] when not even the tolerant parse can read it.
XhtmlConversion convertXhtml(String source, XhtmlDocumentContext context) {
  XmlElement root;
  var repairs = 0;
  final warnings = <String>[];
  try {
    root = parseXml(source, limits: XmlLimits.xhtml);
  } on XmlException catch (e) {
    if (e.problem != XmlProblem.malformed) rethrow;
    final recovered = parseXmlRecovering(source);
    root = recovered.root;
    repairs = recovered.repairs;
    warnings.add(
      '${context.path}: not well-formed XML (${e.message}); '
      'read tolerantly with $repairs repairs',
    );
  }
  return _convertTree(root, context, warnings, repairs);
}

/// Converts a document tree that is already built: the MOBI 6 reader (task
/// 2.8) builds one from its tolerant markup tokenizer, so the same
/// allowlist decides what the model can carry. Never throws for content.
XhtmlConversion convertXhtmlTree(
  XmlElement root,
  XhtmlDocumentContext context, {
  int repairs = 0,
}) => _convertTree(root, context, <String>[], repairs);

/// Runs the converter; when the style matching budget runs out, converts
/// the chapter again with no styles and says so.
XhtmlConversion _convertTree(
  XmlElement root,
  XhtmlDocumentContext context,
  List<String> warnings,
  int repairs,
) {
  final first = _Converter(context, [...warnings], useStyles: true);
  final result = first.run(root, repairs);
  if (!first.stylesExhausted) return result;
  warnings.add(
    '${context.path}: too costly to style; converted with no styles',
  );
  return _Converter(context, warnings, useStyles: false).run(root, repairs);
}

/// [block] with [anchors] as its anchor ids (everything else unchanged).
TextBlock textBlockWithAnchors(TextBlock block, List<String> anchors) =>
    _withAnchors(block, anchors);

/// Elements whose whole subtree produces nothing.
const _dropped = {
  'applet',
  'area',
  'audio',
  'base',
  'button',
  'canvas',
  'case',
  'datalist',
  'dialog',
  'embed',
  'fieldset',
  'form',
  'frame',
  'frameset',
  'head',
  'iframe',
  'input',
  'link',
  'map',
  'meta',
  'meter',
  'noframes',
  'noscript',
  'object',
  'optgroup',
  'option',
  'output',
  'param',
  'portal',
  'progress',
  'rp',
  'script',
  'select',
  'source',
  'style',
  'template',
  'textarea',
  'title',
  'track',
  'video',
};

/// Elements that only group blocks: unwrapped.
/// Block-level elements whose own margins and spacing a block takes
/// (containers are in [_containers]).
const _blockNames = {
  'blockquote',
  'dd',
  'dt',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'hr',
  'li',
  'ol',
  'p',
  'pre',
  'table',
  'td',
  'th',
  'ul',
};

const _containers = {
  'address',
  'article',
  'aside',
  'body',
  'caption',
  'center',
  'dd',
  'details',
  'div',
  'dt',
  'figcaption',
  'figure',
  'footer',
  'header',
  'hgroup',
  'html',
  'li',
  'main',
  'nav',
  'search',
  'section',
  'summary',
  'tbody',
  'td',
  'tfoot',
  'th',
  'thead',
  'tr',
};

const _styles = {
  'b': TextSpanStyle.strong,
  'cite': TextSpanStyle.emphasis,
  'dfn': TextSpanStyle.emphasis,
  'em': TextSpanStyle.emphasis,
  'i': TextSpanStyle.emphasis,
  'strong': TextSpanStyle.strong,
  'sub': TextSpanStyle.subscript,
  'sup': TextSpanStyle.superscript,
  'var': TextSpanStyle.emphasis,
};

const _imageTypes = {'image/gif', 'image/jpeg', 'image/png', 'image/webp'};

/// Media types of manifest images the converter references (task 2.5
/// decodes them). Other images, SVG included, are dropped.
bool isConvertibleEpubImageType(String mediaType) =>
    _imageTypes.contains(mediaType.toLowerCase());

final RegExp _controls = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
final RegExp _preControls = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]');
final RegExp _collapsible = RegExp(r'[ \t\n\r\f]+');
final RegExp _scheme = RegExp(r'^([A-Za-z][A-Za-z0-9+.\-]*):');
final RegExp _unsafeUrlChars = RegExp(
  r'[\x00-\x20\x7F\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);
final RegExp _space = RegExp(r'\s+');
final RegExp _noteClass = RegExp(
  r'^(fnanchor|noteref|footnote-?ref|fn-?ref)$',
  caseSensitive: false,
);

/// What [_Converter._cssEnter] changed, to undo.
final class _CssFrame {
  _CssFrame(
    this.hidden,
    this.stack,
    this.style,
    this.pushed, [
    this.blockStyle,
    this.insetStart = 0,
    this.insetEnd = 0,
  ]);
  final bool hidden;
  final List<_Wrap> stack;
  final CssStyle style;
  final bool pushed;
  final CssStyle? blockStyle;
  final int insetStart;
  final int insetEnd;
}

/// Elements that are content by themselves, not containers of text: left
/// out when `visibility: hidden`.
const _leaves = {
  'br',
  'hr',
  'img',
  'listing',
  'math',
  'plaintext',
  'pre',
  'svg',
  'xmp',
};

sealed class _Wrap {
  const _Wrap();
}

final class _StyleWrap extends _Wrap {
  _StyleWrap(this.style);
  final TextSpanStyle style;
}

final class _LinkWrap extends _Wrap {
  _LinkWrap(this.target);
  final TextLinkTarget target;
}

final class _NoteWrap extends _Wrap {
  _NoteWrap(this.target);
  final InternalLinkTarget target;
}

/// A piece of inline content: text, or a line break when [text] is null,
/// inside the wrappers [stack] (outermost first).
final class _Item {
  _Item(this.text, this.stack);
  String? text;
  final List<_Wrap> stack;
}

/// Where blocks go: the chapter ([depth] 0) or a quote, list item or table
/// cell. [inline] collects the content of the paragraph (or heading of
/// [headingLevel]) being built.
final class _Sink {
  _Sink(this.depth);
  final int depth;
  final List<TextBlock> blocks = [];
  final List<_Item> inline = [];
  int? headingLevel;

  /// The layout of the paragraph being built, taken when its first content
  /// arrived (the enclosing block's style then).
  BlockLayout? layout;
}

/// A limit was reached: the chapter ends here.
final class _Truncate implements Exception {
  const _Truncate(this.why);
  final String why;
}

final class _Converter {
  _Converter(this._ctx, this._warnings, {required this.useStyles});

  final XhtmlDocumentContext _ctx;
  final List<String> _warnings;
  final bool useStyles;

  /// The rules of this document; null when it has none or styles are off.
  CssStyleIndex? _cssIndex;

  /// Style handling is on: a [CssBook] was given and styles are used.
  bool _cssOn = false;
  CssStyle _cssStyle = CssStyle.initial;

  /// The style of the nearest enclosing block-level element, whose margins,
  /// spacing, alignment and indent a block built now takes (task 2.25).
  CssStyle _blockStyle = CssStyle.initial;
  int _insetStart = 0;
  int _insetEnd = 0;
  final List<CssElement> _cssChain = [];

  /// True when the style matching budget ran out (the caller converts again
  /// without styles).
  bool get stylesExhausted => _cssIndex?.exhausted ?? false;

  /// Archive path to model path of each image referenced.
  final Map<String, String> _images = {};
  final Set<String> _anchors = {};
  final List<String> _pendingIds = [];
  List<_Wrap> _stack = const [];
  int _nodes = 0;
  int _chars = 0;

  static const _maxNesting = CompanionTextLimits.maxBlockNesting - 1;

  void _warn(String message) {
    if (_warnings.length < CompanionTextLimits.maxEpubWarnings) {
      _warnings.add('${_ctx.path}: $message');
    }
  }

  XhtmlConversion run(XmlElement root, int repairs) {
    final top = _Sink(0);
    var truncated = false;
    try {
      final body = root.name == 'html' ? root.child('body') ?? root : root;
      var visible = true;
      final styles = _ctx.styles;
      if (useStyles && styles != null) {
        _cssOn = true;
        _cssIndex =
            styles.indexFor(_cssSources(root)) ?? CssStyleIndex.parse('');
        _cssIndex!.beginChapter();
        for (final el
            in root.name == 'html' && !identical(body, root)
                ? [root, body]
                : [root]) {
          if (_cssEnter(el, el.name.toLowerCase()).hidden) {
            visible = false;
            break;
          }
        }
      }
      if (visible) {
        _children(body, top);
        _flush(top);
      }
    } on _Truncate catch (e) {
      truncated = true;
      _warn('chapter cut short: ${e.why}');
    }
    final blocks = top.blocks;
    if (_pendingIds.isNotEmpty && blocks.isNotEmpty) {
      final room =
          CompanionTextLimits.maxAnchorsPerBlock - blocks.last.anchorIds.length;
      if (room > 0) {
        blocks.last = _withAnchors(blocks.last, [
          ...blocks.last.anchorIds,
          ..._pendingIds.take(room),
        ]);
      }
    }
    if (_fitToCacheFile(blocks)) {
      truncated = true;
      _warn('chapter cut short: over the cache file limit');
    }
    final used = {for (final b in blocks) ..._imagesOf(b)};
    return XhtmlConversion(
      blocks: List.unmodifiable(blocks),
      imagePaths: List.unmodifiable([
        for (final e in _images.entries)
          if (used.contains(e.value)) e.key,
      ]),
      truncated: truncated,
      repairs: repairs,
      warnings: List.unmodifiable(_warnings),
    );
  }

  Iterable<String> _imagesOf(TextBlock b) sync* {
    switch (b) {
      case TextImageBlock():
        yield b.path;
      case BlockQuoteBlock():
        for (final c in b.blocks) {
          yield* _imagesOf(c);
        }
      case ListBlock():
        for (final i in b.items) {
          for (final c in i.blocks) {
            yield* _imagesOf(c);
          }
        }
      default:
        break;
    }
  }

  /// Drops trailing blocks until the chapter's cache file fits; true when
  /// any was dropped.
  bool _fitToCacheFile(List<TextBlock> blocks) {
    const max = CompanionTextLimits.maxChapterFileBytes - 4096;
    var cut = false;
    while (blocks.isNotEmpty &&
        encodeTextChapter(
              TextChapter(id: _ctx.chapterId, title: '', blocks: blocks),
            ).length >
            max) {
      blocks.removeRange(blocks.length ~/ 2, blocks.length);
      cut = true;
    }
    return cut;
  }

  void _count([int n = 1]) {
    _nodes += n;
    if (_nodes > CompanionTextLimits.maxXhtmlNodesPerChapter) {
      throw const _Truncate('too many nodes');
    }
  }

  // Tree walking.

  void _children(XmlElement e, _Sink sink) {
    for (final c in e.children) {
      switch (c) {
        case XmlText(:final text):
          _text(text, sink);
        case XmlElement():
          _element(c, sink);
      }
    }
  }

  void _text(String text, _Sink sink) {
    if (text.isEmpty || _cssStyle.invisible) return;
    _chars += text.length;
    if (_chars > CompanionTextLimits.maxXhtmlChapterChars) {
      throw const _Truncate('too much text');
    }
    final clean = text.replaceAll(_controls, '');
    if (clean.isNotEmpty) _addInline(sink, _Item(clean, _stack));
  }

  void _addInline(_Sink sink, _Item item) {
    if (sink.inline.isEmpty) sink.layout = _layoutNow();
    sink.inline.add(item);
  }

  void _id(XmlElement e) {
    final raw = e.attributes['id'];
    if (raw == null) return;
    final id = epubAnchorId(raw.trim());
    if (id == null || !_anchors.add(id)) return;
    _pendingIds.add(id);
  }

  void _element(XmlElement e, _Sink sink) {
    final name = e.name.toLowerCase();
    if (_dropped.contains(name)) return;
    if (!_cssOn) {
      _elementBody(e, name, sink);
      return;
    }
    final frame = _cssEnter(e, name);
    try {
      if (frame.hidden) return;
      if (_cssStyle.invisible && _leaves.contains(name)) return;
      _elementBody(e, name, sink);
    } finally {
      _cssLeave(frame);
    }
  }

  // CSS (task 2.23).

  /// The style sources of the document, in document order.
  List<CssSource> _cssSources(XmlElement root) {
    final out = <CssSource>[];
    final todo = <XmlElement>[root];
    var seen = 0;
    while (todo.isNotEmpty &&
        out.length < CompanionTextLimits.maxCssSourcesPerDocument &&
        ++seen <= CompanionTextLimits.maxXhtmlElements) {
      final e = todo.removeLast();
      final name = e.name.toLowerCase();
      if (name == 'script' || name == 'template' || name == 'noscript') {
        continue;
      }
      final type = (e.attributes['type'] ?? '').trim().toLowerCase();
      final typeOk = type.isEmpty || type == 'text/css';
      final media = e.attributes['media'] ?? '';
      if (name == 'style' && typeOk && cssMediaAccepted(media)) {
        final text = e.text;
        if (text.trim().isNotEmpty) out.add(CssSource.inline(text, _ctx.path));
        continue;
      }
      if (name == 'link') {
        final rel = (e.attributes['rel'] ?? '')
            .toLowerCase()
            .split(_space)
            .toSet();
        final href = e.attributes['href'];
        if (rel.contains('stylesheet') &&
            !rel.contains('alternate') &&
            typeOk &&
            cssMediaAccepted(media) &&
            href != null) {
          final path = resolveEpubHref(_ctx.path, href.trim()).path;
          if (path == null) {
            _warn('a remote or unusable style sheet was ignored');
          } else {
            out.add(CssSource.link(path));
          }
        }
        continue;
      }
      final kids = e.elements.toList();
      for (var i = kids.length - 1; i >= 0; i--) {
        todo.add(kids[i]);
      }
    }
    return out;
  }

  /// Computes the style of [e], makes it current and returns what to undo.
  /// A hidden element (`display: none`) is not entered.
  _CssFrame _cssEnter(XmlElement e, String name) {
    if (!_cssOn) return _CssFrame(false, _stack, _cssStyle, false);
    final index = _cssIndex!;
    final classes = (e.attributes['class'] ?? '').trim();
    final element = CssElement(
      name,
      e.attributes['id']?.trim(),
      classes.isEmpty ? const [] : classes.split(_space).take(32).toList(),
    );
    var style = index.resolve(
      element,
      _cssChain,
      _cssStyle,
      inlineStyle: e.attributes['style'],
    );
    if (index.exhausted) throw const _Truncate('style matching too costly');
    if (style.hidden) return _CssFrame(true, _stack, _cssStyle, false);
    style = _legacyLayout(e, name, style);
    final frame = _CssFrame(
      false,
      _stack,
      _cssStyle,
      true,
      _blockStyle,
      _insetStart,
      _insetEnd,
    );
    if (_containers.contains(name)) {
      // A container's side margins inset what it holds; its own text keeps
      // alignment and indent only. Its vertical space is not carried.
      _insetStart = _capSteps(_insetStart + style.marginLeftSteps);
      _insetEnd = _capSteps(_insetEnd + style.marginRightSteps);
      _blockStyle = style.copyWith(
        marginLeftSteps: 0,
        marginRightSteps: 0,
        spaceBeforeSteps: 0,
        spaceAfterSteps: 0,
      );
    } else if (_blockNames.contains(name)) {
      _blockStyle = style;
    }
    var stack = _stack;
    void add(TextSpanStyle s) {
      if (stack.length >= CompanionTextLimits.maxXhtmlSpanNesting) return;
      if (stack.any((w) => w is _StyleWrap && w.style == s)) return;
      stack = [...stack, _StyleWrap(s)];
    }

    if (style.italic) add(TextSpanStyle.emphasis);
    if (style.bold) add(TextSpanStyle.strong);
    switch (style.vertical) {
      case CssVerticalAlign.sub:
        add(TextSpanStyle.subscript);
      case CssVerticalAlign.superscript:
        add(TextSpanStyle.superscript);
      case CssVerticalAlign.baseline:
        break;
    }
    _stack = stack;
    _cssStyle = style;
    _cssChain.add(element);
    return frame;
  }

  static int _capSteps(int n) =>
      n > BlockLayout.maxIndentSteps ? BlockLayout.maxIndentSteps : n;

  /// Legacy presentational attributes, lowest priority: they apply only
  /// where the style sheets changed nothing. `<center>` and `align`, and
  /// MOBI 6's `<p width=… height=…>` (first-line indent, space before).
  CssStyle _legacyLayout(XmlElement e, String name, CssStyle style) {
    var out = style;
    final inherited = _cssStyle;
    if (out.align == inherited.align) {
      final CssAlign? legacy = name == 'center'
          ? CssAlign.center
          : _blockNames.contains(name) || _containers.contains(name)
          ? switch ((e.attributes['align'] ?? '').trim().toLowerCase()) {
              'left' => CssAlign.left,
              'right' => CssAlign.right,
              'center' || 'middle' => CssAlign.center,
              'justify' => CssAlign.justify,
              _ => null,
            }
          : null;
      if (legacy != null) out = out.copyWith(align: legacy);
    }
    if (name == 'p') {
      final w = e.attributes['width'];
      if (w != null && out.indentSteps == inherited.indentSteps) {
        final n = legacyIndentSteps(w);
        if (n != null && n > 0) out = out.copyWith(indentSteps: n);
      }
      final h = e.attributes['height'];
      if (h != null && out.spaceBeforeSteps == 0) {
        final n = legacySpacingSteps(h);
        if (n != null && n > 0) out = out.copyWith(spaceBeforeSteps: n);
      }
    }
    return out;
  }

  /// The layout for a block built now. [text] blocks (paragraphs, headings)
  /// take the indent; [aligned] ones the alignment; containers (quotes,
  /// lists) keep margins and spacing only, their content carries its own.
  BlockLayout _layoutNow({bool text = true, bool aligned = true}) {
    final s = _blockStyle;
    return BlockLayout(
      alignment: !aligned
          ? null
          : switch (s.align) {
              null => null,
              CssAlign.left => BlockAlignment.start,
              CssAlign.right => BlockAlignment.end,
              CssAlign.center => BlockAlignment.center,
              CssAlign.justify => BlockAlignment.justify,
            },
      indentSteps: text ? s.indentSteps : 0,
      marginStartSteps: s.marginLeftSteps + _insetStart,
      marginEndSteps: s.marginRightSteps + _insetEnd,
      spacingBeforeSteps: s.spaceBeforeSteps,
      spacingAfterSteps: s.spaceAfterSteps,
    );
  }

  void _cssLeave(_CssFrame frame) {
    if (!frame.pushed) return;
    _stack = frame.stack;
    _cssStyle = frame.style;
    _blockStyle = frame.blockStyle ?? CssStyle.initial;
    _insetStart = frame.insetStart;
    _insetEnd = frame.insetEnd;
    _cssChain.removeLast();
  }

  void _elementBody(XmlElement e, String name, _Sink sink) {
    switch (name) {
      case 'br':
        _id(e);
        _addInline(sink, _Item(null, _stack));
      case 'img':
        _id(e);
        _image(e.attributes['src'], e.attributes['alt'] ?? '', sink);
      case 'svg':
        _svg(e, sink);
      case 'math':
        _id(e);
        final alt = e.attributes['alttext'];
        if (alt != null) _text(' ${collapseWhitespace(alt)} ', sink);
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _flush(sink);
        _id(e);
        final outer = sink.headingLevel;
        sink.headingLevel = int.parse(name.substring(1));
        _children(e, sink);
        _flush(sink);
        sink.headingLevel = outer;
      case 'p':
        _flush(sink);
        _id(e);
        _children(e, sink);
        _flush(sink);
      case 'blockquote':
        _nested(e, sink, BlockQuoteBlock.new);
      case 'ul' || 'ol' || 'menu' || 'dir':
        _list(e, sink, ordered: name == 'ol');
      case 'dl':
        _definitions(e, sink);
      case 'pre' || 'listing' || 'xmp' || 'plaintext':
        _pre(e, sink);
      case 'hr':
        _flush(sink);
        _id(e);
        _emit(sink, HorizontalRuleBlock(layout: _layoutNow(text: false)));
      case 'table':
        _table(e, sink);
      case 'a':
        _link(e, sink);
      case 'ruby':
        _id(e);
        _ruby(e, sink);
      case 'switch':
        // epub:switch: only the fallback content.
        final fallback = e.child('default');
        if (fallback != null) _children(fallback, sink);
      default:
        if (_containers.contains(name)) {
          _flush(sink);
          _id(e);
          _children(e, sink);
          _flush(sink);
          return;
        }
        final style = _styles[name];
        _id(e);
        if (style == null) {
          _children(e, sink);
        } else {
          _within(_StyleWrap(style), e, sink, skip: _hasStyle(style));
        }
    }
  }

  bool _hasStyle(TextSpanStyle style) =>
      _stack.any((w) => w is _StyleWrap && w.style == style);

  bool get _inLink => _stack.any((w) => w is _LinkWrap || w is _NoteWrap);

  /// Converts the children of [e] inside [wrap] (unless [skip], or the
  /// span nesting limit is reached).
  void _within(_Wrap wrap, XmlElement e, _Sink sink, {bool skip = false}) {
    if (skip || _stack.length >= CompanionTextLimits.maxXhtmlSpanNesting) {
      _children(e, sink);
      return;
    }
    final outer = _stack;
    _stack = [...outer, wrap];
    try {
      _children(e, sink);
    } finally {
      _stack = outer;
    }
  }

  void _ruby(XmlElement e, _Sink sink) {
    for (final c in e.children) {
      switch (c) {
        case XmlText(:final text):
          _text(text, sink);
        case XmlElement(name: 'rt'):
          _text('(', sink);
          _children(c, sink);
          _text(')', sink);
        case XmlElement():
          _element(c, sink);
      }
    }
  }

  // Blocks.

  /// Adds [block] to [sink]; a chapter-level block takes the anchors seen
  /// since the previous one.
  void _emit(_Sink sink, TextBlock block) {
    _count();
    if (sink.depth == 0) {
      if (sink.blocks.length >= CompanionTextLimits.maxBlocksPerChapter) {
        throw const _Truncate('too many blocks');
      }
      if (_pendingIds.isNotEmpty) {
        final take = _pendingIds.length < CompanionTextLimits.maxAnchorsPerBlock
            ? _pendingIds.length
            : CompanionTextLimits.maxAnchorsPerBlock;
        block = _withAnchors(block, _pendingIds.sublist(0, take));
        _pendingIds.removeRange(0, take);
      }
    }
    sink.blocks.add(block);
  }

  /// Ends the paragraph or heading being built in [sink].
  void _flush(_Sink sink) {
    if (sink.inline.isEmpty) return;
    final spans = _spans(sink.inline);
    sink.inline.clear();
    final layout = sink.layout ?? _layoutNow();
    sink.layout = null;
    if (spans.isEmpty) return;
    final level = sink.headingLevel;
    _emit(
      sink,
      level == null
          ? ParagraphBlock(spans, layout: layout)
          : HeadingBlock(level, spans, layout: layout),
    );
  }

  void _nested(
    XmlElement e,
    _Sink sink,
    TextBlock Function(List<TextBlock> blocks, {BlockLayout layout}) make,
  ) {
    _flush(sink);
    _id(e);
    if (sink.depth >= _maxNesting) {
      _children(e, sink);
      _flush(sink);
      return;
    }
    final inner = _Sink(sink.depth + 1);
    _children(e, inner);
    _flush(inner);
    if (inner.blocks.isNotEmpty) {
      _emit(
        sink,
        make(inner.blocks, layout: _layoutNow(text: false, aligned: false)),
      );
    }
  }

  void _list(XmlElement e, _Sink sink, {required bool ordered}) {
    _flush(sink);
    _id(e);
    if (sink.depth >= _maxNesting) {
      _children(e, sink);
      _flush(sink);
      return;
    }
    final items = <TextListItem>[];
    _Sink? loose;
    void endLoose() {
      if (loose == null) return;
      _flush(loose!);
      if (loose!.blocks.isNotEmpty) items.add(TextListItem(loose!.blocks));
      loose = null;
    }

    for (final c in e.children) {
      if (c is XmlElement && c.name.toLowerCase() == 'li') {
        endLoose();
        final item = _Sink(sink.depth + 1);
        final frame = _cssEnter(c, 'li');
        try {
          if (frame.hidden) continue;
          _id(c);
          _children(c, item);
          _flush(item);
        } finally {
          _cssLeave(frame);
        }
        if (item.blocks.isNotEmpty) {
          _count();
          items.add(TextListItem(item.blocks));
        }
      } else {
        // Content outside an `li` becomes an item of its own.
        loose ??= _Sink(sink.depth + 1);
        switch (c) {
          case XmlText(:final text):
            _text(text, loose!);
          case XmlElement():
            _element(c, loose!);
        }
      }
    }
    endLoose();
    if (items.isEmpty) return;
    var start = 1;
    if (ordered) {
      final n = int.tryParse((e.attributes['start'] ?? '').trim());
      if (n != null) start = n.clamp(0, 1 << 30);
    }
    _emit(
      sink,
      ListBlock(
        ordered: ordered,
        items: items,
        start: start,
        layout: _layoutNow(text: false, aligned: false),
      ),
    );
  }

  void _definitions(XmlElement e, _Sink sink) {
    _flush(sink);
    _id(e);
    for (final c in e.children) {
      switch (c) {
        case XmlText(:final text):
          _text(text, sink);
        case XmlElement(name: 'dt'):
          _flush(sink);
          final frame = _cssEnter(c, 'dt');
          try {
            if (frame.hidden) continue;
            _id(c);
            _within(_StyleWrap(TextSpanStyle.strong), c, sink);
            _flush(sink);
          } finally {
            _cssLeave(frame);
          }
        case XmlElement():
          _element(c, sink);
      }
    }
    _flush(sink);
  }

  void _pre(XmlElement e, _Sink sink) {
    _flush(sink);
    _id(e);
    final out = StringBuffer();
    void walk(XmlElement el) {
      for (final c in el.children) {
        switch (c) {
          case XmlText(:final text):
            if (!_cssStyle.invisible) out.write(text);
          case XmlElement():
            final name = c.name.toLowerCase();
            if (_dropped.contains(name)) continue;
            final frame = _cssEnter(c, name);
            try {
              if (frame.hidden) continue;
              _id(c);
              if (name == 'br') {
                if (!_cssStyle.invisible) out.write('\n');
              } else {
                walk(c);
              }
            } finally {
              _cssLeave(frame);
            }
        }
      }
    }

    walk(e);
    var text = out
        .toString()
        .replaceAll('\r\n', '\n')
        .replaceAll(_preControls, '');
    if (text.startsWith('\n')) text = text.substring(1);
    _chars += text.length;
    if (_chars > CompanionTextLimits.maxXhtmlChapterChars) {
      throw const _Truncate('too much text');
    }
    if (text.trim().isEmpty) return;
    if (text.length > CompanionTextLimits.maxTextStringChars) {
      text = text.substring(0, CompanionTextLimits.maxTextStringChars);
    }
    _emit(sink, PreformattedBlock(text, layout: _layoutNow(text: false)));
  }

  void _table(XmlElement e, _Sink sink) {
    _flush(sink);
    _id(e);
    final rows = <List<TextTableCell>>[];
    var cut = false;
    void row(XmlElement tr) {
      final rowFrame = _cssEnter(tr, 'tr');
      final cells = <TextTableCell>[];
      try {
        if (rowFrame.hidden) return;
        _id(tr);
        for (final c in tr.elements) {
          final name = c.name.toLowerCase();
          if (name != 'td' && name != 'th') continue;
          if (cells.length >= CompanionTextLimits.maxTableColumns) {
            cut = true;
            break;
          }
          final cell = _Sink(sink.depth + 1);
          final frame = _cssEnter(c, name);
          try {
            if (frame.hidden) continue;
            _id(c);
            _children(c, cell);
            _flush(cell);
          } finally {
            _cssLeave(frame);
          }
          _count();
          cells.add(
            TextTableCell(_inlineOf(cell.blocks), header: name == 'th'),
          );
        }
      } finally {
        _cssLeave(rowFrame);
      }
      if (cells.isEmpty) return;
      if (rows.length >= CompanionTextLimits.maxTableRows) {
        cut = true;
        return;
      }
      rows.add(cells);
    }

    for (final c in e.elements) {
      switch (c.name.toLowerCase()) {
        case 'tr':
          row(c);
        case 'thead' || 'tbody' || 'tfoot':
          final frame = _cssEnter(c, c.name.toLowerCase());
          try {
            if (frame.hidden) continue;
            _id(c);
            for (final tr in c.elements) {
              if (tr.name.toLowerCase() == 'tr') row(tr);
            }
          } finally {
            _cssLeave(frame);
          }
        case 'caption':
          _flush(sink);
          final frame = _cssEnter(c, 'caption');
          try {
            if (frame.hidden) continue;
            _id(c);
            _children(c, sink);
            _flush(sink);
          } finally {
            _cssLeave(frame);
          }
        default:
          break;
      }
    }
    if (cut) _warn('a table was cut to the row and column limits');
    if (rows.every((r) => r.every((c) => c.spans.isEmpty))) return;
    _emit(sink, TableBlock(rows, layout: _layoutNow(text: false)));
  }

  /// The inline content of [blocks], one line per block (table cells hold
  /// inline content only; images in a cell are left out).
  List<TextSpanNode> _inlineOf(List<TextBlock> blocks) {
    final out = <TextSpanNode>[];
    void line(List<TextSpanNode> spans) {
      if (spans.isEmpty) return;
      if (out.isNotEmpty) {
        _count();
        out.add(const LineBreakSpan());
      }
      out.addAll(spans);
    }

    for (final b in blocks) {
      switch (b) {
        case ParagraphBlock(:final spans) || HeadingBlock(:final spans):
          line(spans);
        case BlockQuoteBlock(:final blocks):
          line(_inlineOf(blocks));
        case ListBlock(:final items):
          for (final i in items) {
            line(_inlineOf(i.blocks));
          }
        case PreformattedBlock(:final text):
          _count();
          line([TextRun(text)]);
        case TableBlock():
          _count();
          line([TextRun(b.plainText)]);
        case TextImageBlock() || HorizontalRuleBlock():
          break;
      }
    }
    return out;
  }

  // Images.

  void _image(String? src, String alt, _Sink sink) {
    final ref = (src ?? '').trim();
    if (ref.isEmpty) return;
    if (_scheme.hasMatch(ref) || ref.startsWith('//')) {
      _warn('a remote or inline image was dropped');
      return;
    }
    final path = resolveEpubHref(_ctx.path, ref).path;
    final modelPath = path == null ? null : _ctx.imageOfPath[path];
    if (path == null || modelPath == null) {
      _warn('an image that is not a usable manifest item was dropped');
      return;
    }
    _flush(sink);
    var text = collapseWhitespace(alt.replaceAll(_controls, ''));
    if (text.length > CompanionTextLimits.maxImageAltChars) {
      text = text.substring(0, CompanionTextLimits.maxImageAltChars);
    }
    _images.putIfAbsent(path, () => modelPath);
    _emit(
      sink,
      TextImageBlock(
        path: modelPath,
        altText: text,
        layout: _layoutNow(text: false),
      ),
    );
  }

  /// An SVG wrapper (common for cover pages): only its `image` elements that
  /// name an image of the book are kept.
  void _svg(XmlElement e, _Sink sink) {
    _id(e);
    final label = e.attributes['aria-label'] ?? e.child('title')?.text ?? '';
    void walk(XmlElement el) {
      for (final c in el.elements) {
        if (c.name == 'image') {
          _image(c.attr('href'), label, sink);
        } else if (!_dropped.contains(c.name.toLowerCase()) &&
            c.name != 'foreignObject') {
          walk(c);
        }
      }
    }

    walk(e);
  }

  // Links.

  void _link(XmlElement e, _Sink sink) {
    _id(e);
    final href = e.attributes['href'];
    final target = href == null || _inLink ? null : _target(href);
    if (target == null) {
      _children(e, sink);
      return;
    }
    if (target is InternalLinkTarget &&
        target.anchorId != null &&
        _isNoteReference(e)) {
      _within(_NoteWrap(target), e, sink);
    } else {
      _within(_LinkWrap(target), e, sink);
    }
  }

  /// Where [href] points, or null when the model must not keep it: only
  /// `http` and `https` addresses are external links; a document of the
  /// book is an internal link only when it is a chapter.
  TextLinkTarget? _target(String href) {
    final ref = href.trim();
    if (ref.isEmpty) return null;
    final scheme = _scheme.firstMatch(ref)?.group(1)?.toLowerCase();
    if (scheme != null) {
      if (scheme != 'http' && scheme != 'https') return null;
      if (ref.length > CompanionTextLimits.maxExternalUrlChars ||
          _unsafeUrlChars.hasMatch(ref)) {
        return null;
      }
      final uri = Uri.tryParse(ref);
      if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
        return null;
      }
      return ExternalLinkTarget(ref);
    }
    if (ref.startsWith('#')) {
      final anchor = epubAnchorId(_fragment(ref.substring(1)));
      return anchor == null ? null : InternalLinkTarget(_ctx.chapterId, anchor);
    }
    final resolved = resolveEpubHref(_ctx.path, ref);
    final path = resolved.path;
    if (path == null) return null;
    final chapter = path == _ctx.path
        ? _ctx.chapterId
        : _ctx.chapterIdOfPath[path];
    if (chapter == null) return null;
    final fragment = resolved.fragment;
    return InternalLinkTarget(
      chapter,
      fragment == null ? null : epubAnchorId(fragment),
    );
  }

  String _fragment(String raw) {
    final href = resolveEpubHref(_ctx.path, '#$raw');
    return href.fragment ?? '';
  }

  /// A note reference: `epub:type="noteref"`, `role="doc-noteref"`, a
  /// footnote-anchor class, or a short marker inside or around `sup`.
  bool _isNoteReference(XmlElement a) {
    List<String> tokens(String? v) =>
        v == null ? const [] : v.trim().split(_space);
    if (tokens(a.prefixedAttr('type')).contains('noteref')) return true;
    if (tokens(a.attributes['role']).contains('doc-noteref')) return true;
    if (tokens(a.attributes['class']).any(_noteClass.hasMatch)) return true;
    final marker = collapseWhitespace(a.text);
    if (marker.isEmpty || marker.length > 8) return false;
    if (_hasStyle(TextSpanStyle.superscript)) return true;
    final elements = a.elements.toList();
    final onlySup =
        elements.length == 1 &&
        elements.single.name.toLowerCase() == 'sup' &&
        a.children.whereType<XmlText>().every((t) => t.text.trim().isEmpty);
    return onlySup;
  }

  // Inline content to spans.

  /// The spans of [items]: whitespace collapsed by the HTML rules (runs of
  /// spaces, tabs and line feeds become one space, none at the start, the
  /// end or around a line break), empty runs dropped, wrappers nested. Empty
  /// when nothing visible is left.
  List<TextSpanNode> _spans(List<_Item> source) {
    final items = <_Item>[];
    var lastSpace = true;
    for (final it in source) {
      final text = it.text;
      if (text == null) {
        _trimEnd(items);
        items.add(it);
        lastSpace = true;
        continue;
      }
      var t = text.replaceAll(_collapsible, ' ');
      if (lastSpace && t.startsWith(' ')) t = t.substring(1);
      if (t.isEmpty) continue;
      lastSpace = t.endsWith(' ');
      items.add(_Item(t, it.stack));
    }
    _trimEnd(items);
    while (items.isNotEmpty && items.first.text == null) {
      items.removeAt(0);
    }
    while (items.isNotEmpty && items.last.text == null) {
      items.removeLast();
      _trimEnd(items);
    }
    if (!items.any((i) => i.text != null && i.text!.trim().isNotEmpty)) {
      return const [];
    }
    return _group(items, 0);
  }

  void _trimEnd(List<_Item> items) {
    while (items.isNotEmpty) {
      final last = items.last;
      final t = last.text;
      if (t == null) return;
      if (!t.endsWith(' ')) return;
      final trimmed = t.substring(0, t.length - 1);
      if (trimmed.isEmpty) {
        items.removeLast();
      } else {
        last.text = trimmed;
        return;
      }
    }
  }

  List<TextSpanNode> _group(List<_Item> items, int depth) {
    final out = <TextSpanNode>[];
    var i = 0;
    while (i < items.length) {
      final it = items[i];
      if (it.stack.length <= depth) {
        final text = it.text;
        if (text == null) {
          _count();
          out.add(const LineBreakSpan());
          i++;
        } else {
          // Adjacent texts are joined once (task 2.27): joining them one by
          // one copied the growing run each time, 21 s for a paragraph of
          // 100,000 elements.
          final joined = StringBuffer(text);
          i++;
          while (i < items.length &&
              items[i].stack.length <= depth &&
              items[i].text != null) {
            joined.write(items[i].text);
            i++;
          }
          _addText(out, joined.toString());
        }
        continue;
      }
      final wrap = it.stack[depth];
      var j = i + 1;
      while (j < items.length &&
          items[j].stack.length > depth &&
          identical(items[j].stack[depth], wrap)) {
        j++;
      }
      final children = _group(items.sublist(i, j), depth + 1);
      if (children.isNotEmpty) {
        _count();
        out.add(switch (wrap) {
          _StyleWrap(:final style) => StyledSpan(style, children),
          _LinkWrap(:final target) => LinkSpan(target, children),
          _NoteWrap(:final target) => NoteReferenceSpan(target, children),
        });
      }
      i = j;
    }
    return out;
  }

  void _addText(List<TextSpanNode> out, String text) {
    const max = CompanionTextLimits.maxTextStringChars;
    final last = out.isEmpty ? null : out.last;
    if (last is TextRun && last.text.length + text.length <= max) {
      out.last = TextRun(last.text + text);
      return;
    }
    for (var at = 0; at < text.length; at += max) {
      _count();
      final end = at + max < text.length ? at + max : text.length;
      out.add(TextRun(text.substring(at, end)));
    }
  }
}

/// [block] with [anchors] as its anchor ids.
TextBlock _withAnchors(TextBlock block, List<String> anchors) =>
    switch (block) {
      ParagraphBlock(:final spans) => ParagraphBlock(
        spans,
        anchorIds: anchors,
        layout: block.layout,
      ),
      HeadingBlock(:final level, :final spans) => HeadingBlock(
        level,
        spans,
        anchorIds: anchors,
        layout: block.layout,
      ),
      BlockQuoteBlock(:final blocks) => BlockQuoteBlock(
        blocks,
        anchorIds: anchors,
        layout: block.layout,
      ),
      ListBlock(:final ordered, :final items, :final start) => ListBlock(
        ordered: ordered,
        items: items,
        start: start,
        anchorIds: anchors,
        layout: block.layout,
      ),
      PreformattedBlock(:final text) => PreformattedBlock(
        text,
        anchorIds: anchors,
        layout: block.layout,
      ),
      HorizontalRuleBlock() => HorizontalRuleBlock(
        anchorIds: anchors,
        layout: block.layout,
      ),
      TextImageBlock(
        :final path,
        :final altText,
        :final width,
        :final height,
      ) =>
        TextImageBlock(
          path: path,
          altText: altText,
          width: width,
          height: height,
          anchorIds: anchors,
          layout: block.layout,
        ),
      TableBlock(:final rows) => TableBlock(
        rows,
        anchorIds: anchors,
        layout: block.layout,
      ),
    };
