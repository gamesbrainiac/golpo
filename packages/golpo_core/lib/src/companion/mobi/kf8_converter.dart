/// KF8 to the internal text model (add-companion-texts task 2.24, design D5
/// "KF8 content is read via the skeleton/fragment tables into XHTML and then
/// passed through the EPUB converter"; spec "MOBI rendering").
///
/// The KF8 text is split into flows ([parseKf8Fdst]), its parts are
/// reassembled from the skeleton and fragment tables ([assembleKf8Text]),
/// and each part is parsed ([parseXml], or [parseXmlRecovering] when it is
/// not well-formed) and converted by [convertXhtmlTree] against the same
/// [XhtmlDocumentContext] the EPUB path uses: ONE allowlist decides what the
/// model can carry for EPUB, MOBI 6 and KF8. Before conversion the tree's
/// `kindle:` references are rewritten into that vocabulary:
/// * `kindle:pos:fid:F:off:O` becomes a link to an anchor placed, before
///   parsing, at that position of its part ([injectKf8Anchors]): the link
///   lands on the block holding the position, in whatever chapter that is;
/// * `kindle:flow:N?mime=text/css` on a `link` becomes a local style sheet
///   for [CssBook] (flow N; never fetched; a flow over
///   [CompanionTextLimits.maxStylesheetBytes] is ignored);
/// * `kindle:embed:N` becomes a reference to image record N of the book, as
///   MOBI 6's `recindex` does (records are only referenced; extraction is
///   the image stage's);
/// * any other `kindle:` reference is removed, so its link is plain text;
///   `aid` attributes are removed (they never reach the model anyway).
///
/// Chapters come from the KF8 NCX index (the same INDX reader as MOBI 6),
/// then the guide's contents page, then part boundaries (as MOBI 6's page
/// breaks) plus headings, then the TXT heuristics, then one chapter, with
/// MOBI 6's "Front matter" and flattening rules ([assembleMobiChapters]),
/// so chapter lists look alike across the formats; [resolveBookLinks] runs
/// last.
///
/// Never throws for file content: every outcome is a [MobiContentResult].
library;

import 'dart:typed_data';

import '../epub/css_subset.dart' show CssBook;
import '../epub/xhtml_converter.dart';
import '../epub/xml_reader.dart';
import '../ingest/limits.dart';
import '../model/text_links.dart';
import '../model/text_model.dart';
import 'kf8_reader.dart';
import 'mobi6_converter.dart';
import 'mobi_chapters.dart';
import 'mobi_container.dart';
import 'mobi_indx.dart';
import 'mobi_result.dart';

/// Converts the book in [container]: the KF8 part of a KF8-only file; in a
/// combined file the KF8 part when it converts cleanly (no part failed),
/// else the MOBI 6 part, with a warning that says why; otherwise the MOBI 6
/// (or PalmDOC) part. DRM was refused when the container was opened.
/// [isCancelled] is polled between units. Never throws.
Future<MobiContentResult> convertMobiContent(
  MobiContainer container, {
  bool Function()? isCancelled,
}) async {
  if (container.kf8 == null) {
    return convertMobi6Content(container, isCancelled: isCancelled);
  }
  final kf8 = await convertKf8Content(container, isCancelled: isCancelled);
  if (container.mobi6 == null || (isCancelled?.call() ?? false)) return kf8;
  final String why;
  switch (kf8) {
    case MobiContentConverted(:final failures, :final chapters)
        when failures.isEmpty && chapters.isNotEmpty:
      return _withWarning(kf8, 'a combined file: its KF8 part was converted');
    case MobiContentConverted(:final failures):
      why = failures.isEmpty
          ? 'it has no readable content'
          : '${failures.length} of its parts failed';
    case MobiContentRefused(:final problem, :final detail):
      why = '${problem.name}: $detail';
  }
  final mobi6 = await convertMobi6Content(container, isCancelled: isCancelled);
  return switch (mobi6) {
    MobiContentConverted() => _withWarning(
      mobi6,
      'the KF8 part was not used ($why)',
    ),
    MobiContentRefused() => kf8 is MobiContentConverted ? kf8 : mobi6,
  };
}

