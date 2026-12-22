import 'package:flutter_test/flutter_test.dart';

import '../support/follow_harness.dart';

/// Usage: the reader shows the start of text chapter {4} (the estimated paragraph after a seek into the middle of a chapter) and announces the change politely
Future<void>
theReaderShowsTheStartOfTextChapterTheEstimatedParagraphAfterASeekIntoTheMiddleOfAChapterAndAnnouncesTheChangePolitely(
  WidgetTester tester,
  num param1,
) async {
  final f = followScenario;
  final chapter = param1.toInt() - 1;
  expect(f.controller.location!.chapterIndex, chapter);
  expect(f.controller.location!.blockIndex, 0);
  expect(f.title(tester), 'Title $chapter');
  expect(f.rig.said, ['Chapter ${chapter + 1}, Title $chapter']);
}
