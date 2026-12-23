/// The word index of the synthetic estimate book, built from the manifest
/// (`estimate_book_fixture.dart`) through the real counter. Shared by the
/// position map tests and the estimate steps (task 3.17).
library;

import 'package:golpo_core/golpo_core.dart';

import 'estimate_book_fixture.dart';

/// The manifest's text chapters as a [WordIndex]; chapter ids are `c<index>`.
/// Blocks the manifest marks `front` or `back` are excluded from the count.
WordIndex estimateBookIndex(Map<String, Object?> manifest) {
  final excluded = <String, Set<int>>{};
  final chapters = <TextChapter>[];
  for (final c
      in (manifest['text']! as List<Object?>).cast<Map<String, Object?>>()) {
    final blocks = estimateBookBlocks(c);
    final id = 'c${c['index']}';
    excluded[id] = {
      for (var i = 0; i < blocks.length; i++)
        if (blocks[i].kind != 'story') i,
    };
    chapters.add(
      TextChapter(
        id: id,
        title: c['title']! as String,
        blocks: [
          for (final b in blocks) ParagraphBlock([TextRun(b.text)]),
        ],
      ),
    );
  }
  return buildWordIndex(
    TextDocument(converterVersion: 1, chapters: chapters),
    detector: (chapter) => excluded[chapter.id]!,
  );
}

/// The audio chapter [audioIndex] of the manifest: its duration and the id of
/// its matched text chapter (null when unmatched).
({int durationMs, String? textId}) estimateBookAudio(
  Map<String, Object?> manifest,
  int audioIndex,
) {
  final a = (manifest['audio']! as List<Object?>)
      .cast<Map<String, Object?>>()
      .firstWhere((a) => a['index'] == audioIndex);
  final text = a['text'] as int?;
  return (
    durationMs: a['durationMs']! as int,
    textId: text == null ? null : 'c$text',
  );
}
