/// What the EPUB and MOBI converters share once their content is converted:
/// settle the images, resolve the links again (the image step can drop
/// blocks and with them anchors), and write the cache (add-companion-texts
/// task 2.10; design D7).
library;

import '../../../library/import/import_file_system.dart';
import '../epub/epub_image_extractor.dart';
import '../model/text_cache_store.dart';
import '../model/text_links.dart';
import '../model/text_model.dart';
import 'limits.dart';
import 'text_converter.dart';

/// Applies [extraction] to [chapters] and runs [resolveBookLinks] again.
({List<TextChapter> chapters, int brokenLinks, String? linkWarning})
settleImagesAndLinks(
  List<TextChapter> chapters,
  EpubImageExtraction extraction,
) {
  final settled = applyEpubImages(chapters, extraction);
  final links = resolveBookLinks(settled);
  return (
    chapters: links.chapters,
    brokenLinks: links.brokenLinks + links.brokenNotes,
    linkWarning: links.warning,
  );
}

/// Writes [document] to [cacheDirectory] and reports what was found, or
/// refuses a book without a readable chapter. [notes] are the findings of
/// the earlier steps.
Future<TextConversionResult> writeConvertedBook({
  required ImportFileSystem fileSystem,
  required String cacheDirectory,
  required TextDocument document,
  required String authors,
  required TextConversionNotes notes,
  required int maxWarnings,
}) async {
  final readable = document.chapters.where((c) => c.blocks.isNotEmpty).length;
  if (readable == 0) {
    return TextConverted(
      chapterCount: 0,
      convertedVersion: document.converterVersion,
      title: document.title,
    );
  }
  await TextCacheStore(fileSystem, cacheDirectory).write(document);
  return TextConverted(
    chapterCount: document.chapters.length,
    convertedVersion: document.converterVersion,
    title: document.title,
    authors: authors,
    language: document.language,
    notes: TextConversionNotes(
      warnings: List.unmodifiable(notes.warnings.take(maxWarnings)),
      failedChapters: notes.failedChapters,
      droppedImages: notes.droppedImages,
      brokenLinks: notes.brokenLinks,
    ),
  );
}

/// The warnings cap shared by the converters.
const defaultMaxConverterWarnings = CompanionTextLimits.maxEpubWarnings;
