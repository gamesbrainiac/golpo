/// MOBI 6 to the internal text model (add-companion-texts task 2.8, design
/// D5; spec "MOBI rendering").
///
/// The decompressed text of the MOBI 6 part is read by the tolerant
/// [MobiMarkupTokenizer] and built, one bounded unit at a time, into the
/// same document tree the EPUB path parses, which [convertXhtmlTree] turns
/// into blocks: ONE allowlist decides what the model can carry for both
/// formats. MOBI-only markup is rewritten into that tree's vocabulary first:
/// * `<a filepos=N>` becomes a link to the anchor `fpN`, and an anchor `fpN`
///   is placed at byte offset N of the RAW text (before decoding, as the
///   format counts), so it lands on the block holding that offset or the
///   next one; `<a name=x>` becomes the anchor `x`;
/// * `<img recindex=N>` becomes a reference to image N of the book (records
///   are only referenced here; extraction and downscaling are the image
///   stage's, task 2.5);
/// * `<mbp:pagebreak>` ends a unit and is a chapter boundary candidate;
/// * `<font>`, `<u>`, `<big>`, `<small>` keep their text only; `<center>` is
///   a container, and `<center>`, `align` and `<p width|height>` (first-line
///   indent, space before) become block layout (task 2.25); everything else follows the shared allowlist.
///
/// Chapters, in this order of preference (the first that gives any):
/// 1. the NCX index (INDX records), every entry at every depth a boundary
///    (the hierarchy is flattened; entries at one offset share a chapter,
///    titled "Parent: Child");
/// 2. the guide's `<reference type="toc" filepos=...>` contents page: each
///    link on that page (up to the next page break) is a chapter, titled by
///    the link text;
/// 3. page breaks plus headings (see [_byPageBreaksAndHeadings]);
/// 4. the TXT heading heuristics ([detectTxtHeadings]) over the paragraphs;
/// 5. one chapter.
/// Content before the first contents entry is a "Front matter" chapter.
/// Boundaries fall between top-level blocks, so a block is never split;
/// every chapter has at least one block; a chapter past the section limits
/// is split into parts "(2)", "(3)".
///
/// A bare PalmDOC book (`TEXtREAd`, no MOBI header) whose text holds no
/// markup is plain text and goes through [convertTxt].
///
/// KF8: a KF8-only file is [MobiProblem.unsupportedVariant] here (KF8 goes
/// through the skeleton and fragment tables, task 2.24); a combined file
/// converts its MOBI 6 part.
///
/// Never throws for file content: every outcome is a [MobiContentResult].
library;

import 'dart:typed_data';

import '../epub/css_subset.dart' show CssBook;
import '../epub/xhtml_converter.dart';
import '../epub/xml_reader.dart';
import '../ingest/limits.dart';
import '../ingest/sniff.dart' show TextRefusal;
import '../model/text_model.dart';
import '../txt/txt_convert.dart' show convertTxt;
import '../txt/txt_headings.dart';
import 'mobi_container.dart';
import 'mobi_header.dart';
import 'mobi_indx.dart';
import 'mobi_markup.dart';
import 'mobi_result.dart';

/// The version of the MOBI converter (column `converted_version`, design
/// D7): raise it when the output for the same book changes.
const mobiConverterVersion = 3;

/// Title of the chapter that holds what comes before the first contents
/// entry (the same words the TXT converter uses).
const mobiFrontMatterTitle = 'Front matter';

/// Where the chapter list came from.
enum MobiTocSource {
  /// The NCX index (INDX records).
  ncx,

  /// The links of the guide's contents page.
  contentsPage,

  /// Page breaks and headings.
  pageBreaksAndHeadings,

  /// The TXT heading heuristics.
  headingHeuristics,

  /// No structure found: one chapter.
  singleChapter,

  /// A bare PalmDOC book of plain text, converted as TXT.
  plainText,
}