MobiContentConverted _withWarning(MobiContentConverted d, String warning) =>
    MobiContentConverted(
      chapters: d.chapters,
      failures: d.failures,
      truncatedChapterIds: d.truncatedChapterIds,
      images: d.images,
      warnings: List.unmodifiable([
        ...d.warnings.take(CompanionTextLimits.maxMobiWarnings - 1),
        warning,
      ]),
      tocSource: d.tocSource,
      title: d.title,
      language: d.language,
    );

/// Converts the KF8 part of [container]; [MobiProblem.unsupportedVariant]
/// when it has none. Never throws.
Future<MobiContentResult> convertKf8Content(
  MobiContainer container, {
  bool Function()? isCancelled,
}) async {
  try {
    final part = container.kf8;
    if (part == null) {
      return const MobiContentRefused(
        MobiProblem.unsupportedVariant,
        'the file has no KF8 part',
      );
    }
    return await _Kf8Conversion(
      container,
      part,
      isCancelled ?? () => false,
    ).run();
  } on MobiError catch (e) {
    return MobiContentRefused(e.problem, e.detail);
  } on Object catch (e) {
    return MobiContentRefused(MobiProblem.corrupt, 'unexpected: $e');
  }
}

/// The chapter id each part converts under before the chapters exist, and
/// the archive path its links name it by.
String _partChapter(int k) => 'kf8p$k';
String _partPath(int k) => 'part$k.html';
String _flowPath(int n) => 'kf8-flow-$n.css';
String _embedPath(int n) => 'recindex/$n';
String _posAnchor(int position) => 'kf8pos-$position';

/// The anchor id [id] of part [k] gets in the book (ids are unique per part
/// in the markup, not across parts).
String _bookAnchor(int k, String id) {
  final s = 'p$k.$id';
  return s.length <= 128 ? s : epubAnchorId(s)!;
}

T _ok<T>(MobiResult<T> r) => switch (r) {
  MobiOk(:final value) => value,
  MobiFailure(:final problem, :final detail) => throw MobiError(
    problem,
    detail,
  ),
};

final class _Kf8Conversion {
  _Kf8Conversion(this.container, this.part, this.cancelled);

  final MobiContainer container;
  final MobiPart part;
  final bool Function() cancelled;

  final List<String> warnings = [];

  void warn(String m) {
    if (warnings.length < CompanionTextLimits.maxMobiWarnings) warnings.add(m);
  }

  MobiContentConverted _empty(MobiTocSource source) => MobiContentConverted(
    chapters: const [],
    failures: const [],
    truncatedChapterIds: const [],
    images: const [],
    warnings: List.unmodifiable(warnings),
    tocSource: source,
    title: part.metadata.title,
    language: part.metadata.language,
  );

  Future<MobiIndex> _index(int? record, int maxEntries, String what) async {
    final r = await readMobiIndex(
      container,
      part,
      record,
      maxEntries: maxEntries,
    );
    return switch (r) {
      MobiOk(:final value) => value,
      MobiFailure(:final problem, :final detail) => throw MobiError(
        problem,
        'the $what index: $detail',
      ),
    };
  }

