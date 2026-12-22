/// The [TextConverter] for TXT (task 2.9). Task 2.10 registers it; nothing
/// here changes the ingest pipeline.
library;

import '../../../library/import/import_file_system.dart';
import '../ingest/sniff.dart' show TextRefusal;
import '../ingest/text_converter.dart';
import '../model/text_cache_store.dart';
import 'txt_convert.dart';

/// Converts the decoded text of a request and writes the per-chapter cache.
final class TxtTextConverter implements TextConverter {
  const TxtTextConverter();

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    final decoded = request.text;
    if (decoded == null) {
      return const TextConversionRefused(
        TextRefusal.notReadableText,
        'no decoded text',
      );
    }
    final doc = convertTxt(decoded.text, isCancelled: isCancelled);
    if (isCancelled() || doc.chapters.isEmpty) {
      return TextConverted(
        chapterCount: 0,
        convertedVersion: txtConverterVersion,
        title: doc.title,
      );
    }
    onProgress?.call(0.9);
    await TextCacheStore(fileSystem, request.cacheDirectory).write(doc);
    onProgress?.call(1);
    return TextConverted(
      chapterCount: doc.chapters.length,
      convertedVersion: txtConverterVersion,
      title: doc.title,
    );
  }
}