/// One image the chapters reference: the model [path] (`img/<name>`), the
/// image [number] (0-based, `recindex` minus 1, as
/// [MobiContainer.readImage] takes it) and its absolute [recordIndex].
final class MobiImageReference {
  const MobiImageReference({
    required this.path,
    required this.number,
    required this.recordIndex,
    required this.mediaType,
  });

  final String path;
  final int number;
  final int recordIndex;
  final String mediaType;

  @override
  String toString() => 'MobiImageReference($path <- image $number)';
}

/// Why part of a chapter could not be converted.
enum MobiChapterProblem {
  /// The converter failed on a unit of markup (a bug guard; the unit is
  /// left out and the rest converts).
  unconvertible,
}

/// Markup left out of a chapter; the rest of the book still converts.
final class MobiChapterFailure {
  const MobiChapterFailure({
    required this.chapterId,
    required this.offset,
    required this.problem,
    required this.detail,
  });

  final String chapterId;

  /// Byte offset of the unit that failed.
  final int offset;
  final MobiChapterProblem problem;

  /// English, for logs.
  final String detail;

  @override
  String toString() => 'MobiChapterFailure($chapterId @$offset)';
}

/// What MOBI conversion decided.
sealed class MobiContentResult {
  const MobiContentResult();
}

/// The text was converted (parts may have failed on their own).
final class MobiContentConverted extends MobiContentResult {
  const MobiContentConverted({
    required this.chapters,
    required this.failures,
    required this.truncatedChapterIds,
    required this.images,
    required this.warnings,
    required this.tocSource,
    this.title,
    this.language,
  });

  /// The chapters in reading order, each with at least one block. Empty
  /// only for a book with no readable content (or a cancelled conversion).
  final List<TextChapter> chapters;
  final List<MobiChapterFailure> failures;

  /// Chapters a limit cut short.
  final List<String> truncatedChapterIds;

  /// The images the chapters reference, in first-use order.
  final List<MobiImageReference> images;

  /// Non-fatal findings, English, for logs.
  final List<String> warnings;

  final MobiTocSource tocSource;
  final String? title;
  final String? language;

  /// The chapter list with each chapter's block count.
  List<TextChapterRef> get chapterRefs => [
    for (final c in chapters)
      TextChapterRef(id: c.id, title: c.title, blockCount: c.blocks.length),
  ];

  /// The converted text.
  TextDocument get document => TextDocument(
    converterVersion: mobiConverterVersion,
    title: title,
    language: language,
    chapters: chapters,
  );
}

/// The book was refused.
final class MobiContentRefused extends MobiContentResult {
  const MobiContentRefused(this.problem, this.detail);

  final MobiProblem problem;

  /// English, for logs.
  final String detail;

  TextRefusal get reason => problem.refusal;

  @override
  String toString() => 'MobiContentRefused(${problem.name}: $detail)';
}

