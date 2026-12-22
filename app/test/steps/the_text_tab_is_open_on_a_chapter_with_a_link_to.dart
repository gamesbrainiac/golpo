import 'package:flutter_test/flutter_test.dart';

import '../support/reader_harness.dart';

/// Usage: the Text tab is open on a chapter with a link to {'https://example.org/page'}
Future<void> theTextTabIsOpenOnAChapterWithALinkTo(
  WidgetTester tester,
  String param1,
) async {
  readerScenario.address = param1;
  await openReader(tester, chapterLinkingTo(param1));
}
