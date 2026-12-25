import 'package:flutter_test/flutter_test.dart';

import '../support/reader_a11y_harness.dart';

/// Usage: the Text tab is open on a text with chapter and section headings
Future<void> theTextTabIsOpenOnATextWithChapterAndSectionHeadings(
  WidgetTester tester,
) async {
  await openReaderA11y(tester, headingBook());
}
