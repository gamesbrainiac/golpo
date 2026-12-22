import 'package:flutter_test/flutter_test.dart';

import '../features/player/text/reader_fixtures.dart';
import '../support/reader_harness.dart';

/// Usage: the Text tab is open on a chapter with a note reference
Future<void> theTextTabIsOpenOnAChapterWithANoteReference(
  WidgetTester tester,
) async {
  await openReader(tester, linkBook());
}
