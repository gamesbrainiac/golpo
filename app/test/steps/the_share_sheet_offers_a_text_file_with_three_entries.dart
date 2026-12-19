import 'package:flutter_test/flutter_test.dart';

import '../support/bookmark_harness.dart';

/// Usage: the share sheet offers a text file with three entries
///
/// One text is offered: the book's title line, then one line per bookmark.
Future<void> theShareSheetOffersATextFileWithThreeEntries(
  WidgetTester tester,
) async {
  expect(bookmarkShare.shared, hasLength(1));
  final (text, subject) = bookmarkShare.shared.single;
  expect(subject, 'Dune');
  final lines = text.split('\n');
  expect(lines.first, 'Dune');
  expect(lines.sublist(1).where((l) => l.isNotEmpty), hasLength(3));
}
