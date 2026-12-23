/// Conversion of an EPUB's content documents to the text model
/// (add-companion-texts task 2.4; design D4, D7): every linear spine
/// document of an [EpubPackage] is converted through [convertXhtml] and
/// becomes one [TextChapter], or several where the table of contents cuts it
/// ([splitEpubChapters], task 2.31), with links resolved through the spine
/// and images referenced by their model paths.
///
/// It reads only the staged files the package names, through the given file
/// system, and never throws for file content. It registers no converter and
/// writes no cache (task 2.10) and extracts no image bytes: the
/// [EpubImageReference]s say which archive file each `img/<name>` is, and
/// `extractEpubImages` (task 2.5) stores them.
library;

import 'dart:convert';

import '../../../library/import/import_file_system.dart';
import '../ingest/epub_archive_guard.dart';
import '../ingest/limits.dart';
import '../ingest/sniff.dart' show TextRefusal;
import '../model/text_links.dart';
import '../model/text_model.dart';
import 'css_subset.dart';
import 'epub_chapter_split.dart';
import 'epub_package.dart';
import 'epub_package_reader.dart' show readStagedEpubFile;
import 'xhtml_converter.dart';
import 'xml_reader.dart';

/// The version of the EPUB converter (column `converted_version`, design
/// D7): raise it when the output for the same book changes.
///
/// 2: the CSS subset (task 2.23) styles the text and omits hidden content.
/// 3: blocks carry alignment, indent and spacing (task 2.25).
/// 4: a block over the per-block limits is split before caching (task
/// 2.27, `normaliseTextDocument`).
/// 5: chapters follow the table of contents: a document is cut at the
/// entries that target fragments inside it, and a document without an entry
/// or a heading joins the chapter before it (task 2.31,
/// `splitEpubChapters`).
const epubConverterVersion = 5;

/// One image the chapters reference: the model [path] (`img/<name>`) and
/// the staged [archivePath] it comes from.
final class EpubImageReference {
  const EpubImageReference({
    required this.path,
    required this.archivePath,
    required this.mediaType,
    required this.manifestId,
  });

  final String path;
  final String archivePath;
  final String mediaType;
  final String manifestId;

  @override
  String toString() => 'EpubImageReference($path <- $archivePath)';
}

/// Why one chapter could not be converted.
enum EpubChapterProblem {
  /// Over [CompanionTextLimits.maxXhtmlDocumentBytes] or the element limit.
  tooLarge,

  /// Nested deeper than [CompanionTextLimits.maxXhtmlDepth].
  tooDeep,

  /// Not even the tolerant parse could read it.
  malformed,

  /// The file could not be read.
  unreadable,
}

/// A chapter left empty because its document could not be converted; the
/// rest of the book still converts.
final class EpubChapterFailure {
  const EpubChapterFailure({
    required this.chapterId,
    required this.path,
    required this.problem,
    required this.detail,
  });

  final String chapterId;
  final String path;
  final EpubChapterProblem problem;

  /// English, for logs.
  final String detail;

  @override
  String toString() => 'EpubChapterFailure($chapterId: ${problem.name})';
}

/// What content conversion decided.
sealed class EpubContentResult {
  const EpubContentResult();
}

/// The chapters were converted (some may have failed on their own).
final class EpubContentConverted extends EpubContentResult {
  const EpubContentConverted({
    required this.chapters,
    required this.failures,
    required this.truncatedChapterIds,
    required this.images,
    required this.warnings,
    this.brokenLinkCount = 0,
  });

  /// The chapters in reading order: one per linear spine document with the
  /// ids and titles of [EpubPackage.chapters], then cut and joined along the
  /// table of contents by [splitEpubChapters]. A failed chapter has no
  /// blocks.
  final List<TextChapter> chapters;

  final List<EpubChapterFailure> failures;

  /// Chapters a limit cut short.
  final List<String> truncatedChapterIds;

  /// The images the chapters reference, in first-use order.
  final List<EpubImageReference> images;

