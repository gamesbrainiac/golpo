import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../support/follow_harness.dart';

/// Usage: the user picks chapter {10} in the text contents while audio is in chapter {4}
Future<void> theUserPicksChapterInTheTextContentsWhileAudioIsInChapter(
  WidgetTester tester,
  num param1,
  num param2,
) async {
  final f = await openFollow(
    tester,
    chapters: param1.toInt() + 1,
    audio: param2.toInt() - 1,
  );
  await f.rig.openContents(tester);
  final row = find.byKey(readerContentsRowKey(param1.toInt() - 1));
  await tester.scrollUntilVisible(
    row,
    200,
    scrollable: find
        .descendant(
          of: find.byKey(readerContentsListKey),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.tap(row);
  await f.settle(tester);
}
