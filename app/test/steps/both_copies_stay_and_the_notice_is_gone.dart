import 'package:flutter_test/flutter_test.dart';

import '../support/copies_harness.dart';
import '../support/test_file_system.dart';

/// Usage: both copies stay and the notice is gone
Future<void> bothCopiesStayAndTheNoticeIsGone(WidgetTester tester) async {
  expect((await storedTwice()).files, hasLength(2));
  expect(testFileSystem.deleted, isEmpty);
  expect(find.textContaining('2 copies'), findsNothing);
}
