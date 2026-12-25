/// The converter seam of the companion text ingest pipeline
/// (add-companion-texts design D2 "Ingestion pipeline as a cancellable
/// isolate job", D7 "Per-chapter cache and rendering").
///
/// The pipeline validates a file and then hands it to a [TextConverter],
/// which turns it into the internal text model and writes the per-chapter
/// cache. The real EPUB, MOBI and TXT converters implement this interface
/// (`MobiTextConverter`, the TXT and EPUB converters), and
/// `productionTextConverter` picks one by format; tests also use fakes.
library;

import '../../../library/import/import_file_system.dart';
import '../../plugins/contracts/text_item.dart' show TextFormat;
import 'decode_text.dart' show TextDecoded;
import 'epub_archive_guard.dart' show EpubArchiveStaged;
import 'sniff.dart' show TextRefusal;

/// What a converter is asked to convert. Every path is inside the ingest's
/// staging directory, which the pipeline deletes on any failure.
final class TextConversionRequest {
  const TextConversionRequest({
    required this.format,
    required this.originalPath,
    required this.cacheDirectory,
    this.epub,
    this.text,
  });

  /// The detected format (never the declared one).
  final TextFormat format;

  /// The staged copy of the file, already sniffed and validated. Read only.
  final String originalPath;

  /// An existing, empty directory for the per-chapter cache
  /// (`<n>.json`, `img/`, `words.json`, design D7 and D16). The converter
  /// writes only below it; it becomes `Texts/<text id>/chapters/`.
  final String cacheDirectory;

  /// For [TextFormat.epub]: the entries the archive guard extracted (and the
  /// DRM check cleared). The converter reads these and never the archive.
  final EpubArchiveStaged? epub;

  /// For [TextFormat.txt]: the decoded text.
  final TextDecoded? text;
}

/// What a converter ended with.
sealed class TextConversionResult {
  const TextConversionResult();
}

/// The cache was written.
final class TextConverted extends TextConversionResult {
  const TextConverted({
    required this.chapterCount,
    required this.convertedVersion,
    this.title,
    this.authors = '',
    this.language,
    this.notes = TextConversionNotes.none,
  });

  /// Readable chapters written to the cache. Zero makes the pipeline refuse
  /// the book as unreadable (spec scenario "Corrupt or empty book").
  final int chapterCount;

  /// The converter version that built the cache (column
  /// `converted_version`, design D7).
  final int convertedVersion;

  /// The title found in the book, if any.
  final String? title;

  /// The authors found in the book, display text; empty when unknown.
  final String authors;

  /// The BCP 47 language found in the book, if any.
  final String? language;

  /// What went wrong without failing the book (failed chapters, dropped
  /// images, broken links, CSS budget).
  final TextConversionNotes notes;
}

/// Non-fatal findings of one conversion, carried to the link result (design
/// D4, D15). The English [warnings] are for logs; the counts drive messages.
final class TextConversionNotes {
  const TextConversionNotes({
    this.warnings = const [],
    this.failedChapters = 0,
    this.droppedImages = 0,
    this.brokenLinks = 0,
  });

  /// No findings.
  static const none = TextConversionNotes();

  final List<String> warnings;

  /// Chapters left empty because they could not be converted.
  final int failedChapters;

  /// Images omitted (refused, too many, unreadable).
  final int droppedImages;

  /// Internal links and note references that became plain text.
  final int brokenLinks;

  /// Whether anything was found.
  bool get isEmpty =>
      warnings.isEmpty &&
      failedChapters == 0 &&
      droppedImages == 0 &&
      brokenLinks == 0;

  @override
  String toString() =>
      'TextConversionNotes(failedChapters: $failedChapters, '
      'droppedImages: $droppedImages, brokenLinks: $brokenLinks, '
      '${warnings.length} warnings)';
}

/// The converter refused the book for [reason] (for example
/// [TextRefusal.corrupt] for markup it cannot read).
final class TextConversionRefused extends TextConversionResult {
  const TextConversionRefused(this.reason, [this.detail = '']);

  final TextRefusal reason;

  /// Detail for logs, never shown.
  final String detail;
}

/// Converts one validated text file into the internal model and its cache.
abstract interface class TextConverter {
  /// Converts [request] reading and writing through [fileSystem].
  ///
  /// Must check [isCancelled] often (between chapters at least) and return
  /// soon after it turns true; whatever it returns then is discarded. May
  /// report its share done, from 0 to 1, to [onProgress]. Throwing is
  /// treated as an unreadable book ([TextRefusal.corrupt]), except an
  /// [ImportIoException], which is a storage failure.
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  });
}

/// Creates the converter a worker isolate uses. Must be a top-level or
/// static function (or a constructor tear-off) so it can cross isolates.
typedef TextConverterFactory = TextConverter Function();
