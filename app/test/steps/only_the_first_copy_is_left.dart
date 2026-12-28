import 'package:flutter_test/flutter_test.dart';

import '../support/copies_harness.dart';
import '../support/test_file_system.dart';

/// Usage: only the first copy is left
Future<void> onlyTheFirstCopyIsLeft(WidgetTester tester) async {
  final details = await storedTwice();
  expect(details.files.single.relativePath, 'a.m4b');
  expect(details.chapters, hasLength(twiceLengths.length));
  expect(testFileSystem.files, contains(twicePath(details.book, 'a.m4b')));
  expect(
    testFileSystem.files,
    isNot(contains(twicePath(details.book, 'b.m4b'))),
  );
  expect(find.textContaining('2 copies'), findsNothing);
  expect(find.text('First copy kept. 2 MB freed.'), findsOneWidget);
}