  Future<MobiContentResult> run() async {
    final text = _ok(await part.readText());
    final raw = text.bytes;
    final encoding = text.encoding;

    // Flows.
    final fdst = part.fdstRecord;
    List<Kf8Flow> flows;
    if (fdst == null || (part.header.fdstCount ?? 0) <= 1) {
      flows = [Kf8Flow(0, raw.length)];
    } else {
      flows = _ok(
        parseKf8Fdst(_ok(await container.readRecord(fdst)), raw.length),
      );
    }
    final flow0 = Uint8List.sublistView(raw, flows[0].start, flows[0].end);

    // Parts.
    final skeletons = part.skeletonRecord == null
        ? const <Kf8Skeleton>[]
        : _ok(
            kf8SkeletonTable(
              await _index(
                part.skeletonRecord,
                CompanionTextLimits.maxKf8Parts,
                'skeleton',
              ),
            ),
          );
    final fragments = part.fragmentRecord == null
        ? const <Kf8Fragment>[]
        : _ok(
            kf8FragmentTable(
              await _index(
                part.fragmentRecord,
                CompanionTextLimits.maxKf8Fragments,
                'fragment',
              ),
            ),
          );
    final book = _ok(assembleKf8Text(flow0, skeletons, fragments));
    if (cancelled()) return _empty(MobiTocSource.singleChapter);

    // The NCX index and the guide's contents page.
    final toc = <_TocTarget>[];
    final ncx = await readMobiIndex(
      container,
      part,
      part.ncxRecord,
      maxEntries: CompanionTextLimits.maxMobiTocEntries,
    );
    switch (ncx) {
      case MobiOk(:final value):
        for (final e in kf8TocEntries(value)) {
          final at = e.fragment != null
              ? book.locateFragment(e.fragment!, e.offset)
              : book.locate(e.offset);
          if (at != null) toc.add(_TocTarget(at, e.title, e.depth));
        }
      case MobiFailure(:final problem, :final detail):
        warn('the NCX index was not read (${problem.name}: $detail)');
    }
    Kf8Location? contents;
    final guide = await readMobiIndex(
      container,
      part,
      part.guideRecord,
      maxEntries: CompanionTextLimits.maxMobiTocEntries,
    );
    switch (guide) {
      case MobiOk(:final value):
        for (final e in value.entries) {
          if (e.name.trim().toLowerCase() != 'toc') continue;
          final fid = e.tags[6];
          if (fid != null && fid.length >= 2) {
            contents = book.locateFragment(fid[0], fid[1]);
          }
          break;
        }
      case MobiFailure(:final problem, :final detail):
        warn('the guide index was not read (${problem.name}: $detail)');
    }

    // What the markup refers to: link targets, style sheets, images.
    final anchorsOf = <int, List<(int, String)>>{};
    final placed = <int>{};
    void target(Kf8Location at) {
      if (placed.length >= CompanionTextLimits.maxMobiLinkTargets) return;
      if (!placed.add(at.position)) return;
      (anchorsOf[at.part] ??= []).add((at.offset, _posAnchor(at.position)));
    }

    for (final t in toc) {
      target(t.at);
    }
    final flowsUsed = <int>{};
    final embeds = <int>{};
    for (final p in book.parts) {
      for (final link in scanKindleLinks(
        p.bytes,
        CompanionTextLimits.maxMobiLinkTargets,
      )) {
        switch (link) {
          case KindlePosition(:final fragment, :final offset):
            final at = book.locateFragment(fragment, offset);
            if (at != null) target(at);
          case KindleFlow(:final flow, :final mediaType):
            if (mediaType == 'text/css') flowsUsed.add(flow);
          case KindleEmbed(:final resource):
            if (embeds.length < CompanionTextLimits.maxMobiImageReferences) {
              embeds.add(resource);
            }
        }
      }
    }
    final sheets = <String, String>{};
    for (final n in flowsUsed.toList()..sort()) {
      if (n < 1 || n >= flows.length) {
        warn('style sheet flow $n does not exist; ignored');
        continue;
      }
      final f = flows[n];
      if (f.length > CompanionTextLimits.maxStylesheetBytes) {
        warn('style sheet flow $n over the size limit; ignored');
        continue;
      }
      sheets[_flowPath(n)] = encoding.decode(
        Uint8List.sublistView(raw, f.start, f.end),
      );
    }
    final imageOfPath = <String, String>{};
    final imageRefs = <String, MobiImageReference>{};
    for (final n in embeds.toList()..sort()) {
      final r = await container.readImage(n - 1);
      if (r case MobiOk(value: final MobiImage image)) {
        final ext = switch (image.type) {
          MobiImageType.jpeg => 'jpg',
          MobiImageType.png => 'png',
          MobiImageType.gif => 'gif',
        };
        final path = 'img/mobi-${n.toString().padLeft(5, '0')}.$ext';
        imageOfPath[_embedPath(n)] = path;
        imageRefs[path] = MobiImageReference(
          path: path,
          number: image.number,
          recordIndex: image.recordIndex,
          mediaType: image.type.mediaType,
        );
      } else {
        warn('image kindle:embed:$n is not a readable image; dropped');
      }
    }
    if (cancelled()) return _empty(MobiTocSource.singleChapter);

    // Each part through the one converter.
    final styles = CssBook(readSheet: (path) => sheets[path]);
    final chapterIdOfPath = {
      for (final p in book.parts) _partPath(p.number): _partChapter(p.number),
    };
    final rewriter = _Rewriter(book, imageOfPath);
    final blocks = <TextBlock>[];
    final partRanges = <(int from, int to, bool truncated, String? failure)>[];
    final imagePaths = <String>[];
    for (final p in book.parts) {
      if (cancelled()) return _empty(MobiTocSource.singleChapter);
      final from = blocks.length;
      final bytes = injectKf8Anchors(p.bytes, anchorsOf[p.number] ?? const []);
      try {
        if (bytes.length > CompanionTextLimits.maxXhtmlDocumentBytes) {
          throw const XmlException(
            XmlProblem.tooLarge,
            'over the document size limit',
          );
        }
        final source = encoding.decode(bytes);
        XmlElement root;
        var repairs = 0;
        try {
          root = parseXml(source, limits: XmlLimits.xhtml);
        } on XmlException catch (e) {
          if (e.problem != XmlProblem.malformed) rethrow;
          final recovered = parseXmlRecovering(source);
          root = recovered.root;
          repairs = recovered.repairs;
          warn(
            'part ${p.number}: not well-formed XML (${e.message}); '
            'read tolerantly with $repairs repairs',
          );
        }
        final r = convertXhtmlTree(
          rewriter.element(root),
          XhtmlDocumentContext(
            path: _partPath(p.number),
            chapterId: _partChapter(p.number),
            chapterIdOfPath: chapterIdOfPath,
            imageOfPath: imageOfPath,
            styles: styles,
          ),
          repairs: repairs,
        );
        r.warnings.forEach(warn);
        final namer = _AnchorNamer(p.number);
        blocks.addAll([for (final b in r.blocks) namer.block(b)]);
        for (final i in r.imagePaths) {
          final path = imageOfPath[i];
          if (path != null && !imagePaths.contains(path)) imagePaths.add(path);
        }
        partRanges.add((from, blocks.length, r.truncated, null));
      } on XmlException catch (e) {
        warn(
          'part ${p.number}: not converted (${e.problem.name}): '
          '${e.message}',
        );
        partRanges.add((from, from, false, '${e.problem.name}: ${e.message}'));
      }
    }
    styles.warnings.forEach(warn);

    // Where each anchor landed.
    final anchorBlock = <String, int>{};
    for (var i = 0; i < blocks.length; i++) {
      for (final a in _allAnchors(blocks[i])) {
        anchorBlock.putIfAbsent(a, () => i);
      }
    }
    int? landing(Kf8Location at) {
      final hit = anchorBlock[_bookAnchor(at.part, _posAnchor(at.position))];
      if (hit != null) return hit;
      for (var k = at.part; k < partRanges.length; k++) {
        if (partRanges[k].$2 > partRanges[k].$1) return partRanges[k].$1;
      }
      return null;
    }

    // The table of contents, in order of preference.
    var source = MobiTocSource.singleChapter;
    final entries = <MobiTocEntry>[];
    final entryBlocks = <int>[];
    for (final t in toc) {
      final b = landing(t.at);
      if (b == null) continue;
      entries.add(MobiTocEntry(offset: b, title: t.title, depth: t.depth));
      entryBlocks.add(b);
    }
    if (entries.isNotEmpty) {
      source = MobiTocSource.ncx;
    } else if (contents != null && contents.part < partRanges.length) {
      final (from, to, _, _) = partRanges[contents.part];
      final byTarget = <int, String>{};
      for (var i = from; i < to; i++) {
        for (final (t, title) in _links(blocks[i])) {
          final b = t.anchorId == null ? null : anchorBlock[t.anchorId!];
          if (b == null || (b >= from && b < to)) continue;
          if (byTarget.length >= CompanionTextLimits.maxMobiTocEntries) break;
          byTarget.putIfAbsent(b, () => mobiTitle(title));
        }
      }
      for (final b in byTarget.keys.toList()..sort()) {
        entries.add(MobiTocEntry(offset: b, title: byTarget[b]!, depth: 0));
        entryBlocks.add(b);
      }
      if (entries.isNotEmpty) source = MobiTocSource.contentsPage;
    }

    // Units: each part, split where a contents entry lands.
    final lands = <int, List<int>>{};
    for (var i = 0; i < entryBlocks.length; i++) {
      (lands[entryBlocks[i]] ??= []).add(i);
    }
    final units = <MobiUnit>[];
    for (var k = 0; k < partRanges.length; k++) {
      final (from, to, truncated, failure) = partRanges[k];
      final offset = book.parts[k].start;
      if (from == to) {
        units.add(MobiUnit(offset, from)..failure = failure);
        continue;
      }
      final cuts = [
        from,
        for (final b in lands.keys.toList()..sort())
          if (b > from && b < to) b,
      ];
      for (var c = 0; c < cuts.length; c++) {
        final end = c + 1 < cuts.length ? cuts[c + 1] : to;
        units.add(
          MobiUnit(offset, cuts[c])
            ..blockCount = end - cuts[c]
            ..pageBreak = c == 0 && k > 0
            ..truncated = c == 0 && truncated
            ..toc.addAll(lands[cuts[c]] ?? const []),
        );
      }
    }

    final title = part.metadata.title ?? CompanionTextLimits.txtFallbackTitle;
    List<MobiChapterStart>? starts = switch (source) {
      MobiTocSource.ncx ||
      MobiTocSource.contentsPage => mobiChaptersByContents(units, entries),
      _ => null,
    };
    if (starts == null || starts.isEmpty) {
      starts = mobiChaptersByPageBreaksAndHeadings(blocks, units);
      source = MobiTocSource.pageBreaksAndHeadings;
      if (starts == null) {
        starts = mobiChaptersByHeuristics(blocks);
        source = MobiTocSource.headingHeuristics;
      }
      if (starts == null) {
        starts = [MobiChapterStart(0, title)];
        source = MobiTocSource.singleChapter;
      }
    }
    final assembled = assembleMobiChapters(
      blocks,
      units,
      starts,
      title,
      warn,
      textCut: false,
    );
    final links = resolveBookLinks(assembled.chapters);
    final linkWarning = links.warning;
    if (linkWarning != null) warn(linkWarning);
    final used = <String>{};
    for (final c in links.chapters) {
      used.addAll(_imagesOf(c.blocks));
    }
    return MobiContentConverted(
      chapters: List.unmodifiable(links.chapters),
      failures: List.unmodifiable(assembled.failures),
      truncatedChapterIds: List.unmodifiable(assembled.truncated),
      images: List.unmodifiable([
        for (final p in imagePaths)
          if (used.contains(p)) imageRefs[p]!,
      ]),
      warnings: List.unmodifiable(warnings),
      tocSource: source,
      title: part.metadata.title,
      language: part.metadata.language,
    );
  }
}

