import 'package:flutter_test/flutter_test.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/reader_harness.dart';

/// Usage: the Text tab is open on a paragraph that contains no link
Future<void> theTextTabIsOpenOnAParagraphThatContainsNoLink(
  WidgetTester tester,
) async {
  await openReader(tester, plainChapters(2, 12));
}