/// Converts the MOBI 6 part of [container]. [isCancelled] is polled between
/// units; when it turns true an empty conversion is returned. Never throws.
Future<MobiContentResult> convertMobi6Content(
  MobiContainer container, {
  bool Function()? isCancelled,
}) async {
  try {
    final part = container.mobi6;
    if (part == null) {
      return const MobiContentRefused(
        MobiProblem.unsupportedVariant,
        'a KF8-only file (KF8 conversion is not available yet)',
      );
    }
    final warnings = <String>[];
    void warn(String m) {
      if (warnings.length < CompanionTextLimits.maxMobiWarnings) {
        warnings.add(m);
      }
    }

    if (container.kf8 != null) {
      warn('a combined file: its MOBI 6 part was converted');
    }
    final read = await part.readText();
    if (read is! MobiOk<MobiText>) {
      final f = read as MobiFailure<MobiText>;
      return MobiContentRefused(f.problem, f.detail);
    }
    final text = read.value;
    final cancelled = isCancelled ?? () => false;
    final metadata = part.metadata;
    MobiContentConverted empty(MobiTocSource source) => MobiContentConverted(
      chapters: const [],
      failures: const [],
      truncatedChapterIds: const [],
      images: const [],
      warnings: List.unmodifiable(warnings),
      tocSource: source,
      title: metadata.title,
      language: metadata.language,
    );
    if (cancelled()) return empty(MobiTocSource.singleChapter);

    final scan = _scan(text.bytes, text.encoding);
    if (!part.header.hasMobiHeader && scan.markupTags == 0) {
      final doc = convertTxt(
        text.encoding.decode(text.bytes),
        title: metadata.title,
        isCancelled: cancelled,
      );
      return MobiContentConverted(
        chapters: doc.chapters,
        failures: const [],
        truncatedChapterIds: const [],
        images: const [],
        warnings: List.unmodifiable(warnings),
        tocSource: MobiTocSource.plainText,
        title: metadata.title ?? doc.title,
        language: metadata.language,
      );
    }

    // The table of contents, in order of preference.
    var toc = <MobiTocEntry>[];
    var source = MobiTocSource.singleChapter;
    final ncx = await readMobiNcx(container, part);
    switch (ncx) {
      case MobiOk(:final value):
        toc = [
          for (final e in value)
            if (e.offset >= 0 && e.offset < text.bytes.length) e,
        ];
        if (toc.isNotEmpty) source = MobiTocSource.ncx;
      case MobiFailure(:final problem, :final detail):
        warn('the NCX index was not read (${problem.name}: $detail)');
    }
    if (toc.isEmpty && scan.guideToc != null) {
      toc = _contentsPage(scan, scan.guideToc!);
      if (toc.isNotEmpty) source = MobiTocSource.contentsPage;
    }
    if (cancelled()) return empty(source);

    // Images by record number.
    final imageOfPath = <String, String>{};
    final imageRefs = <String, MobiImageReference>{};
    for (final rec in scan.recindexes.toList()..sort()) {
      final r = await container.readImage(rec - 1);
      if (r case MobiOk(value: final MobiImage image)) {
        final ext = switch (image.type) {
          MobiImageType.jpeg => 'jpg',
          MobiImageType.png => 'png',
          MobiImageType.gif => 'gif',
        };
        final path = 'img/mobi-${rec.toString().padLeft(5, '0')}.$ext';
        imageOfPath['recindex/$rec'] = path;
        imageRefs['recindex/$rec'] = MobiImageReference(
          path: path,
          number: image.number,
          recordIndex: image.recordIndex,
          mediaType: image.type.mediaType,
        );
      } else {
        warn('image recindex $rec is not a readable image; dropped');
      }
    }
    if (cancelled()) return empty(source);

    final requests = <_Request>[
      for (final p in scan.pageBreaks) _Request(p, null),
      for (var i = 0; i < toc.length; i++) _Request(toc[i].offset, i),
    ]..sort((a, b) => a.offset.compareTo(b.offset));
    final seg = _Segmenter(
      bytes: text.bytes,
      encoding: text.encoding,
      requests: requests,
      targets: scan.targets.toList()..sort(),
      imageOfPath: imageOfPath,
      warn: warn,
      isCancelled: cancelled,
    );
    if (!seg.run()) return empty(source);

    final starts = switch (source) {
      MobiTocSource.ncx || MobiTocSource.contentsPage => _byContents(seg, toc),
      _ => null,
    };
    var chapterStarts = starts;
    if (chapterStarts == null || chapterStarts.isEmpty) {
      chapterStarts = _byPageBreaksAndHeadings(seg);
      source = MobiTocSource.pageBreaksAndHeadings;
      if (chapterStarts == null) {
        chapterStarts = _byHeuristics(seg.blocks);
        source = MobiTocSource.headingHeuristics;
      }
      if (chapterStarts == null) {
        chapterStarts = [
          _Start(0, metadata.title ?? CompanionTextLimits.txtFallbackTitle),
        ];
        source = MobiTocSource.singleChapter;
      }
    }
    final book = _assemble(
      seg,
      chapterStarts,
      metadata.title ?? CompanionTextLimits.txtFallbackTitle,
      warn,
    );
    final used = <String>{};
    final images = <MobiImageReference>[];
    for (final p in seg.imagePaths) {
      final ref = imageRefs[p];
      if (ref != null && used.add(p)) images.add(ref);
    }
    return MobiContentConverted(
      chapters: List.unmodifiable(book.chapters),
      failures: List.unmodifiable(book.failures),
      truncatedChapterIds: List.unmodifiable(book.truncated),
      images: List.unmodifiable(images),
      warnings: List.unmodifiable(warnings),
      tocSource: source,
      title: metadata.title,
      language: metadata.language,
    );
  } on Object catch (e) {
    return MobiContentRefused(MobiProblem.corrupt, 'unexpected: $e');
  }
}