/// A contents entry located in the parts.
final class _TocTarget {
  _TocTarget(this.at, this.title, this.depth);
  final Kf8Location at;
  final String title;
  final int depth;
}

/// Every anchor of [b], nested blocks included.
Iterable<String> _allAnchors(TextBlock b) sync* {
  yield* b.anchorIds;
  switch (b) {
    case BlockQuoteBlock(:final blocks):
      for (final c in blocks) {
        yield* _allAnchors(c);
      }
    case ListBlock(:final items):
      for (final i in items) {
        for (final c in i.blocks) {
          yield* _allAnchors(c);
        }
      }
    default:
      break;
  }
}

Iterable<String> _imagesOf(List<TextBlock> blocks) sync* {
  for (final b in blocks) {
    switch (b) {
      case TextImageBlock(:final path):
        yield path;
      case BlockQuoteBlock(:final blocks):
        yield* _imagesOf(blocks);
      case ListBlock(:final items):
        for (final i in items) {
          yield* _imagesOf(i.blocks);
        }
      default:
        break;
    }
  }
}

/// The internal links of [b] in order, with their text.
Iterable<(InternalLinkTarget, String)> _links(TextBlock b) sync* {
  Iterable<(InternalLinkTarget, String)> spans(List<TextSpanNode> list) sync* {
    for (final s in list) {
      switch (s) {
        case LinkSpan(:final target, :final children):
          if (target is InternalLinkTarget) {
            yield (target, s.plainText);
          } else {
            yield* spans(children);
          }
        case StyledSpan(:final children):
          yield* spans(children);
        default:
          break;
      }
    }
  }

  switch (b) {
    case ParagraphBlock(spans: final list) || HeadingBlock(spans: final list):
      yield* spans(list);
    case BlockQuoteBlock(:final blocks):
      for (final c in blocks) {
        yield* _links(c);
      }
    case ListBlock(:final items):
      for (final i in items) {
        for (final c in i.blocks) {
          yield* _links(c);
        }
      }
    case TableBlock(:final rows):
      for (final r in rows) {
        for (final c in r) {
          yield* spans(c.spans);
        }
      }
    default:
      break;
  }
}

