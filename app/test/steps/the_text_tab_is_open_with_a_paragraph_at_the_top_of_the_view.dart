import 'package:flutter_test/flutter_test.dart';
import 'package:golpo_core/golpo_core.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/reader_harness.dart';

/// Usage: the Text tab is open with a paragraph at the top of the view
Future<void> theTextTabIsOpenWithAParagraphAtTheTopOfTheView(
  WidgetTester tester,
) async {
  final rig = await openReader(
    tester,
    plainChapters(3, 12),
    start: const TextLocation(chapterIndex: 1, blockIndex: 6, charOffset: 100),
  );
  readerScenario
    ..locationBefore = rig.controller.location
    ..paragraphSize = tester.getSize(
      find.textContaining('C1P6', findRichText: true).first,
    );
}