// ------------------------------------------------------------------- scan

final class _Link {
  _Link(this.at, this.target);
  final int at;
  final int target;
  final StringBuffer title = StringBuffer();
}

final class _Scan {
  final List<int> pageBreaks = [];
  int? guideToc;
  final List<_Link> links = [];
  final Set<int> targets = {};
  final Set<int> recindexes = {};
  int markupTags = 0;
}

const _markup = {
  'html', 'body', 'p', 'br', 'div', 'pagebreak', 'h1', 'h2', 'h3', 'h4', //
  'h5', 'h6', 'i', 'b', 'a', 'img', 'blockquote', 'font', 'center',
};

final RegExp _digits = RegExp(r'^\d{1,10}$');

int? _number(String? raw, int max) {
  if (raw == null) return null;
  final s = raw.trim();
  if (!_digits.hasMatch(s)) return null;
  final n = int.parse(s);
  return n < max ? n : null;
}

/// One pass over the markup for what the chapter split needs first: page
/// breaks, the guide's contents page, link targets, image numbers.
_Scan _scan(Uint8List bytes, MobiTextEncoding encoding) {
  final out = _Scan();
  final tok = MobiMarkupTokenizer(bytes, encoding);
  final t = MobiToken();
  _Link? open;
  const maxTitle = CompanionTextLimits.maxMobiTitleChars;
  while (tok.next(t)) {
    if (tok.tokens > CompanionTextLimits.maxMobiTokens) break;
    switch (t.kind) {
      case MobiTokenKind.start:
        if (_markup.contains(t.name)) out.markupTags++;
        switch (t.name) {
          case 'pagebreak':
            if (out.pageBreaks.length < CompanionTextLimits.maxMobiTocEntries) {
              out.pageBreaks.add(t.start);
            }
          case 'reference':
            if (out.guideToc == null &&
                (t.attributes['type'] ?? '').trim().toLowerCase() == 'toc') {
              out.guideToc = _number(t.attributes['filepos'], bytes.length);
            }
          case 'a':
            open = null;
            final fp = _number(t.attributes['filepos'], bytes.length);
            if (fp != null &&
                out.targets.length < CompanionTextLimits.maxMobiLinkTargets) {
              out.targets.add(fp);
              if (out.links.length < CompanionTextLimits.maxMobiLinkTargets) {
                out.links.add(open = _Link(t.start, fp));
              }
            }
          case 'img':
            final r = _number(t.attributes['recindex'], 1 << 20);
            if (r != null &&
                r >= 1 &&
                out.recindexes.length <
                    CompanionTextLimits.maxMobiImageReferences) {
              out.recindexes.add(r);
            }
        }
      case MobiTokenKind.end:
        if (t.name == 'a') open = null;
      case MobiTokenKind.text:
        if (open != null && open.title.length < maxTitle * 2) {
          open.title.write(tok.text(t));
        }
    }
  }
  return out;
}

