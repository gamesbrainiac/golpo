import 'package:flutter_test/flutter_test.dart';

import '../support/auto_scroll_harness.dart';
import '../support/paragraph_actions_harness.dart';

/// Usage: audio is paused in chapter {4} and the reader shows paragraph {50} of its matched chapter
///
/// Chapters are numbered from 1 in the words, paragraphs too; every text
/// chapter has 60 paragraphs and the audio is in the middle of paragraph 50.
Future<void>
audioIsPausedInChapterAndTheReaderShowsParagraphOfItsMatchedChapter(
  WidgetTester tester,
  num chapter,
  num paragraph,
) async {
  const blocks = 60;
  const durationMs = 40 * 60 * 1000;
  final db = await linkedLibrary(tester);
  final f = await openFollow(
    tester,
    audio: chapter.toInt() - 1,
    estimates: true,
    playing: false,
    blocks: blocks,
    durationMs: durationMs,
    positionMs: ((paragraph.toInt() - 0.5) * durationMs / blocks).round(),
    db: db,
  );
  unmountAtEnd(tester);
  await settleWithDb(tester, f);
}
