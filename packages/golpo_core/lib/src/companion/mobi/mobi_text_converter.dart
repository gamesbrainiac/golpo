/// The [TextConverter] for MOBI and KF8 (add-companion-texts task 2.10):
/// opens the container, converts the content (`convertMobiContent` picks
/// KF8 or MOBI 6), stores the images through the one image path EPUB uses
/// ([storeImages]), resolves the links again and writes the cache.
///
/// A structurally broken book (a container that cannot be opened, a text
/// that cannot be decompressed) is refused here, at link time, with the
/// refusal its problem maps to; nothing is half linked because the staging
/// directory is deleted on any refusal.
///
/// Progress: open 0 to 0.05, content to 0.6, images to 0.9, cache to 0.99.
library;

import 'dart:typed_data';

import '../../../library/import/import_file_system.dart';
import '../epub/epub_image_extractor.dart';
import '../ingest/converted_book.dart';
import '../ingest/limits.dart';
import '../ingest/text_converter.dart';
import '../model/text_model.dart' show TextDocument;
import 'kf8_converter.dart';
import 'mobi6_converter.dart';
import 'mobi_container.dart';
import 'mobi_result.dart';

/// Converts the staged MOBI of a request.
final class MobiTextConverter implements TextConverter {
  const MobiTextConverter();

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    onProgress?.call(0);
    final opened = await MobiContainer.open(fileSystem, request.originalPath);
    final MobiContainer container;
    switch (opened) {
      case MobiOk(:final value):
        container = value;
      case MobiFailure(:final reason, :final detail):
        return TextConversionRefused(reason, detail);
    }
    try {
      if (isCancelled()) return _cancelled();
      onProgress?.call(0.05);
      final content = await convertMobiContent(
        container,
        isCancelled: isCancelled,
      );
      if (isCancelled()) return _cancelled();
      final MobiContentConverted converted;
      switch (content) {
        case MobiContentConverted():
          converted = content;
        case MobiContentRefused(:final reason, :final detail):
          return TextConversionRefused(reason, detail);
      }
      onProgress?.call(0.6);
      final extraction = await storeImages(
        fileSystem: fileSystem,
        images: [
          for (final ref in converted.images)
            ImageToStore(
              path: ref.path,
              label: 'image ${ref.number}',
              mediaType: ref.mediaType,
              read: () => _readImage(container, ref),
            ),
        ],
        cacheDirectory: request.cacheDirectory,
        isCancelled: isCancelled,
        onProgress: (f) => onProgress?.call(0.6 + f * 0.3),
      );
      if (extraction.cancelled || isCancelled()) return _cancelled();
      onProgress?.call(0.9);
      final settled = settleImagesAndLinks(converted.chapters, extraction);
      final result = await writeConvertedBook(
        fileSystem: fileSystem,
        cacheDirectory: request.cacheDirectory,
        document: TextDocument(
          converterVersion: mobiConverterVersion,
          title: converted.title,
          language: converted.language,
          chapters: settled.chapters,
        ),
        authors: container.metadata.authors.join(', '),
        maxWarnings: CompanionTextLimits.maxMobiWarnings,
        notes: TextConversionNotes(
          warnings: [
            ...container.warnings,
            ...converted.warnings,
            ...extraction.warnings,
          ],
          failedChapters: converted.failures.length,
          droppedImages: extraction.refused.length,
          brokenLinks: settled.brokenLinks,
        ),
      );
      onProgress?.call(0.99);
      return result;
    } finally {
      try {
        await container.close();
      } on Object {
        // Best effort.
      }
    }
  }

  static Future<Uint8List?> _readImage(
    MobiContainer container,
    MobiImageReference ref,
  ) async {
    final r = await container.readImage(ref.number);
    return switch (r) {
      MobiOk(value: final MobiImage image) => image.bytes,
      _ => null,
    };
  }

  static TextConversionResult _cancelled() => const TextConverted(
    chapterCount: 0,
    convertedVersion: mobiConverterVersion,
  );
}