/// The entries of the contents page at [at]: the links on it, up to the next
/// page break, that point outside the page, in target order.
List<MobiTocEntry> _contentsPage(_Scan scan, int at) {
  var end = at + CompanionTextLimits.maxMobiContentsPageBytes;
  for (final p in scan.pageBreaks) {
    if (p > at) {
      if (p < end) end = p;
      break;
    }
  }
  final byTarget = <int, String>{};
  for (final l in scan.links) {
    if (l.at < at || l.at >= end) continue;
    if (l.target >= at && l.target < end) continue;
    if (byTarget.length >= CompanionTextLimits.maxMobiTocEntries) break;
    byTarget.putIfAbsent(l.target, () => _title(l.title.toString()));
  }
  final targets = byTarget.keys.toList()..sort();
  return [
    for (final t in targets)
      MobiTocEntry(offset: t, title: byTarget[t]!, depth: 0),
  ];
}

final RegExp _titleControls = RegExp(r'[\x00-\x1F\x7F]');

/// [raw] as a plain, bounded title ('' when nothing is left).
String _title(String raw) {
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

// -------------------------------------------------------------- segmenter

/// A chapter boundary candidate at a byte offset: a page break ([toc] null)
/// or contents entry [toc].
final class _Request {
  _Request(this.offset, this.toc);
  final int offset;
  final int? toc;
}

/// One converted unit of markup.
final class _Unit {
  _Unit(this.offset, this.blockStart);
  final int offset;
  final int blockStart;
  int blockCount = 0;
  bool pageBreak = false;
  final List<int> toc = [];
  bool truncated = false;
  String? failure;
}

final class _Open {
  _Open(this.element);
  final XmlElement element;
  String get name => element.name;
}

const _void = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'keygen', //
  'link', 'meta', 'param', 'source', 'track', 'wbr', 'pagebreak',
};

/// Elements a unit boundary may not fall inside (it would split a block).
const _blockish = {
  'p', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'li', 'dt', 'dd', 'pre', //
  'blockquote', 'ul', 'ol', 'dl', 'menu', 'dir', 'table', 'tr', 'td', 'th',
  'caption', 'thead', 'tbody', 'tfoot', 'listing', 'xmp',
};

/// Start tags that close an open `p` (HTML's rule, simplified).
const _closesP = {
  'p', 'div', 'blockquote', 'ul', 'ol', 'dl', 'table', 'pre', 'hr', //
  'center', 'pagebreak', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'address',
  'section', 'article', 'aside', 'header', 'footer', 'nav', 'figure',
  'menu', 'dir', 'listing', 'xmp', 'li', 'dd', 'dt',
};

const _headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
const _pScope = {'td', 'th', 'li', 'table', 'dd', 'dt', 'caption'};

/// Tokenizes the whole text and converts it unit by unit: a unit ends at a
/// boundary request or past [CompanionTextLimits.mobiSegmentBytes], at the
/// first token where no block is open (or, past
/// [CompanionTextLimits.maxMobiSegmentBytes] or the element limit, at the
/// next token anyway). Elements open at the end of a unit are reopened at
/// the start of the next one.
final class _Segmenter {
  _Segmenter({
    required this.bytes,
    required this.encoding,
    required this.requests,
    required this.targets,
    required this.imageOfPath,
    required this.warn,
    required this.isCancelled,
  });

  final Uint8List bytes;
  final MobiTextEncoding encoding;
  final List<_Request> requests;
  final List<int> targets;
  final Map<String, String> imageOfPath;
  final void Function(String) warn;
  final bool Function() isCancelled;

  final List<TextBlock> blocks = [];
  final List<_Unit> units = [];
  final List<String> imagePaths = [];
  bool tokensCut = false;

  int _req = 0;
  int _target = 0;
  late XmlElement _root;
  final List<_Open> _stack = [];
  int _openBlocks = 0;
  int _elements = 0;
  late _Unit _unit;
  final List<String> _unitAnchors = [];
  final List<String> _carryAnchors = [];
  bool _carryPageBreak = false;
  final List<int> _carryToc = [];

  late final _ctx = XhtmlDocumentContext(
    path: 'text.html',
    chapterId: _placeholder,
    imageOfPath: imageOfPath,
    styles: CssBook(),
  );