  /// Non-fatal findings, English, for logs.
  final List<String> warnings;

  /// Internal links and note references that pointed at a missing target
  /// and became plain text (task 2.6).
  final int brokenLinkCount;

  /// The chapter list with each chapter's block count.
  List<TextChapterRef> get chapterRefs => [
    for (final c in chapters)
      TextChapterRef(id: c.id, title: c.title, blockCount: c.blocks.length),
  ];

  /// The converted text of [package].
  TextDocument document(EpubPackage package) => TextDocument(
    converterVersion: epubConverterVersion,
    title: package.title,
    language: package.language,
    chapters: chapters,
  );
}

/// The book was refused: a content document declares a DOCTYPE with an
/// internal subset, as the package reader refuses one in the package.
final class EpubContentRefused extends EpubContentResult {
  const EpubContentRefused(this.problem, this.detail);

  final EpubPackageProblem problem;

  /// English, for logs.
  final String detail;

  TextRefusal get reason => problem.refusal;

  @override
  String toString() => 'EpubContentRefused(${problem.name}: $detail)';
}

/// The model image path of each image manifest item of [package] that the
/// converter may reference: `img/` plus the manifest id made safe, an
/// extension for the media type, unique in the book. Deterministic: it
/// depends only on the manifest order.
Map<String, EpubImageReference> epubImagePaths(EpubPackage package) {
  final out = <String, EpubImageReference>{};
  final used = <String>{};
  for (final item in package.manifest) {
    final path = item.path;
    if (path == null || out.containsKey(path)) continue;
    if (!isConvertibleEpubImageType(item.mediaType)) continue;
    // The stored format (task 2.5): JPEG stays JPEG; PNG, GIF and WebP are
    // all stored as PNG.
    final ext = switch (item.mediaType.toLowerCase()) {
      'image/jpeg' || 'image/jpg' => 'jpg',
      _ => 'png',
    };
    var base = item.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    if (base.length > 48) base = base.substring(0, 48);
    if (!RegExp('^[A-Za-z0-9]').hasMatch(base)) base = 'i$base';
    var name = '$base.$ext';
    for (var n = 2; !used.add(name); n++) {
      name = '$base-$n.$ext';
    }
    out[path] = EpubImageReference(
      path: 'img/$name',
      archivePath: path,
      mediaType: item.mediaType.toLowerCase(),
      manifestId: item.id,
    );
  }
  return out;
}

