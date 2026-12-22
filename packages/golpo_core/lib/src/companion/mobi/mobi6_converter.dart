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
/// 3. page breaks plus headings (see [mobiChaptersByPageBreaksAndHeadings]);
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
/// KF8: this converts only the MOBI 6 part. A KF8-only file has none and
/// is [MobiProblem.unsupportedVariant] here; `convertMobiContent` (task
/// 2.24) picks the part to convert and reads KF8 through the skeleton and
/// fragment tables.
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
import 'mobi_chapters.dart';
import 'mobi_container.dart';
import 'mobi_header.dart';
import 'mobi_indx.dart';
import 'mobi_markup.dart';
import 'mobi_result.dart';

/// The version of the MOBI converter (column `converted_version`, design
/// D7): raise it when the output for the same book changes.
///
/// 3: KF8 books convert through the skeleton and fragment tables (task
/// 2.24) instead of being refused, and a combined file converts its KF8
/// part when that converts cleanly.
/// 4: blocks carry alignment, indent and spacing (task 2.25).
/// 5: a block over the per-block limits is split before caching (task
/// 2.27, `normaliseTextDocument`).
const mobiConverterVersion = 5;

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
      MobiTocSource.ncx ||
      MobiTocSource.contentsPage => mobiChaptersByContents(seg.units, toc),
      _ => null,
    };
    var chapterStarts = starts;
    if (chapterStarts == null || chapterStarts.isEmpty) {
      chapterStarts = mobiChaptersByPageBreaksAndHeadings(
        seg.blocks,
        seg.units,
      );
      source = MobiTocSource.pageBreaksAndHeadings;
      if (chapterStarts == null) {
        chapterStarts = mobiChaptersByHeuristics(seg.blocks);
        source = MobiTocSource.headingHeuristics;
      }
      if (chapterStarts == null) {
        chapterStarts = [
          MobiChapterStart(
            0,
            metadata.title ?? CompanionTextLimits.txtFallbackTitle,
          ),
        ];
        source = MobiTocSource.singleChapter;
      }
    }
    final book = assembleMobiChapters(
      seg.blocks,
      seg.units,
      chapterStarts,
      metadata.title ?? CompanionTextLimits.txtFallbackTitle,
      warn,
      textCut: seg.tokensCut,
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
    byTarget.putIfAbsent(l.target, () => mobiTitle(l.title.toString()));
  }
  final targets = byTarget.keys.toList()..sort();
  return [
    for (final t in targets)
      MobiTocEntry(offset: t, title: byTarget[t]!, depth: 0),
  ];
}

// -------------------------------------------------------------- segmenter

/// A chapter boundary candidate at a byte offset: a page break ([toc] null)
/// or contents entry [toc].
final class _Request {
  _Request(this.offset, this.toc);
  final int offset;
  final int? toc;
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
  final List<MobiUnit> units = [];
  final List<String> imagePaths = [];
  bool tokensCut = false;

  int _req = 0;
  int _target = 0;
  late XmlElement _root;
  final List<_Open> _stack = [];
  int _openBlocks = 0;
  int _elements = 0;
  late MobiUnit _unit;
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
    _unit = MobiUnit(offset, blocks.length);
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