  /// False when cancelled.
  bool run() {
    _begin(0);
    final tok = MobiMarkupTokenizer(bytes, encoding);
    final t = MobiToken();
    while (tok.next(t)) {
      if (tok.tokens > CompanionTextLimits.maxMobiTokens) {
        tokensCut = true;
        warn('the markup has too many tokens; the book was cut short');
        break;
      }
      switch (t.kind) {
        case MobiTokenKind.start:
          _implicitClose(t.name);
          if (!_cutAt(t.start)) return false;
          _inject(t.start);
          _startElement(t);
        case MobiTokenKind.text:
          final s = tok.text(t);
          if (s.trim().isNotEmpty && !_cutAt(t.start)) return false;
          _inject(t.start);
          _parent.children.add(XmlText(s));
        case MobiTokenKind.end:
          _endElement(t.name);
      }
    }
    _inject(bytes.length + 1);
    _finish();
    return true;
  }

  XmlElement get _parent => _stack.isEmpty ? _root : _stack.last.element;

  void _begin(int offset) {
    _root = XmlElement('body', {}, 'body');
    _elements = 0;
    _unit = _Unit(offset, blocks.length);
    _unitAnchors.clear();
    if (_carryPageBreak) _unit.pageBreak = true;
    _unit.toc.addAll(_carryToc);
    _carryPageBreak = false;
    _carryToc.clear();
    while (_req < requests.length && requests[_req].offset <= offset) {
      final r = requests[_req++];
      if (r.toc == null) {
        _unit.pageBreak = true;
      } else {
        _unit.toc.add(r.toc!);
      }
    }
  }

  /// Ends the unit before [offset] when a boundary or size asks for it.
  /// False when cancelled.
  bool _cutAt(int offset) {
    final pending = _req < requests.length && requests[_req].offset <= offset;
    final size = offset - _unit.offset;
    final bool cut;
    if (_openBlocks == 0) {
      cut =
          pending ||
          size >= CompanionTextLimits.mobiSegmentBytes ||
          _elements >= CompanionTextLimits.maxXhtmlElements;
    } else {
      cut =
          size >= CompanionTextLimits.maxMobiSegmentBytes ||
          _elements >= CompanionTextLimits.maxXhtmlElements;
    }
    if (!cut || offset == _unit.offset) return true;
    _finish();
    if (isCancelled()) return false;
    final reopen = [for (final o in _stack) o.element];
    _stack.clear();
    _openBlocks = 0;
    _begin(offset);
    for (final e in reopen) {
      final copy = XmlElement(e.name, {
        for (final a in e.attributes.entries)
          if (a.key != 'id') a.key: a.value,
      }, e.qualifiedName);
      _parent.children.add(copy);
      _push(copy);
    }
    return true;
  }

  /// Places the anchors of every link target at or before [offset].
  void _inject(int offset) {
    while (_target < targets.length && targets[_target] <= offset) {
      final id = 'fp${targets[_target++]}';
      _unitAnchors.add(id);
      _parent.children.add(XmlElement('a', {'id': id}, 'a'));
    }
  }

  void _push(XmlElement e) {
    _stack.add(_Open(e));
    if (_blockish.contains(e.name)) _openBlocks++;
  }

  void _popTo(int index) {
    while (_stack.length > index) {
      final o = _stack.removeLast();
      if (_blockish.contains(o.name)) _openBlocks--;
    }
  }

  /// Closes the innermost element named in [names] unless an element of
  /// [scope] comes first.
  void _closeIn(Set<String> names, Set<String> scope) {
    for (var i = _stack.length - 1; i >= 0; i--) {
      final n = _stack[i].name;
      if (names.contains(n)) {
        _popTo(i);
        return;
      }
      if (scope.contains(n)) return;
    }
  }

