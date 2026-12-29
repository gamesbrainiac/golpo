import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/organize/organize_text.dart';

import '../support/drag_harness.dart';

/// Usage: a screen reader is told that {'Dune'} moved to the new folder {'Holiday'}
Future<void> aScreenReaderIsToldThatMovedToTheNewFolder(
  WidgetTester tester,
  String param1,
  String param2,
) async {
  expect(announcements, contains(movedToNewFolderText(1, param1, param2)));
}
