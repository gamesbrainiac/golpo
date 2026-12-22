import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/player/text/chrome/reader_contents_sheet.dart';

import '../support/chrome_harness.dart';

/// Usage: choosing the third chapter jumps to it
Future<void> choosingTheThirdChapterJumpsToIt(WidgetTester tester) async {
  final rig = chromeScenario.open;
  await tester.tap(find.byKey(readerContentsRowKey(2)));
  await rig.settle(tester);
  expect(find.byKey(readerContentsListKey), findsNothing);
  expect(rig.controller!.location!.chapterIndex, 2);
  // Let the chapter announcement run out before the test ends.
  await tester.pump(const Duration(seconds: 2));
}