  void _implicitClose(String name) {
    if (_closesP.contains(name)) _closeIn(const {'p'}, _pScope);
    if (_headings.contains(name)) _closeIn(_headings, _pScope);
    switch (name) {
      case 'li':
        _closeIn(const {'li'}, const {'ul', 'ol', 'menu', 'dir', 'table'});
      case 'dt' || 'dd':
        _closeIn(const {'dt', 'dd'}, const {'dl', 'table'});
      case 'tr':
        _closeIn(const {'tr'}, const {'table'});
      case 'td' || 'th':
        _closeIn(const {'td', 'th'}, const {'tr', 'table'});
      case 'thead' || 'tbody' || 'tfoot':
        _closeIn(const {'thead', 'tbody', 'tfoot'}, const {'table'});
    }
  }

  void _startElement(MobiToken t) {
    final e = XmlElement(
      t.name,
      _attributes(t.name, t.attributes),
      t.qualifiedName,
    );
    _parent.children.add(e);
    _elements++;
    if (t.selfClosing || _void.contains(t.name)) return;
    if (_stack.length >= CompanionTextLimits.maxXhtmlDepth - 2) return;
    _push(e);
  }

  void _endElement(String name) {
    for (var i = _stack.length - 1; i >= 0; i--) {
      if (_stack[i].name == name) {
        _popTo(i);
        return;
      }
    }
  }

  /// The attributes the tree carries: MOBI's `filepos`, `recindex` and
  /// `name` rewritten into the shared converter's `href`, `src` and `id`.
  Map<String, String> _attributes(String name, Map<String, String> raw) {
    final out = <String, String>{
      for (final a in raw.entries)
        if (a.key != 'filepos' && a.key != 'recindex' && a.key != 'name')
          a.key: a.value,
    };
    switch (name) {
      case 'a':
        final anchor = raw['name'];
        if (anchor != null && !out.containsKey('id')) out['id'] = anchor;
        final fp = _number(raw['filepos'], bytes.length);
        if (fp != null && _isTarget(fp)) out['href'] = '#fp$fp';
      case 'img':
        out.remove('src');
        final r = _number(raw['recindex'], 1 << 20);
        if (r != null && imageOfPath.containsKey('recindex/$r')) {
          out['src'] = 'recindex/$r';
        }
    }
    return out;
  }

