/// A fake [TextConverter] for the companion text tests: it writes one JSON
/// file per chapter into the cache directory, or misbehaves as it is told.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:golpo_core/golpo_core.dart';

/// Writes `<n>.json` per chapter; records every request it saw.
final class FakeTextConverter implements TextConverter {
  FakeTextConverter({
    this.chapters = 2,
    this.title = 'The Sample',
    this.authors = 'A. Writer',
  });

  /// Chapters to write; zero makes the pipeline refuse the book as
  /// unreadable.
  int chapters;

  /// The title it reports.
  String title;

  /// The authors it reports.
  String authors;

  /// Every request, in order.
  final requests = <TextConversionRequest>[];

  /// Looks at a request first; a non-null answer is returned instead of
  /// converting (the security suite stands in for a strict XML parser).
  Future<TextConversionResult?> Function(
    TextConversionRequest request,
    ImportFileSystem fileSystem,
  )?
  before;

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    requests.add(request);
    final early = await before?.call(request, fileSystem);
    if (early != null) return early;
    for (var i = 0; i < chapters; i++) {
      final bytes = Uint8List.fromList(utf8.encode('[]'));
      final w = await fileSystem.createWrite(
        '${request.cacheDirectory}/$i.json',
      );
      await w.write(bytes, bytes.length);
      await w.close();
      onProgress?.call((i + 1) / chapters);
    }
    return TextConverted(
      chapterCount: chapters,
      convertedVersion: 1,
      title: title,
      authors: authors,
      language: 'en',
    );
  }
}