/// Converts every linear spine document of [package]. Never throws for file
/// content. [isCancelled] is polled between chapters (a cancelled run returns
/// the chapters so far, to be discarded); [onProgress] gets the share of
/// chapters done.
Future<EpubContentResult> convertEpubContent({
  required ImportFileSystem fileSystem,
  required EpubArchiveStaged staged,
  required EpubPackage package,
  bool Function()? isCancelled,
  void Function(double fraction)? onProgress,
}) async {
  final files = {for (final f in staged.files) f.name: f};
  final images = epubImagePaths(package);
  final context = (
    chapterIdOfPath: <String, String>{
      for (final d in package.spine)
        if (d.linear) d.path: d.chapterId,
    },
    imageOfPath: {for (final e in images.entries) e.key: e.value.path},
  );
  final chapters = <TextChapter>[];
  final failures = <EpubChapterFailure>[];
  final sheets = <String, String>{};
  final truncated = <String>[];
  final usedImages = <String>[];
  final warnings = <String>[];
  void warn(String message) {
    if (warnings.length < CompanionTextLimits.maxEpubWarnings) {
      warnings.add(message);
    }
  }

  // The book's local style sheets, read up to the per-book byte limit; the
  // converter never reads any other file for CSS and fetches nothing.
  var cssBytes = 0;
  for (final item in package.manifest) {
    final path = item.path;
    if (path == null ||
        item.mediaType.toLowerCase() != 'text/css' ||
        sheets.containsKey(path)) {
      continue;
    }
    final file = files[path];
    if (file == null) continue;
    try {
      final bytes = await readStagedEpubFile(
        fileSystem,
        file,
        CompanionTextLimits.maxStylesheetBytes,
      );
      if (bytes == null) {
        warn('$path: style sheet over the size limit; ignored');
        continue;
      }
      cssBytes += bytes.length;
      if (cssBytes > CompanionTextLimits.maxCssBytesPerBook) {
        warn('too much CSS in the book; the remaining sheets are ignored');
        break;
      }
      sheets[path] = utf8.decode(bytes, allowMalformed: true);
    } on Object {
      continue;
    }
  }
  final styles = CssBook(readSheet: (path) => sheets[path]);

  final linearCount = package.spine.where((d) => d.linear).length;
  for (final doc in package.spine) {
    if (!doc.linear) continue;
    // Cancelled between chapters: the caller discards whatever is returned.
    if (isCancelled?.call() ?? false) break;
    onProgress?.call(linearCount == 0 ? 1 : chapters.length / linearCount);
    void fail(EpubChapterProblem problem, String detail) {
      failures.add(
        EpubChapterFailure(
          chapterId: doc.chapterId,
          path: doc.path,
          problem: problem,
          detail: detail,
        ),
      );
      warn('${doc.path}: chapter not converted (${problem.name}): $detail');
      chapters.add(
        TextChapter(id: doc.chapterId, title: doc.title, blocks: const []),
      );
    }

    final file = files[doc.path];
    if (file == null) {
      fail(EpubChapterProblem.unreadable, 'not in the archive');
      continue;
    }
    final String source;
    try {
      final bytes = await readStagedEpubFile(
        fileSystem,
        file,
        CompanionTextLimits.maxXhtmlDocumentBytes,
      );
      if (bytes == null) {
        fail(EpubChapterProblem.tooLarge, 'over the document size limit');
        continue;
      }
      final decoded = decodeXmlBytes(bytes);
      if (decoded.warning != null) warn('${doc.path}: ${decoded.warning}');
      source = decoded.text;
    } on ImportIoException catch (e) {
      fail(EpubChapterProblem.unreadable, e.message);
      continue;
    } on Object catch (e) {
      fail(EpubChapterProblem.unreadable, '$e');
      continue;
    }
    try {
      final result = convertXhtml(
        source,
        XhtmlDocumentContext(
          path: doc.path,
          chapterId: doc.chapterId,
          chapterIdOfPath: context.chapterIdOfPath,
          imageOfPath: context.imageOfPath,
          styles: styles,
        ),
      );
      result.warnings.forEach(warn);
      if (result.truncated) truncated.add(doc.chapterId);
      for (final p in result.imagePaths) {
        if (!usedImages.contains(p)) usedImages.add(p);
      }
      chapters.add(
        TextChapter(id: doc.chapterId, title: doc.title, blocks: result.blocks),
      );
    } on XmlException catch (e) {
      switch (e.problem) {
        case XmlProblem.dtd:
          return EpubContentRefused(
            EpubPackageProblem.xmlDeclarations,
            '${doc.path}: ${e.message}',
          );
        case XmlProblem.tooLarge:
          fail(EpubChapterProblem.tooLarge, e.message);
        case XmlProblem.tooDeep:
          fail(EpubChapterProblem.tooDeep, e.message);
        case XmlProblem.malformed:
          fail(EpubChapterProblem.malformed, e.message);
      }
    }
  }
  styles.warnings.forEach(warn);
  final split = splitEpubChapters(
    package,
    chapters,
    failed: {for (final f in failures) f.chapterId},
  );
  final links = resolveBookLinks(split);
  final linkWarning = links.warning;
  if (linkWarning != null) warn(linkWarning);
  return EpubContentConverted(
    brokenLinkCount: links.brokenLinks + links.brokenNotes,
    chapters: List.unmodifiable(links.chapters),
    failures: List.unmodifiable(failures),
    truncatedChapterIds: List.unmodifiable(truncated),
    images: List.unmodifiable([for (final p in usedImages) images[p]!]),
    warnings: List.unmodifiable(warnings),
  );
}