  bool _isTarget(int fp) {
    var lo = 0;
    var hi = targets.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final v = targets[mid];
      if (v == fp) return true;
      if (v < fp) {
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return false;
  }

  /// Converts the unit built so far.
  void _finish() {
    final unit = _unit;
    if (_carryAnchors.isNotEmpty) {
      _root.children.insertAll(0, [
        for (final id in _carryAnchors) XmlElement('a', {'id': id}, 'a'),
      ]);
      _unitAnchors.insertAll(0, _carryAnchors);
      _carryAnchors.clear();
    }
    if (_root.children.isNotEmpty) {
      try {
        final r = convertXhtmlTree(_root, _ctx);
        blocks.addAll(r.blocks);
        unit
          ..blockCount = r.blocks.length
          ..truncated = r.truncated;
        for (final p in r.imagePaths) {
          if (!imagePaths.contains(p)) imagePaths.add(p);
        }
        for (final w in r.warnings) {
          warn('at byte ${unit.offset}: $w');
        }
      } on Object catch (e) {
        unit.failure = '$e';
        warn('at byte ${unit.offset}: markup left out ($e)');
      }
    }
    if (unit.blockCount == 0) {
      // Nothing to hold the boundary or the anchors: they move on.
      _carryPageBreak = _carryPageBreak || unit.pageBreak;
      _carryToc.addAll(unit.toc);
      _carryAnchors.addAll(_unitAnchors);
    }
    units.add(unit);
  }
}

const _placeholder = 'mobi';

// --------------------------------------------------------------- chapters

/// A chapter starting at top-level block [block]; [title] null means "from
/// its first heading or text".
final class _Start {
  _Start(this.block, this.title);
  final int block;
  String? title;
}

List<_Start> _byContents(_Segmenter seg, List<MobiTocEntry> toc) {
  final out = <_Start>[];
  for (final u in seg.units) {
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
    out.add(_Start(u.blockStart, titles.isEmpty ? null : titles.join(': ')));
  }
  if (out.isEmpty) return out;
  if (out.first.block > 0) out.insert(0, _Start(0, mobiFrontMatterTitle));
  return out;
}

/// Page breaks plus headings. With page breaks: every page break, and every
/// heading at or above the most frequent level of the headings that open
/// the page-break sections. Without: every heading at or above the most
/// frequent level of `h1` to `h3`, when there are at least
/// [CompanionTextLimits.txtMinHeadings]. Ties go to the higher level. A
/// boundary heading right after another (not after a page break) joins it
/// ("Part One: Chapter 1"). Null when neither applies.
List<_Start>? _byPageBreaksAndHeadings(_Segmenter seg) {
  final blocks = seg.blocks;
  final breaks = <int>{
    for (final u in seg.units)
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
  final out = <_Start>[];
  if (sorted.isEmpty || sorted.first != 0) out.add(_Start(0, null));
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
          '${prev.title ?? _title(blocks[b - 1].plainText)}: '
          '${_title(blocks[b].plainText)}';
      last = b;
      continue;
    }
    out.add(_Start(b, heading ? _title(blocks[b].plainText) : null));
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
List<_Start>? _byHeuristics(List<TextBlock> blocks) {
  final paras = [
    for (var i = 0; i < blocks.length; i++)
      _BlockParagraph(blocks[i], i == 0 ? 2 : 1),
  ];
  final headings = detectTxtHeadings(paras, <int>{});
  if (headings.length < CompanionTextLimits.txtMinHeadings) return null;
  final out = [for (final h in headings) _Start(h.paragraph, _title(h.title))];
  final first = out.first.block;
  if (first > 0) {
    var words = 0;
    for (var i = 0; i < first; i++) {
      words += paras[i].words;
    }
    if (words >= CompanionTextLimits.txtMinChapterWords) {
      out.insert(0, _Start(0, mobiFrontMatterTitle));
    } else {
      out[0] = _Start(0, out.first.title);
    }
  }
  return out;
}

final class _Book {
  final List<TextChapter> chapters = [];
  final List<MobiChapterFailure> failures = [];
  final List<String> truncated = [];
}

/// The chapters from [starts]: parts past the section limits, anchors made
/// unique in each chapter, internal links pointed at the chapter that holds
/// their anchor (or made plain text when none does).
_Book _assemble(
  _Segmenter seg,
  List<_Start> starts,
  String bookTitle,
  void Function(String) warn,
) {
  final blocks = seg.blocks;
  final book = _Book();
  if (blocks.isEmpty) return book;
  final sorted = <_Start>[];
  for (final s in starts..sort((a, b) => a.block.compareTo(b.block))) {
    if (s.block < 0 || s.block >= blocks.length) continue;
    if (sorted.isNotEmpty && sorted.last.block == s.block) continue;
    sorted.add(s);
  }
  if (sorted.isEmpty || sorted.first.block != 0) {
    sorted.insert(0, _Start(0, null));
  }
  final fallback = _title(bookTitle).isEmpty
      ? CompanionTextLimits.txtFallbackTitle
      : _title(bookTitle);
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
          : _title(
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

  for (final u in seg.units) {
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
  if ((seg.tokensCut || cut) && raw.isNotEmpty) {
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
  if (given != null && _title(given).isNotEmpty) return _title(given);
  for (var i = from; i < to && i < from + 50; i++) {
    final b = blocks[i];
    if (b is HeadingBlock && _title(b.plainText).isNotEmpty) {
      return _title(b.plainText);
    }
  }
  for (var i = from; i < to && i < from + 50; i++) {
    final t = _title(blocks[i].plainText);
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
    TableBlock(:final rows, :final anchorIds) => TableBlock([
      for (final r in rows)
        [for (final c in r) TextTableCell(spans(c.spans), header: c.header)],
    ], anchorIds: anchorIds),
    PreformattedBlock() || HorizontalRuleBlock() || TextImageBlock() => b,
  };

  List<TextBlock> blocks(List<TextBlock> list) => [
    for (final b in list) block(b),
  ];
}
