import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/chrome_harness.dart';

/// Usage: the Text tab is open on chapter {6} of a text
///
/// Chapters are numbered from 1 as the reader says them; the text has eight
/// chapters, the seventh titled "The Letter".
Future<void> theTextTabIsOpenOnChapterOfAText(
  WidgetTester tester,
  num param1,
) async {
  final chapters = [
    for (var c = 0; c < 8; c++)
      plainChapter(c, 4, title: c == 6 ? 'The Letter' : 'Title $c'),
  ];
  final rig = await openChrome(tester, chapters);
  await rig.controller!.jumpTo(TextLocation(chapterIndex: param1.toInt() - 1));
  await rig.settle(tester);
  await tester.pump(const Duration(seconds: 2));
  rig.said.clear();
}