/// Rewrites a parsed part: `kindle:` references into the converter's
/// vocabulary, `aid` attributes removed.
final class _Rewriter {
  _Rewriter(this.book, this.imageOfPath);

  final Kf8Text book;
  final Map<String, String> imageOfPath;

  XmlElement element(XmlElement e) {
    final attributes = <String, String>{};
    for (final a in e.attributes.entries) {
      final colon = a.key.indexOf(':');
      final local = (colon < 0 ? a.key : a.key.substring(colon + 1))
          .toLowerCase();
      if (local == 'aid') continue;
      if ((local == 'href' || local == 'src') &&
          a.value.trimLeft().toLowerCase().startsWith('kindle:')) {
        final v = _kindle(e.name.toLowerCase(), a.value);
        if (v != null) attributes[a.key] = v;
        continue;
      }
      attributes[a.key] = a.value;
    }
    final out = XmlElement(e.name, attributes, e.qualifiedName);
    for (final c in e.children) {
      out.children.add(c is XmlElement ? element(c) : c);
    }
    return out;
  }

  /// The local reference for a `kindle:` [value] on element [name], or null
  /// to remove it.
  String? _kindle(String name, String value) {
    switch (parseKindleLink(value)) {
      case KindlePosition(:final fragment, :final offset):
        final at = book.locateFragment(fragment, offset);
        if (at == null) return null;
        return '${_partPath(at.part)}#${_posAnchor(at.position)}';
      case KindleFlow(:final flow, :final mediaType):
        return name == 'link' && mediaType == 'text/css'
            ? _flowPath(flow)
            : null;
      case KindleEmbed(:final resource):
        final path = _embedPath(resource);
        return (name == 'img' || name == 'image') &&
                imageOfPath.containsKey(path)
            ? path
            : null;
      case null:
        return null;
    }
  }
}

