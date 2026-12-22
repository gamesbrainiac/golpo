/// The [TextConverter] for EPUB (add-companion-texts task 2.10): reads the
/// package, converts the content documents, extracts the images, resolves
/// the links again and writes the per-chapter cache.
///
/// Progress: package 0 to 0.05, chapters to 0.55, images to 0.9, cache to
/// 0.99. Cancellation is polled between chapters and between images.
library;

import '../../../library/import/import_file_system.dart';
import '../ingest/converted_book.dart';
import '../ingest/epub_archive_guard.dart' show EpubArchiveStaged;
import '../ingest/limits.dart';
import '../ingest/sniff.dart' show TextRefusal;
import '../ingest/text_converter.dart';
import '../model/text_model.dart' show TextDocument;
import 'epub_content_converter.dart';
import 'epub_image_extractor.dart';
import 'epub_package.dart';
import 'epub_package_reader.dart';

/// Converts the staged EPUB of a request.
final class EpubTextConverter implements TextConverter {
  const EpubTextConverter();

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    final EpubArchiveStaged? staged = request.epub;
    if (staged == null) {
      return const TextConversionRefused(
        TextRefusal.corrupt,
        'no staged EPUB archive',
      );
    }
    onProgress?.call(0);
    final read = await readEpubPackage(fileSystem: fileSystem, staged: staged);
    final EpubPackage package;
    switch (read) {
      case EpubPackageRead(package: final p):
        package = p;
      case EpubPackageRefused(:final problem, :final detail):
        return TextConversionRefused(problem.refusal, detail);
    }
    if (isCancelled()) return _cancelled();
    onProgress?.call(0.05);
    final content = await convertEpubContent(
      fileSystem: fileSystem,
      staged: staged,
      package: package,
      isCancelled: isCancelled,
      onProgress: (f) => onProgress?.call(0.05 + f * 0.5),
    );
    if (isCancelled()) return _cancelled();
    final EpubContentConverted converted;
    switch (content) {
      case EpubContentConverted():
        converted = content;
      case EpubContentRefused(:final reason, :final detail):
        return TextConversionRefused(reason, detail);
    }
    onProgress?.call(0.55);
    final extraction = await extractEpubImages(
      fileSystem: fileSystem,
      staged: staged,
      images: converted.images,
      cacheDirectory: request.cacheDirectory,
      isCancelled: isCancelled,
      onProgress: (f) => onProgress?.call(0.55 + f * 0.35),
    );
    if (extraction.cancelled || isCancelled()) return _cancelled();
    onProgress?.call(0.9);
    final settled = settleImagesAndLinks(converted.chapters, extraction);
    final document = TextDocument(
      converterVersion: epubConverterVersion,
      title: package.title,
      language: package.language,
      chapters: settled.chapters,
    );
    final result = await writeConvertedBook(
      fileSystem: fileSystem,
      cacheDirectory: request.cacheDirectory,
      document: document,
      authors: package.authors,
      maxWarnings: CompanionTextLimits.maxEpubWarnings,
      notes: TextConversionNotes(
        warnings: [
          ...converted.warnings,
          ...extraction.warnings,
          if (settled.linkWarning != null && converted.brokenLinkCount == 0)
            settled.linkWarning!,
        ],
        failedChapters: converted.failures.length,
        droppedImages: extraction.refused.length,
        brokenLinks: converted.brokenLinkCount + settled.brokenLinks,
      ),
    );
    onProgress?.call(0.99);
    return result;
  }

  static TextConversionResult _cancelled() => const TextConverted(
    chapterCount: 0,
    convertedVersion: epubConverterVersion,
  );
}
