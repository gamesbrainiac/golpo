/// Shared by the word index test and the estimate steps (task 3.16): a
/// converter that writes a real chapter cache through [TextCacheStore], and
/// a small document with known word counts.
library;

import 'package:golpo_core/golpo_core.dart';

/// Writes [document] as the real cache (manifest and chapter files) instead of
/// the fake converter's empty chapters, so linking and rebuilding produce a
/// cache the word index can be built from.
final class CachingTextConverter implements TextConverter {
  CachingTextConverter(this.document, {required this.version});

  final TextDocument document;

  /// The converter version the cache is written with.
  int version;

  /// How many times it ran.
  var runs = 0;

  @override
  Future<TextConversionResult> convert(
    TextConversionRequest request, {
    required ImportFileSystem fileSystem,
    required bool Function() isCancelled,
    void Function(double fraction)? onProgress,
  }) async {
    runs++;
    final doc = TextDocument(
      converterVersion: version,
      title: 'The Sample',
      language: 'en',
      chapters: document.chapters,
    );
    await TextCacheStore(fileSystem, request.cacheDirectory).write(doc);
    return TextConverted(
      chapterCount: doc.chapters.length,
      convertedVersion: version,
      title: 'The Sample',
      authors: 'A. Writer',
      language: 'en',
    );
  }
}

ParagraphBlock paragraph(String text) => ParagraphBlock([TextRun(text)]);

/// `n` invented words: `<prefix>1 <prefix>2 ...`.
String words(String prefix, int n) =>
    [for (var i = 1; i <= n; i++) '$prefix$i'].join(' ');

/// Three chapters: 60 + 40 words with a licence at the end of the first
/// chapter (a heading run, not counted), 25 words with an image and a rule,
/// and an "Afterword" chapter of 10 words (matter, still counted).
TextDocument sampleWordDocument({int version = 1}) => TextDocument(
  converterVersion: version,
  title: 'The Sample',
  chapters: [
    TextChapter(
      id: 'c0',
      title: 'Chapter 1',
      blocks: [
        const HeadingBlock(1, [TextRun('Chapter 1')]),
        paragraph(words('a', 60)),
        paragraph(words('b', 40)),
        const HeadingBlock(2, [TextRun('License')]),
        paragraph(words('lic', 300)),
      ],
    ),
    TextChapter(
      id: 'c1',
      title: 'Chapter 2',
      blocks: [
        paragraph(words('d', 10)),
        const HorizontalRuleBlock(),
        const TextImageBlock(path: 'img/x.png', altText: 'one two three'),
        paragraph(words('e', 15)),
      ],
    ),
    TextChapter(
      id: 'c2',
      title: 'Afterword',
      blocks: [paragraph(words('f', 10))],
    ),
  ],
);

/// What an estimate over [index] gives for every counted word of every
/// chapter: `chapter:word -> block`.
Map<String, int?> blockOfEveryWord(WordIndex index) => {
  for (final c in index.chapters)
    for (var w = 1; w <= c.totalWords; w++) '${c.id}:$w': c.blockOfWord(w),
};