/// Gives the anchors of part [part] their book-wide names, in blocks and
/// in the links that point at them.
final class _AnchorNamer {
  _AnchorNamer(this.part);

  final int part;

  static final RegExp _partChapterId = RegExp(r'^kf8p(\d{1,6})$');

  InternalLinkTarget _target(InternalLinkTarget t) {
    final anchor = t.anchorId;
    if (anchor == null) return t;
    final m = _partChapterId.firstMatch(t.chapterId);
    final k = m == null ? part : int.parse(m[1]!);
    return InternalLinkTarget(t.chapterId, _bookAnchor(k, anchor));
  }

  List<String> _anchors(List<String> ids) => [
    for (final a in ids) _bookAnchor(part, a),
  ];

  List<TextSpanNode> spans(List<TextSpanNode> list) => [
    for (final s in list)
      switch (s) {
        StyledSpan(:final style, :final children) => StyledSpan(
          style,
          spans(children),
        ),
        LinkSpan(:final target, :final children) => LinkSpan(
          target is InternalLinkTarget ? _target(target) : target,
          spans(children),
        ),
        NoteReferenceSpan(:final target, :final children) => NoteReferenceSpan(
          _target(target),
          spans(children),
        ),
        _ => s,
      },
  ];

  TextBlock block(TextBlock b) => switch (b) {
    ParagraphBlock(:final spans, :final anchorIds) => ParagraphBlock(
      this.spans(spans),
      anchorIds: _anchors(anchorIds),
      layout: b.layout,
    ),
    HeadingBlock(:final level, :final spans, :final anchorIds) => HeadingBlock(
      level,
      this.spans(spans),
      anchorIds: _anchors(anchorIds),
      layout: b.layout,
    ),
    BlockQuoteBlock(:final blocks, :final anchorIds) => BlockQuoteBlock(
      [for (final c in blocks) block(c)],
      anchorIds: _anchors(anchorIds),
      layout: b.layout,
    ),
    ListBlock(:final ordered, :final items, :final start, :final anchorIds) =>
      ListBlock(
        ordered: ordered,
        start: start,
        items: [
          for (final i in items)
            TextListItem([for (final c in i.blocks) block(c)]),
        ],
        anchorIds: _anchors(anchorIds),
        layout: b.layout,
      ),
    TableBlock(:final rows, :final anchorIds) => TableBlock(
      [
        for (final r in rows)
          [for (final c in r) TextTableCell(spans(c.spans), header: c.header)],
      ],
      anchorIds: _anchors(anchorIds),
      layout: b.layout,
    ),
    _ =>
      b.anchorIds.isEmpty ? b : textBlockWithAnchors(b, _anchors(b.anchorIds)),
  };
}
