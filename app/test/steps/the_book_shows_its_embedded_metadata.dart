import 'package:flutter_test/flutter_test.dart';
import 'package:golpo/features/library/widgets/book_row.dart';

import '../support/library_checks.dart';
import '../support/library_harness.dart';

/// Usage: the book {'story'} shows its embedded metadata
///
/// The book's row shows the author read from the file's tags and the
/// library holds the duration the tags gave (the `story.m4b` fixture is one
/// second long by "Fixture Author" on the album "Fixture Album").
Future<void> theBookShowsItsEmbeddedMetadata(
  WidgetTester tester,
  String title,
) async {
  final row = tester.widget<BookRow>(bookRowFinder(title));
  expect(row.author, 'Fixture Author');
  final items = await tester.runAsync(
    () => testLibrary.repository.listChildren(null),
  );
  final id = items!.firstWhere((i) => i.title == title).id;
  final details = await tester.runAsync(
    () => testLibrary.repository.getBook(id),
  );
  expect(details!.files.single.durationMs, inInclusiveRange(900, 1100));
}
