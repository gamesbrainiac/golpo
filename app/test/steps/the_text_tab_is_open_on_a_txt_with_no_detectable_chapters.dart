import 'package:flutter_test/flutter_test.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/chrome_harness.dart';

/// Usage: the Text tab is open on a TXT with no detectable chapters
Future<void> theTextTabIsOpenOnATxtWithNoDetectableChapters(
  WidgetTester tester,
) async {
  // The converter gives such a text one chapter titled with the book title.
  await openChrome(tester, [plainChapter(0, 6, title: 'The Book')]);
}
